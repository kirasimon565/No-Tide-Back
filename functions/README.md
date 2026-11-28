# Purchase reconciliation

Credits purchases that Xsolla completed but never delivered to the player's
account. Nothing here runs on the device.

## Why this exists

Xsolla takes the money and delivers the item to *its* account (the `sub` of the
session JWT). The game's balance lives on the *Firebase* uid. Those are different
identities, and a Pay Station order can settle without the item ever reaching the
Xsolla account — a real order (2237941264) did exactly that. No client code can
move money inside Xsolla's ledger, and the reporting API needs a merchant API key
that must never ship in an APK. So it happens here, with the key as a secret.

## Deploy

```bash
cd functions
npm install
firebase functions:secrets:set XSOLLA_MERCHANT_ID
firebase functions:secrets:set XSOLLA_API_KEY      # Publisher Account → Settings → API keys
firebase deploy --only functions
```

## Use

Call it once for a specific order, straight after a player reports a missing
purchase:

```bash
curl -X POST https://<region>-<project>.cloudfunctions.net/reconcilePurchase \
  -H "Authorization: Bearer <player's Firebase ID token>" \
  -H "Content-Type: application/json" \
  -d '{"transactionId": 2237941264}'
```

or run `reconcileRecentPurchases` on a schedule by deploying it as a pub/sub job;
it sweeps the last day of transactions for the project and grants anything it
finds that the player documents do not already have.

Both paths are idempotent: the ledger document `purchases/xsolla_{transactionId}`
is written in the same transaction as the balance, so replaying cannot
double-credit.
