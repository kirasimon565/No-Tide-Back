// No Tide Back — purchase verification + rewarded-ad rewards backend.
//
// Runtime: Cloudflare Workers, ES modules, Web APIs ONLY (fetch,
// crypto.subtle, TextEncoder, atob/btoa, URL, JSON). No Node.js built-ins,
// no npm dependencies — deliberately deployed without nodejs_compat.
//
// Secrets (wrangler secret put <NAME>):
//   GOOGLE_CLIENT_EMAIL    service-account email (JWT issuer)
//   GOOGLE_PRIVATE_KEY     service-account PEM private key
//   FIREBASE_PROJECT_ID    Firebase/GCP project id (Firestore + auth)
//   ANDROID_PACKAGE_NAME   e.g. com.eyeswatchinggames.no_tide_back
//
// Firestore layout mirrors the client schema exactly (lib/services/
// game_store.dart + lib/core/constants/app_config.dart FirestoreFields):
//   players/{uid}                      coins, multimediaUnlocked,
//                                      unlockedEntitlements, updatedAt
//   players/{uid}/purchases/{orderId}  sku, coins (packs), store, createdAt
// Rewarded ads add two fields to the player doc: adsWatchedToday (int) and
// lastAdDate (yyyy-mm-dd, UTC).

// ------------------------------------------------------------ product map
// Mirrors StoreSkus in lib/core/constants/store_skus.dart. Keep in sync:
// a product sold by the client but absent here cannot be granted.
const PRODUCTS = {
  coins_100: { coins: 100 },
  coins_500: { coins: 500 },
  coins_1500: { coins: 1500 },
  multimedia_pack: { multimedia: true },
};

const AD_REWARD_COINS = 10; // mirrors BackendApi.adRewardCoins (client)
const AD_DAILY_LIMIT = 3; // mirrors BackendApi.adDailyLimit (client)
const STORE_TYPE = 'googlePlay'; // StoreType.googlePlay.name (client)

// ------------------------------------------------------------- http bits
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
};

function jsonResponse(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS },
  });
}

// ---------------------------------------------------- Google OAuth2 (JWT)
// Service-account flow: sign an RS256 JWT with crypto.subtle, exchange it
// for an access token scoped to the Play Developer API + Firestore.
let cachedToken = null; // { value, expiresAt } — isolate-scoped reuse

function base64urlEncode(bytes) {
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToDer(pem) {
  // Secrets pasted through `wrangler secret put` often arrive with literal
  // "\n" sequences instead of newlines; normalize both forms away.
  const body = String(pem)
    .replace(/-----BEGIN [^-]+-----/g, '')
    .replace(/-----END [^-]+-----/g, '')
    .replace(/\\n/g, '\n')
    .replace(/\s+/g, '');
  const bin = atob(body);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

async function getGoogleAccessToken(env) {
  if (cachedToken && Date.now() < cachedToken.expiresAt - 60_000) {
    return cachedToken.value;
  }
  const enc = new TextEncoder();
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: 'RS256', typ: 'JWT' };
  const claim = {
    iss: env.GOOGLE_CLIENT_EMAIL,
    scope:
      'https://www.googleapis.com/auth/androidpublisher ' +
      'https://www.googleapis.com/auth/datastore',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  };
  const signingInput =
    base64urlEncode(enc.encode(JSON.stringify(header))) +
    '.' +
    base64urlEncode(enc.encode(JSON.stringify(claim)));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToDer(env.GOOGLE_PRIVATE_KEY).buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    enc.encode(signingInput),
  );
  const assertion =
    signingInput + '.' + base64urlEncode(new Uint8Array(signature));

  const form = new URLSearchParams({
    grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
    assertion,
  });
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: form.toString(),
  });
  if (!res.ok) {
    throw new Error(`google token exchange failed: HTTP ${res.status}`);
  }
  const data = await res.json();
  cachedToken = {
    value: data.access_token,
    expiresAt: Date.now() + (data.expires_in || 3600) * 1000,
  };
  return cachedToken.value;
}

// ------------------------------------------------------- Firestore REST
function firestoreBase(env) {
  return (
    `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}` +
    '/databases/(default)/documents'
  );
}

function docName(env, path) {
  return (
    `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`
  );
}

function seg(value) {
  return encodeURIComponent(value);
}

// Client: players/{uid} (StoreSkus.playersCollection = 'players').
function playerPath(uid) {
  return `players/${seg(uid)}`;
}

// Client: _purchaseDocumentId — URI-encode the order id iff it has a '/'.
function purchaseDocId(orderId) {
  return orderId.includes('/') ? encodeURIComponent(orderId) : orderId;
}

// Client: players/{uid}/purchases/{_purchaseDocumentId(orderId)}
function purchasePath(uid, orderId) {
  return `${playerPath(uid)}/purchases/${seg(purchaseDocId(orderId))}`;
}

function serverTimestamp() {
  return { __serverTimestamp: new Date().toISOString() };
}

function toFirestoreValue(value) {
  if (typeof value === 'number') {
    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'string') return { stringValue: value };
  if (value && typeof value === 'object' && value.__serverTimestamp) {
    return { timestampValue: value.__serverTimestamp };
  }
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(toFirestoreValue) } };
  }
  if (value && typeof value === 'object') {
    const fields = {};
    for (const [k, v] of Object.entries(value)) fields[k] = toFirestoreValue(v);
    return { mapValue: { fields } };
  }
  return { nullValue: null };
}

function fromFirestoreValue(value) {
  if (!value || typeof value !== 'object') return undefined;
  if ('integerValue' in value) return parseInt(value.integerValue, 10);
  if ('doubleValue' in value) return value.doubleValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('stringValue' in value) return value.stringValue;
  if ('timestampValue' in value) return value.timestampValue;
  if ('nullValue' in value) return null;
  if (value.arrayValue) {
    return (value.arrayValue.values || []).map(fromFirestoreValue);
  }
  if (value.mapValue) {
    const out = {};
    for (const [k, v] of Object.entries(value.mapValue.fields || {})) {
      out[k] = fromFirestoreValue(v);
    }
    return out;
  }
  return undefined;
}

function fieldsToPlain(fields) {
  const out = {};
  for (const [k, v] of Object.entries(fields || {})) {
    out[k] = fromFirestoreValue(v);
  }
  return out;
}

async function firestoreFetch(env, token, method, urlSuffix, body) {
  return fetch(`${firestoreBase(env)}/${urlSuffix}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: body ? JSON.stringify(body) : undefined,
  });
}

// Returns the document fields as plain JS, or null when absent (404).
async function fsGetDoc(env, token, path, transaction) {
  const query = transaction
    ? `?transaction=${encodeURIComponent(transaction)}`
    : '';
  const res = await firestoreFetch(env, token, 'GET', `${path}${query}`);
  if (res.status === 404) return null;
  if (!res.ok) {
    throw new Error(`firestore GET ${path} -> HTTP ${res.status}`);
  }
  const doc = await res.json();
  return fieldsToPlain(doc.fields);
}

async function fsBeginTransaction(env, token) {
  const res = await firestoreFetch(env, token, 'POST', ':beginTransaction', {});
  if (!res.ok) throw new Error(`beginTransaction -> HTTP ${res.status}`);
  const data = await res.json();
  return data.transaction;
}

async function fsCommit(env, token, transaction, writes) {
  const body = { writes };
  if (transaction) body.transaction = transaction;
  const res = await firestoreFetch(env, token, 'POST', ':commit', body);
  if (!res.ok) {
    const text = await res.text();
    const error = new Error(
      `commit -> HTTP ${res.status}: ${text.slice(0, 200)}`,
    );
    error.status = res.status;
    throw error;
  }
}

async function fsRollback(env, token, transaction) {
  try {
    await firestoreFetch(env, token, 'POST', ':rollback', { transaction });
  } catch (_) {
    // Best-effort: an uncommitted transaction expires on its own.
  }
}

// Transaction retry policy (both grant handlers): Firestore REST commits
// do not retry on conflict the way the client SDK does — a concurrent write
// aborts the commit (409 ABORTED / 400 FAILED_PRECONDITION). Re-run the
// whole begin -> read -> commit up to TX_MAX_ATTEMPTS times, waiting
// TX_RETRY_DELAY_MS between attempts. Re-reading inside the fresh
// transaction re-evaluates every idempotency/cap check, so retries can
// never double-grant. Exhaustion rethrows into the router's 500.
const TX_MAX_ATTEMPTS = 3;
const TX_RETRY_DELAY_MS = 150;

function isRetryableTxError(error) {
  return !!error && (error.status === 409 || error.status === 400);
}

function sleepMs(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// One masked update (upsert) write, mirroring the client's merge-sets.
function updateWrite(env, path, fieldsObj, fieldPaths) {
  const fields = {};
  for (const [k, v] of Object.entries(fieldsObj)) {
    fields[k] = toFirestoreValue(v);
  }
  return {
    update: { name: docName(env, path), fields },
    updateMask: { fieldPaths },
  };
}

// ----------------------------------------------- Google Play Developer API
function playProductUrl(env, productId, purchaseToken) {
  return (
    'https://androidpublisher.googleapis.com/androidpublisher/v3' +
    `/applications/${env.ANDROID_PACKAGE_NAME}` +
    `/purchases/products/${encodeURIComponent(productId)}` +
    `/tokens/${encodeURIComponent(purchaseToken)}`
  );
}

async function playGetPurchase(env, token, productId, purchaseToken) {
  const res = await fetch(playProductUrl(env, productId, purchaseToken), {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!res.ok) return null;
  return res.json();
}

async function playAcknowledge(env, token, productId, purchaseToken) {
  const res = await fetch(
    `${playProductUrl(env, productId, purchaseToken)}:acknowledge`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: '{}',
    },
  );
  return res.ok;
}

// ------------------------------------------------------------ endpoints
// POST /verify-purchase { purchaseToken, productId, userId }
//
// Server-side verification + grant, mirroring GameStore._syncLedgerToCloud:
// the receipt row and its player effect commit atomically, and an existing
// receipt for the same order + sku grants nothing twice (restore-safe).
async function handleVerifyPurchase(env, { purchaseToken, productId, userId }) {
  const product = PRODUCTS[productId];
  if (!product) return jsonResponse({ error: 'unknown_product' }, 404);

  const token = await getGoogleAccessToken(env);
  const purchase = await playGetPurchase(env, token, productId, purchaseToken);
  // purchaseState: 0 = purchased, 1 = canceled.
  if (!purchase || purchase.purchaseState !== 0) {
    return jsonResponse({ error: 'purchase_not_valid' }, 401);
  }
  const orderId = purchase.orderId;
  if (!orderId) return jsonResponse({ error: 'missing_order_id' }, 502);

  const receiptPath = purchasePath(userId, orderId);

  // Fast path (restore / retry): the order already granted. Acknowledge is
  // idempotent on Google's side and heals any earlier ack miss.
  const existing = await fsGetDoc(env, token, receiptPath);
  if (existing) {
    if (existing.sku !== productId) {
      return jsonResponse({ error: 'receipt_conflict' }, 409);
    }
    await playAcknowledge(env, token, productId, purchaseToken);
    return jsonResponse({ ok: true, alreadyOwned: true, productId }, 200);
  }

  // Atomic grant: re-read inside the transaction (race-safe against a
  // concurrent duplicate), then commit receipt + player effect together.
  // The whole begin -> read -> commit sits in the transaction retry loop
  // (see TX_MAX_ATTEMPTS): a 409/400 commit abort re-runs from a fresh
  // transaction after TX_RETRY_DELAY_MS; anything else throws as before.
  for (let attempt = 1; ; attempt++) {
    const tx = await fsBeginTransaction(env, token);
    try {
      const receiptInTx = await fsGetDoc(env, token, receiptPath, tx);
      if (receiptInTx) {
        await fsRollback(env, token, tx);
        if (receiptInTx.sku !== productId) {
          return jsonResponse({ error: 'receipt_conflict' }, 409);
        }
        await playAcknowledge(env, token, productId, purchaseToken);
        return jsonResponse({ ok: true, alreadyOwned: true, productId }, 200);
      }

      const player = (await fsGetDoc(env, token, playerPath(userId), tx)) || {};
      const writes = [];

      if (typeof product.coins === 'number') {
        writes.push(
          updateWrite(
            env,
            playerPath(userId),
            {
              coins: Math.trunc(player.coins ?? 0) + product.coins,
              updatedAt: serverTimestamp(),
            },
            ['coins', 'updatedAt'],
          ),
        );
      } else if (product.multimedia) {
        const entitlements = Array.isArray(player.unlockedEntitlements)
          ? [...player.unlockedEntitlements]
          : [];
        if (!entitlements.includes(productId)) entitlements.push(productId);
        writes.push(
          updateWrite(
            env,
            playerPath(userId),
            {
              multimediaUnlocked: true,
              unlockedEntitlements: entitlements,
              updatedAt: serverTimestamp(),
            },
            ['multimediaUnlocked', 'unlockedEntitlements', 'updatedAt'],
          ),
        );
      }

      // Receipt fields mirror the client's transaction exactly:
      // sku, coins (packs only), store, createdAt.
      const receiptFields = {
        sku: { stringValue: productId },
        store: { stringValue: STORE_TYPE },
        createdAt: toFirestoreValue(serverTimestamp()),
      };
      if (typeof product.coins === 'number') {
        receiptFields.coins = { integerValue: String(product.coins) };
      }
      writes.push({
        update: { name: docName(env, receiptPath), fields: receiptFields },
      });

      await fsCommit(env, token, tx, writes);
      break;
    } catch (error) {
      await fsRollback(env, token, tx);
      if (!isRetryableTxError(error) || attempt >= TX_MAX_ATTEMPTS) {
        throw error;
      }
      await sleepMs(TX_RETRY_DELAY_MS);
    }
  }

  // Acknowledge after the grant commits. Best-effort: a miss here heals on
  // the client's next verify/restore (alreadyOwned path re-acknowledges),
  // and Play only auto-refunds unacknowledged purchases after 3 days.
  await playAcknowledge(env, token, productId, purchaseToken);

  const granted =
    typeof product.coins === 'number'
      ? { coinsGranted: product.coins }
      : { multimediaUnlocked: true };
  return jsonResponse({ ok: true, productId, ...granted }, 200);
}

// POST /reward-ad { userId }
//
// Daily cap enforced here, from Firestore, inside a transaction. The
// client's local mirror only drives button state; a mismatch always
// resolves in the Worker's favour (429). Day boundary is UTC.
async function handleRewardAd(env, { userId }) {
  const token = await getGoogleAccessToken(env);

  // Same transaction retry loop as /verify-purchase: re-begin, re-read and
  // re-evaluate the daily cap on a 409/400 commit abort (two claims landing
  // together), up to TX_MAX_ATTEMPTS, then throw into the router's 500.
  for (let attempt = 1; ; attempt++) {
    const tx = await fsBeginTransaction(env, token);
    try {
      const player = (await fsGetDoc(env, token, playerPath(userId), tx)) || {};

      const today = new Date().toISOString().slice(0, 10); // UTC yyyy-mm-dd
      const watched =
        player.lastAdDate === today
          ? Math.trunc(player.adsWatchedToday ?? 0)
          : 0;

      if (watched >= AD_DAILY_LIMIT) {
        await fsRollback(env, token, tx);
        return jsonResponse(
          {
            error: 'daily_limit_reached',
            adsWatchedToday: watched,
            dailyLimit: AD_DAILY_LIMIT,
          },
          429,
        );
      }

      await fsCommit(env, token, tx, [
        updateWrite(
          env,
          playerPath(userId),
          {
            coins: Math.trunc(player.coins ?? 0) + AD_REWARD_COINS,
            adsWatchedToday: watched + 1,
            lastAdDate: today,
            updatedAt: serverTimestamp(),
          },
          ['coins', 'adsWatchedToday', 'lastAdDate', 'updatedAt'],
        ),
      ]);

      return jsonResponse(
        {
          ok: true,
          coinsGranted: AD_REWARD_COINS,
          adsWatchedToday: watched + 1,
          dailyLimit: AD_DAILY_LIMIT,
        },
        200,
      );
    } catch (error) {
      await fsRollback(env, token, tx);
      if (!isRetryableTxError(error) || attempt >= TX_MAX_ATTEMPTS) {
        throw error;
      }
      await sleepMs(TX_RETRY_DELAY_MS);
    }
  }
}

// ---------------------------------------------------------------- router
export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    try {
      if (url.pathname === '/') {
        return jsonResponse({ ok: true, service: 'no-tide-back-api' });
      }
      if (request.method !== 'POST') {
        return jsonResponse({ error: 'method_not_allowed' }, 405);
      }

      let body;
      try {
        body = await request.json();
      } catch (_) {
        return jsonResponse({ error: 'invalid_json' }, 400);
      }

      if (url.pathname === '/verify-purchase') {
        const { purchaseToken, productId, userId } = body || {};
        if (!purchaseToken || !productId || !userId) {
          return jsonResponse(
            {
              error: 'missing_fields',
              fields: ['purchaseToken', 'productId', 'userId'],
            },
            400,
          );
        }
        return await handleVerifyPurchase(env, {
          purchaseToken,
          productId,
          userId,
        });
      }

      if (url.pathname === '/reward-ad') {
        const { userId } = body || {};
        if (!userId) {
          return jsonResponse(
            { error: 'missing_fields', fields: ['userId'] },
            400,
          );
        }
        return await handleRewardAd(env, { userId });
      }

      return jsonResponse({ error: 'not_found' }, 404);
    } catch (error) {
      console.error('no-tide-back-api:', error);
      return jsonResponse({ error: 'internal' }, 500);
    }
  },
};
