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
checks allowed owner story writes, rejected client economy/ledger writes, and the
ordered account-deletion permissions. A passing emulator run does not deploy the
rules; deployment must still be confirmed separately with the project owner.
