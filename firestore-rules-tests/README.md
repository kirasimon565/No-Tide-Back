# Firestore rules tests

These tests run only against the local Firestore emulator; they never connect to
the live Firebase project.

Requirements: Node.js 24.12 or newer, Java 21, and network access to fetch the
Firestore emulator the first time it starts.

```bash
npm ci
npm run test:emulator
```

CI runs the same `node --test` suite through `firebase emulators:exec`. The suite
checks owner-scoped economy writes, cross-account isolation, story subcollections,
append-only purchase/failure ledger rules, and the ordered account-deletion
permissions. The Spark-plan rules trust authenticated clients to write their own
economy fields; they do not verify Play receipts. A passing emulator run does not
deploy the rules, so deployment must still be confirmed separately.
