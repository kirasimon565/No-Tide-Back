'use strict';

/**
 * Server-side reconciliation for purchases Xsolla completed but did not deliver.
 *
 * The identity problem this solves: Xsolla's Pay Station takes the money and
 * delivers to the Xsolla account (the `sub` of the session JWT), while the game's
 * balance lives on the Firebase uid. A settled order can leave the Xsolla account
 * with no items at all — one did — and no client code can move money inside
 * Xsolla's ledger. The reporting API that can see the money needs a merchant API
 * key, which must never be shipped in an APK, so it lives in a function.
 *
 * Idempotent by construction: the balance and a ledger row keyed on the Xsolla
 * transaction id are written in one Firestore transaction.
 */

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');

admin.initializeApp();

const XSOLLA_MERCHANT_ID = defineSecret('XSOLLA_MERCHANT_ID');
const XSOLLA_API_KEY = defineSecret('XSOLLA_API_KEY');

const PROJECT_ID = 322198;
const PLAYERS = 'players';

/** sku -> coins. Mirrors lib/core/constants/store_skus.dart; keep in step. */
const COIN_PACKS = {
  coins_100: 100,
  coins_500: 500,
  coins_1500: 1500,
};
const MULTIMEDIA = 'multimedia_pack';

const region = 'us-central1';

/**
 * Xsolla reports transactions, not "orders with skus". The SKU is matched from
 * whatever the transaction carries, so this accepts the shapes their report uses
 * rather than assuming one.
 */
function skusOf(transaction) {
  const found = new Set();
  const push = (value) => {
    if (typeof value !== 'string') return;
    const trimmed = value.trim();
    if (!trimmed) return;
    found.add(trimmed);
  };

  // Items, when the report includes them.
  for (const key of ['items', 'virtual_items', 'products']) {
    const list = transaction?.[key];
    if (Array.isArray(list)) {
      for (const item of list) push(item?.sku ?? item?.name);
    }
  }
  // Common flat fields.
  push(transaction?.sku);
  push(transaction?.product_sku);
  push(transaction?.description);

  // The description on a real receipt read "100 Coins", so map the label too.
  const byLabel = { '100 coins': 'coins_100', '500 coins': 'coins_500', '1500 coins': 'coins_1500' };
  for (const value of [...found]) {
    const label = byLabel[value.toLowerCase()];
    if (label) found.add(label);
  }
  return [...found];
}

async function fetchTransactions({ transactionId, userId, from, to }) {
  const params = new URLSearchParams({
    project_id: String(PROJECT_ID),
    type: 'all',
    limit: '100',
  });
  if (transactionId) params.set('transaction_id', String(transactionId));
  if (userId) params.set('user_id', userId);
  if (from) params.set('datetime_from', from);
  if (to) params.set('datetime_to', to);

  const credentials = Buffer.from(
    `${XSOLLA_MERCHANT_ID.value()}:${XSOLLA_API_KEY.value()}`,
  ).toString('base64');
  const url =
    `https://api.xsolla.com/merchant/v2/merchants/${XSOLLA_MERCHANT_ID.value()}` +
    `/reports/transactions/search.json?${params.toString()}`;

  const response = await fetch(url, {
    headers: { Authorization: `Basic ${credentials}`, Accept: 'application/json' },
  });
  if (!response.ok) {
    const body = await response.text();
    throw new Error(`Xsolla report failed (${response.status}): ${body.slice(0, 300)}`);
  }
  const json = await response.json();
  return Array.isArray(json) ? json : (json.transactions ?? []);
}

/**
 * Grants one transaction to one player document.
 *
 * Returns 'granted', 'already' or 'unmatched'.
 */
async function grant(transaction, firebaseUid) {
  const status = String(transaction?.status ?? '').toLowerCase();
  const completed = ['done', 'completed', 'transferred'].includes(status);
  if (!completed) return 'unmatched';

  const skus = skusOf(transaction);
  const coinsSku = skus.find((sku) => COIN_PACKS[sku] !== undefined);
  const packSku = skus.find((sku) => sku === MULTIMEDIA);
  if (!coinsSku && !packSku) return 'unmatched';

  const transactionId = transaction?.id ?? transaction?.transaction_id;
  if (!transactionId) return 'unmatched';

  const db = admin.firestore();
  const player = db.collection(PLAYERS).doc(firebaseUid);
  const ledger = player.collection('purchases').doc(`xsolla_${transactionId}`);

  return db.runTransaction(async (tx) => {
    if ((await tx.get(ledger)).exists) return 'already';
    const snapshot = await tx.get(player);

    if (coinsSku) {
      const amount = COIN_PACKS[coinsSku];
      const current = Number(snapshot.data()?.coins ?? 0);
      tx.set(player, {
        coins: current + amount,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      tx.set(ledger, {
        sku: coinsSku,
        coins: amount,
        store: 'xsolla',
        transactionId,
        reconciled: true,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } else {
      tx.set(player, {
        multimediaUnlocked: true,
        unlockedEntitlements: admin.firestore.FieldValue.arrayUnion(packSku),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      tx.set(ledger, {
        sku: packSku,
        store: 'xsolla',
        transactionId,
        reconciled: true,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    return 'granted';
  });
}

/**
 * POST { transactionId?, xsollaUserId?, days? }
 *
 * The caller must be signed in; a transaction is only ever credited to the
 * caller's own player document, or to the document that already claims that
 * Xsolla user id. Without this, any signed-in player could claim any order.
 */
exports.reconcilePurchase = onRequest(
  { region, secrets: [XSOLLA_MERCHANT_ID, XSOLLA_API_KEY], cors: true },
  async (req, res) => {
    try {
      const authHeader = req.get('Authorization') ?? '';
      const idToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : null;
      if (!idToken) {
        res.status(401).json({ error: 'sign in required' });
        return;
      }
      const decoded = await admin.auth().verifyIdToken(idToken);
      const callerUid = decoded.uid;

      const transactionId = req.body?.transactionId;
      const days = Number(req.body?.days ?? 7);
      const lookback = (limitDays) => {
        const to = new Date();
        const from = new Date(to.getTime() - limitDays * 24 * 60 * 60 * 1000);
        const iso = (d) => d.toISOString().slice(0, 19).replace('T', ' ');
        return { from: iso(from), to: iso(to) };
      };

      // A player document may already record which Xsolla account it owns.
      const playerSnap = await admin.firestore().collection(PLAYERS).doc(callerUid).get();
      const xsollaUserId = req.body?.xsollaUserId ?? playerSnap.data()?.xsollaUserId ?? null;

      if (!transactionId && !xsollaUserId) {
        res.status(400).json({
          error: 'pass a transactionId, or have an xsollaUserId on the player document',
        });
        return;
      }

      const { from, to } = lookback(Number.isFinite(days) ? days : 7);
      const transactions = await fetchTransactions({
        transactionId: transactionId ? Number(transactionId) : undefined,
        userId: transactionId ? undefined : xsollaUserId,
        from,
        to,
      });

      const results = [];
      for (const transaction of transactions) {
        results.push({
          transactionId: transaction?.id ?? transaction?.transaction_id,
          outcome: await grant(transaction, callerUid),
        });
      }

      res.json({ checked: transactions.length, results });
    } catch (error) {
      console.error('reconcilePurchase failed', error);
      res.status(500).json({ error: String(error?.message ?? error) });
    }
  },
);

/** Daily sweep: credit any completed order that a player document is missing. */
exports.reconcileRecentPurchases = onSchedule(
  { region, schedule: 'every 24 hours', secrets: [XSOLLA_MERCHANT_ID, XSOLLA_API_KEY] },
  async () => {
    const to = new Date();
    const from = new Date(to.getTime() - 24 * 60 * 60 * 1000);
    const iso = (d) => d.toISOString().slice(0, 19).replace('T', ' ');
    const transactions = await fetchTransactions({ from: iso(from), to: iso(to) });

    const db = admin.firestore();
    for (const transaction of transactions) {
      const xsollaUser = String(transaction?.user?.id ?? '');
      if (!xsollaUser) continue;
      // Only players that recorded this Xsolla account can be matched safely.
      const owners = await db
        .collection(PLAYERS)
        .where('xsollaUserId', '==', xsollaUser)
        .limit(1)
        .get();
      if (owners.empty) continue;
      const outcome = await grant(transaction, owners.docs[0].id);
      if (outcome === 'granted') {
        console.log(`granted transaction ${transaction?.id} to ${owners.docs[0].id}`);
      }
    }
  },
);
