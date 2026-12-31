import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, afterEach, before, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const projectId = 'demo-no-tide-back-rules';
let testEnv;

before(async () => {
  const rules = await readFile(new URL('../firestore.rules', import.meta.url), 'utf8');
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: { rules },
  });
});

afterEach(async () => {
  await testEnv.clearFirestore();
});

after(async () => {
  await testEnv.cleanup();
});

function playerDoc(db, uid) {
  return doc(db, 'players', uid);
}

async function seedPlayer(uid, extra = {}) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(playerDoc(context.firestore(), uid), {
      coins: 0,
      multimediaUnlocked: false,
      createdAt: new Date('2026-01-01T00:00:00.000Z'),
      updatedAt: new Date('2026-01-01T00:00:00.000Z'),
      ...extra,
    });
  });
}

test('stage 2: client cannot mint coins/entitlements; spends and profile writes pass; other users cannot', async () => {
  const alice = testEnv.authenticatedContext('alice').firestore();
  const player = playerDoc(alice, 'alice');

  // Create at zero economy passes (matches ensurePlayerDocument: coins 0,
  // multimediaUnlocked false).
  await assertSucceeds(setDoc(player, {
    coins: 0,
    multimediaUnlocked: false,
    displayName: 'Alice',
    updatedAt: serverTimestamp(),
  }));

  // Minting at create time is denied.
  await assertFails(setDoc(playerDoc(alice, 'alice2'), {
    coins: 750,
    multimediaUnlocked: true,
    unlockedEntitlements: ['multimedia'],
  }));
  await assertFails(setDoc(playerDoc(alice, 'alice3'), {
    coins: 0,
    adsWatchedToday: 3,
    lastAdDate: '2026-01-01',
  }));

  // Seed a Worker-granted balance (rules disabled, as the Worker bypasses
  // them via IAM), then exercise the client-side paths.
  await seedPlayer('alice', { coins: 750 });

  // Spending (decrease) passes; the balance really moves.
  await assertSucceeds(updateDoc(player, {
    coins: 650,
    updatedAt: serverTimestamp(),
  }));
  assert.equal((await assertSucceeds(getDoc(player))).data().coins, 650);

  // Same-value economy rewrites alongside profile writes pass (diff-based).
  await assertSucceeds(updateDoc(player, {
    coins: 650,
    multimediaUnlocked: false,
    profile: { displayName: 'Alice' },
    updatedAt: serverTimestamp(),
  }));

  // Increases and entitlement/ad-counter changes are denied.
  await assertFails(updateDoc(player, { coins: 651 }));
  await assertFails(updateDoc(player, { coins: 1200, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(player, { multimediaUnlocked: true }));
  await assertFails(updateDoc(player, { unlockedEntitlements: ['multimedia_pack'] }));
  await assertFails(updateDoc(player, { adsWatchedToday: 1 }));
  await assertFails(updateDoc(player, { lastAdDate: '2026-01-02' }));
  assert.equal((await assertSucceeds(getDoc(player))).data().coins, 650);

  const bob = testEnv.authenticatedContext('bob').firestore();
  await assertFails(getDoc(playerDoc(bob, 'alice')));
  await assertFails(setDoc(playerDoc(bob, 'alice'), { coins: 999999 }));
  await assertFails(updateDoc(playerDoc(bob, 'alice'), { coins: 999999 }));
  await assertFails(deleteDoc(playerDoc(bob, 'alice')));

  const anonymous = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(playerDoc(anonymous, 'alice')));
  await assertFails(setDoc(playerDoc(anonymous, 'alice'), { coins: 1 }));
});

test('owner story subcollections are scoped by uid and permit owner writes', async () => {
  await seedPlayer('alice');
  const alice = testEnv.authenticatedContext('alice').firestore();
  const bob = testEnv.authenticatedContext('bob').firestore();

  await assertSucceeds(setDoc(doc(alice, 'players/alice/saves/save_slot_1'), {
    slotId: 'save_slot_1',
  }));
  await assertSucceeds(setDoc(doc(alice, 'players/alice/achievements/clear'), {
    id: 'clear',
  }));
  await assertSucceeds(setDoc(doc(alice, 'players/alice/messages/thread'), {
    lines: [],
  }));

  // The supplied rules authorize an owner's story subcollections directly;
  // purchase ledgers below are the only child collections requiring a parent.
  const charlie = testEnv.authenticatedContext('charlie').firestore();
  await assertSucceeds(setDoc(doc(charlie, 'players/charlie/saves/save_slot_1'), {
    slotId: 'save_slot_1',
  }));
  await assertFails(setDoc(doc(bob, 'players/alice/saves/forged'), {
    slotId: 'forged',
  }));
  await assertFails(getDoc(doc(bob, 'players/alice/messages/thread')));
});

test('purchase ledgers allow owner creates, forbid updates, and delete after parent removal', async () => {
  await seedPlayer('alice');
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, 'players/alice/purchases/order-1'), { sku: 'coins_100' });
    await setDoc(doc(admin, 'players/alice/purchaseFailures/failure-1'), { sku: 'coins_100' });
  });

  const alice = testEnv.authenticatedContext('alice').firestore();
  const player = playerDoc(alice, 'alice');
  const purchase = doc(alice, 'players/alice/purchases/order-1');
  const failure = doc(alice, 'players/alice/purchaseFailures/failure-1');
  const secondPurchase = doc(alice, 'players/alice/purchases/order-2');
  const secondFailure = doc(alice, 'players/alice/purchaseFailures/failure-2');

  assert.equal((await assertSucceeds(getDoc(purchase))).exists(), true);
  assert.equal((await assertSucceeds(getDoc(failure))).exists(), true);
  await assertSucceeds(setDoc(secondPurchase, { sku: 'coins_1500' }));
  await assertSucceeds(setDoc(secondFailure, { reason: 'local grant failed' }));
  const bob = testEnv.authenticatedContext('bob').firestore();
  await assertFails(getDoc(doc(bob, 'players/alice/purchases/order-1')));
  await assertFails(getDoc(doc(bob, 'players/alice/purchaseFailures/failure-1')));
  await assertFails(updateDoc(purchase, { sku: 'multimedia_pack' }));
  await assertFails(updateDoc(failure, { reason: 'changed' }));
  await assertFails(deleteDoc(purchase));
  await assertFails(deleteDoc(failure));

  // A ledger row cannot be created without an existing owner player document.
  const charlie = testEnv.authenticatedContext('charlie').firestore();
  await assertFails(setDoc(doc(charlie, 'players/charlie/purchases/order'), { sku: 'coins_100' }));
  await assertFails(setDoc(doc(charlie, 'players/charlie/purchaseFailures/failure'), { reason: 'fake' }));
  await assertFails(setDoc(doc(bob, 'players/alice/purchases/forged'), { sku: 'coins_1500' }));

  // AccountDeletion order: remove story children while the parent exists,
  // delete the parent, then remove the now-orphaned ledger collections.
  await assertSucceeds(setDoc(doc(alice, 'players/alice/saves/for-deletion'), { slotId: 'x' }));
  await assertSucceeds(deleteDoc(doc(alice, 'players/alice/saves/for-deletion')));
  await assertSucceeds(deleteDoc(player));
  await assertSucceeds(deleteDoc(purchase));
  await assertSucceeds(deleteDoc(failure));
  await assertSucceeds(deleteDoc(secondPurchase));
  await assertSucceeds(deleteDoc(secondFailure));
});
