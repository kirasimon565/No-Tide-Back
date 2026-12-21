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
  getFirestore,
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

test('player creation allows only default economy and the story/profile allowlist', async () => {
  const alice = getFirestore(testEnv.authenticatedContext('alice'));

  await assertSucceeds(setDoc(playerDoc(alice, 'alice'), {
    coins: 0,
    multimediaUnlocked: false,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    displayName: 'Alice',
    email: 'alice@example.test',
    profile: { playerName: 'Alice' },
    activeSave: { slotId: 'active' },
    evidenceIndex: [],
  }));

  const partial = getFirestore(testEnv.authenticatedContext('partial'));
  await assertSucceeds(setDoc(playerDoc(partial, 'partial'), {
    activeSave: { slotId: 'active' },
    updatedAt: serverTimestamp(),
  }));

  for (const [uid, data] of [
    ['forged-coins', { coins: 1, updatedAt: serverTimestamp() }],
    ['forged-pack', { multimediaUnlocked: true, updatedAt: serverTimestamp() }],
    ['forged-list', { unlockedEntitlements: ['multimedia'], updatedAt: serverTimestamp() }],
    ['unexpected-field', { isAdmin: true, updatedAt: serverTimestamp() }],
  ]) {
    const owner = getFirestore(testEnv.authenticatedContext(uid));
    await assertFails(setDoc(playerDoc(owner, uid), data));
  }
});

test('player updates allow story fields but never economy or identity fields', async () => {
  await seedPlayer('alice', { profile: { playerName: 'Alice' } });
  const alice = getFirestore(testEnv.authenticatedContext('alice'));
  const player = playerDoc(alice, 'alice');

  await assertSucceeds(updateDoc(player, {
    profile: { playerName: 'Rae' },
    activeSave: { slotId: 'active', instructionPointerIndex: 8 },
    evidenceIndex: [{ evidenceId: 'evidence_1' }],
    updatedAt: serverTimestamp(),
  }));

  await assertFails(updateDoc(player, {
    coins: 9000,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(player, {
    multimediaUnlocked: true,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(player, {
    unlockedEntitlements: ['multimedia'],
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(player, {
    email: 'changed@example.test',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(player, {
    profile: 'not-a-map',
    updatedAt: serverTimestamp(),
  }));

  const bob = getFirestore(testEnv.authenticatedContext('bob'));
  await assertFails(getDoc(playerDoc(bob, 'alice')));
  await assertFails(updateDoc(playerDoc(bob, 'alice'), {
    profile: { playerName: 'Bob' },
    updatedAt: serverTimestamp(),
  }));
});

test('story child writes require the owner and an existing parent', async () => {
  await seedPlayer('alice');
  const alice = getFirestore(testEnv.authenticatedContext('alice'));
  const bob = getFirestore(testEnv.authenticatedContext('bob'));

  await assertSucceeds(setDoc(doc(alice, 'players/alice/saves/save_slot_1'), {
    slotId: 'save_slot_1',
  }));
  await assertSucceeds(setDoc(doc(alice, 'players/alice/achievements/clear'), {
    id: 'clear',
  }));
  await assertSucceeds(setDoc(doc(alice, 'players/alice/messages/thread'), {
    lines: [],
  }));
  const charlie = getFirestore(testEnv.authenticatedContext('charlie'));
  await assertFails(setDoc(doc(charlie, 'players/charlie/saves/save_slot_1'), {
    slotId: 'save_slot_1',
  }));
  await assertFails(setDoc(doc(bob, 'players/alice/saves/forged'), {
    slotId: 'forged',
  }));
});

test('purchase ledgers are client read-only and deletable only after parent removal', async () => {
  await seedPlayer('alice');
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, 'players/alice/purchases/order-1'), { sku: 'coins_100' });
    await setDoc(doc(admin, 'players/alice/purchaseFailures/failure-1'), { sku: 'coins_100' });
  });

  const alice = getFirestore(testEnv.authenticatedContext('alice'));
  const player = playerDoc(alice, 'alice');
  const purchase = doc(alice, 'players/alice/purchases/order-1');
  const failure = doc(alice, 'players/alice/purchaseFailures/failure-1');

  assert.equal((await assertSucceeds(getDoc(purchase))).exists(), true);
  assert.equal((await assertSucceeds(getDoc(failure))).exists(), true);
  await assertFails(setDoc(doc(alice, 'players/alice/purchases/forged'), { sku: 'coins_1500' }));
  await assertFails(updateDoc(purchase, { sku: 'multimedia_pack' }));
  await assertFails(setDoc(doc(alice, 'players/alice/purchaseFailures/forged'), { reason: 'fake' }));
  await assertFails(updateDoc(failure, { reason: 'changed' }));
  await assertFails(deleteDoc(purchase));
  await assertFails(deleteDoc(failure));

  // AccountDeletion order: remove story children while the parent exists,
  // delete the parent, then remove the now-orphaned ledger collections.
  await assertSucceeds(setDoc(doc(alice, 'players/alice/saves/for-deletion'), { slotId: 'x' }));
  await assertSucceeds(deleteDoc(doc(alice, 'players/alice/saves/for-deletion')));
  await assertSucceeds(deleteDoc(player));
  await assertSucceeds(deleteDoc(purchase));
  await assertSucceeds(deleteDoc(failure));
});
