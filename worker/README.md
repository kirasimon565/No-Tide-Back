# No Tide Back API — Cloudflare Worker

Purchase verification and rewarded-ad rewards for No Tide Back, served from
`api.eyeswatching-games.pp.ua`. Pure Web APIs (`fetch`, `crypto.subtle`,
`TextEncoder`) — no Node.js built-ins, no npm dependencies.

## Endpoints

### `POST /verify-purchase`

```json
{ "purchaseToken": "...", "productId": "coins_500", "userId": "<firebase-uid>" }
```

Verifies the purchase with the Google Play Developer API, then grants it in
Firestore **atomically** (receipt + player effect in one transaction),
mirroring the client's `GameStore._syncLedgerToCloud` exactly. Acknowledges
the purchase with Google after the grant commits.

| Response | Meaning |
|---|---|
| `200 { ok, coinsGranted }` | Verified and granted |
| `200 { ok, alreadyOwned: true }` | Order already granted (restore/retry) — nothing granted twice |
| `400 { error: "missing_fields" }` | Bad request body |
| `401 { error: "purchase_not_valid" }` | Google says not purchased (or token/product mismatch) |
| `404 { error: "unknown_product" }` | `productId` not in the server map |
| `409 { error: "receipt_conflict" }` | Order id already belongs to a different sku |

Products (mirror of `StoreSkus` in `lib/core/constants/store_skus.dart`):
`coins_100` → +100, `coins_500` → +500, `coins_1500` → +1500,
`multimedia_pack` → `multimediaUnlocked: true` + `unlockedEntitlements`
arrayUnion.

### `POST /reward-ad`

```json
{ "userId": "<firebase-uid>" }
```

Daily rewarded-ad cap, enforced from Firestore inside a transaction. Day
boundary is **UTC**. At most 3 ads/day, +10 coins each.

| Response | Meaning |
|---|---|
| `200 { ok, coinsGranted: 10, adsWatchedToday, dailyLimit: 3 }` | Coins minted server-side |
| `429 { error: "daily_limit_reached", … }` | Cap reached today |
| `400` | Missing `userId` |

The client (`BackendApi.claimAdReward`) is the only caller in the app. It
never writes reward coins itself; the local counter in the store sheet is a
UX mirror only, and a 429 here pins it back to the cap.

## Firestore schema used (must stay in sync with the client)

| Path | Fields | Source of truth |
|---|---|---|
| `players/{uid}` | `coins`, `multimediaUnlocked`, `unlockedEntitlements`, `updatedAt` | `FirestoreFields` (app_config.dart), grant tx in game_store.dart |
| `players/{uid}` (ads) | `adsWatchedToday`, `lastAdDate` (yyyy-mm-dd UTC) | this Worker (new) |
| `players/{uid}/purchases/{orderId}` | `sku`, `coins` (packs), `store: "googlePlay"`, `createdAt` | client's purchase transaction |

`{orderId}` follows the client's `_purchaseDocumentId` (URI-encoded iff it
contains `/`), so Worker-written receipts are found by the client's
`_pendingLedgerTotals` reconciliation and vice versa. Idempotency rule in
both directions: an existing receipt for the same order + sku grants
nothing twice.

## Deploy

Prerequisites (one-time, Google side):

1. In the Firebase/GCP project, create a **service account** and a JSON key.
   Give it `roles/datastore.user` (Firestore REST reads/writes) — IAM →
   Grant access on the project.
2. Enable the **Google Play Android Developer API** for the project
   (APIs & Services → Library).
3. In Play Console → Setup → API access, invite the service-account email
   and grant access to **this app** (underlying permissions include "View
   financial data" / order management as needed for purchase queries).
   API access can take a few hours to propagate after the grant.

Cloudflare side:

```bash
cd worker/
npm install -g wrangler        # or use npx wrangler anywhere below
wrangler login

# Secrets (values never enter git):
wrangler secret put GOOGLE_CLIENT_EMAIL   # service-account email
wrangler secret put GOOGLE_PRIVATE_KEY    # PEM block from the JSON key
wrangler secret put FIREBASE_PROJECT_ID   # e.g. no-tide-back-xxxxx
wrangler secret put ANDROID_PACKAGE_NAME  # com.eyeswatchinggames.no_tide_back

wrangler deploy
```

`wrangler.toml` binds the custom domain `api.eyeswatching-games.pp.ua`;
Cloudflare provisions the DNS record automatically (the `pp.ua` zone must
be on the same Cloudflare account). First deploy prints the URL — confirm
`workers_dev` stays off so only the custom domain serves traffic.

Smoke tests:

```bash
curl https://api.eyeswatching-games.pp.ua/
# {"ok":true,"service":"no-tide-back-api"}

curl -X POST https://api.eyeswatching-games.pp.ua/reward-ad \
  -H 'Content-Type: application/json' \
  -d '{"userId":"<a test uid>"}'
# 200 with coinsGranted 10 (first 3), then 429
```

For `/verify-purchase`, use a license-tester account purchase token from a
test build (Play Console → Testing → License testers), or capture the token
from a real purchase in debug logs.

Local dev: `wrangler dev` with a `.dev.vars` file holding the four secrets
(key names only in git — `.dev.vars` is gitignored by wrangler convention;
double-check before committing).

## Security notes / known limits

- **`userId` is self-asserted (v1).** The endpoints trust the uid in the
  body. Anyone who knows a uid could claim its ad rewards (capped at
  30 coins/day) or re-submit its purchase tokens (grants are idempotent).
  Hardening path: send the Firebase ID token in `Authorization: Bearer …`
  and verify it against Google's certs (`securetoken.googleapis.com`)
  before trusting `userId`. Do this before any purchase-flow cutover.
- Purchases: the grant is transactional and receipt-guarded, so replays
  cannot double-grant. Acknowledgement happens after commit; a missed ack
  heals on the next verify/restore, well inside Play's 3-day window.
- The Worker uses the service-account key directly (RS256 JWT →
  `oauth2.googleapis.com/token`); tokens are cached per-isolate until
  near expiry.

## Client migration (purchases) — not yet switched

The app still grants purchases through the local ledger
(`GameStore._syncLedgerToCloud`) with client-side receipt checks. This
Worker is the trusted replacement: `BackendApi.verifyPurchase` (client)
already speaks to `/verify-purchase`. Cutover steps when ready:

1. Ship the ID-token hardening above.
2. In the purchase completion path, call `verifyPurchase` with the Play
   `purchaseToken`; on 200 mark the ledger row `cloudSynced` (the Worker's
   receipt makes `_pendingLedgerTotals` agree, so no double display).
3. Keep `_syncLedgerToCloud` as the offline/retry fallback — its
   receipt-first transaction is Worker-compatible by design.
