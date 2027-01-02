# No Tide Back API — Cloudflare Worker

Purchase verification and rewarded-ad rewards for No Tide Back, served from
`api.eyeswatching-games.pp.ua`. Pure Web APIs (`fetch`, `crypto.subtle`,
`TextEncoder`) — no Node.js built-ins, no npm dependencies.

**Status:** deployed and live on the custom domain (smoke-tested
2026-12-31: root JSON, `POST /reward-ad` returned 200). The purchase
client cutover described at the end of this file shipped in commit
`a3041a2` and rides the Episode 2 release (January 14, 2027);
`docs/payments.md` is the full payments model.

## Endpoints

### `POST /verify-purchase`

```json
{ "purchaseToken": "...", "productId": "coins_500", "userId": "<firebase-uid>" }
```

Verifies the purchase with the Google Play Developer API, then grants it in
Firestore **atomically** (receipt + player effect in one transaction),
using exactly the schema the client's grants used. Acknowledges
the purchase with Google after the grant commits.

| Response | Meaning |
|---|---|
| `200 { ok, coinsGranted }` / `200 { ok, multimediaUnlocked: true }` | Verified and granted (packs / `multimedia_pack`) |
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
| `players/{uid}` | `coins`, `multimediaUnlocked`, `unlockedEntitlements`, `updatedAt` | `FirestoreFields` (app_config.dart); Worker grant tx (real orders), client tx (simulated/debug) |
| `players/{uid}` (ads) | `adsWatchedToday`, `lastAdDate` (yyyy-mm-dd UTC) | this Worker (new) |
| `players/{uid}/purchases/{orderId}` | `sku`, `coins` (packs), `store: "googlePlay"`, `createdAt` | Worker grant tx (real orders); client tx (simulated/debug) |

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
3. In Play Console → **Manage account → Users and permissions → Invite
   new users**, invite the service-account email and grant "View
   financial data, orders, and cancellation survey responses" plus
   "Manage orders and subscriptions" for this app. (The old
   Setup → API access page no longer exists.) Propagation can take up
   to 24 hours; early 401/403 responses are expected, not
   misconfiguration.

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
  before trusting `userId`. The purchase cutover below shipped without
  it, so this is now the top outstanding hardening item; purchase tokens
  are bound to the buying Google account and grants are idempotent,
  which limits (but does not remove) the exposure.
- Purchases: the grant is transactional and receipt-guarded, so replays
  cannot double-grant. Acknowledgement happens after commit; a missed ack
  heals on the next verify/restore, well inside Play's 3-day window.
- The Worker uses the service-account key directly (RS256 JWT →
  `oauth2.googleapis.com/token`); tokens are cached per-isolate until
  near expiry.

## Client migration (purchases) — done in `a3041a2`

The cutover shipped in commit `a3041a2` ("Cut over purchase grants to the
Worker backend"; CI and APK build green). The live Episode 1 build still
uses the old client-side grant flow; the cutover rides the Episode 2
release announced for January 14, 2027, and cannot ship earlier as a
standalone update (Episode 2's scripts are already in the build and there
is no date lock or remote flag). See `docs/payments.md` for the full
model and the release gate.

How the client behaves now (`BackendApi.verifyPurchase` →
`GameStore._confirmEntryWithWorker`):

- Every accepted order is journaled locally **with its purchase token**,
  then confirmed with this Worker. Only after a `verified` verdict does
  the app finish the Play order (consume coin packs, acknowledge the
  Multimedia Package) — the Worker acknowledges but never consumes.
- `rejected` (404 unknown product / 409 receipt conflict) is definitive:
  the failure is journaled, excluded from pending balance totals, and
  the order is finished so Play stops re-delivering it.
- `unavailable` (transport failure, 5xx, or 401) leaves the order
  journaled and **unfinished** for replay on launch/restore; finishing
  early could strand a paid order. HTTP 401 is mapped to `unavailable`
  deliberately: this Worker also returns 401 when its lookup against
  Google fails, indistinguishable from a genuinely invalid token.
- Simulated/`local_` debug orders keep the old client-side Firestore
  transaction; there is intentionally **no** local-transaction fallback
  for real orders — the journal replay is the retry path.

Remaining follow-ups, in order:

1. Release gate: one real purchase per product type plus a fresh-install
   restore from a Play-delivered build.
2. Publish the stage-2 Firestore rules (prepared in `firestore.rules`)
   with the January 14, 2027 cutover release (client may not raise
   `coins` or change entitlements) — see `docs/payments.md`.
3. Firebase ID-token hardening of `userId` (see Security notes).
4. Refund/revocation clawback via realtime developer notifications
   (not implemented; purchase state is checked at verification time only).
