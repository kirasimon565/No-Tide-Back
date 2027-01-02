# Payments: active Google Play Billing flow

## Current release behavior

`StoreSkus.paidEconomyEnabled` is `true`. The app uses its existing direct Google
Play Billing integration for `coins_100`, `coins_500`, `coins_1500`, and
`multimedia_pack`. The store loads Play's catalogue and opens Play checkout.
What happens after Play reports a completed order depends on the build:

- **Live production build (Episode 1):** the previous flow — client-side checks,
  local journal, client-side Firestore grant, then finish. The project owner
  confirmed this flow end-to-end with a real tester.
- **Cutover build (in repo, ships with the Episode 2 release — brought
  forward from the announced January 14, 2027 date as a surprise early
  drop; see `docs/ep2-launch-checklist.md`):** the app journals the order
  together with its purchase
  token, asks the Worker backend to verify the token against the Play
  Developer API and grant server-side, and only then finishes the Play order
  (consume coin packs, acknowledge the Multimedia Package). See
  "Verification boundary" below.

Episode 2's scripts are already inside the build and there is no date lock or
remote flag, so publishing the cutover build makes Episode 2 playable
immediately — the early drop leans into that instead of fighting it with a
clock-based lock players could trivially step around. Do not disable paid
content based on an unverified assumption about Firestore.

Release gate for the cutover build: one real purchase per product type from a
Play-delivered build with an eligible tester account must show the Worker grant
landing in Firestore (`coins`/entitlement changed, receipt row created) and the
pack successfully consumed (re-purchasable afterwards), plus one restore on a
fresh install. A sideloaded APK cannot query Play's production catalogue.

The release checkout path still requires a valid `NTB_PLAY_LICENSING_KEY`
(`GameStore.buy` and the store sheet refuse checkout without it). That gate is
now conservative rather than load-bearing: purchase verification no longer
depends on the local signature check, which is diagnostic only. Product IDs and
availability must be configured in Play Console.

`GameStore` journals every accepted order in its local UID-scoped journal
(including the purchase token), attempts Worker confirmation, and reports
`cloudSynced` separately — now meaning "the Worker has confirmed the grant"
(or, for simulated/debug orders, the local transaction landed). An unconfirmed
order stays as pending credit and is replayed on launch and on restore. Restore
queries Play-owned products and uses the same journal -> verify -> finish path.

## Concrete verification boundary

The grant authority is now the Cloudflare Worker (`worker/`, deployed at
`api.eyeswatching-games.pp.ua`). `POST /verify-purchase` validates the purchase
token against the Google Play Developer API (`purchaseState == 0`, the
`no-tide-back` project, service account in `worker/README.md`), then commits the
receipt row (`players/{uid}/purchases/{orderId}`) and its player effect
(`coins` or the Multimedia entitlement) in a single Firestore transaction and
acknowledges the purchase with Google. The receipt is keyed by order id, so
retries and restores are idempotent: an already-granted order returns success
and grants nothing twice. The Worker acknowledges but never consumes; the
client consumes coin packs only after the Worker confirms.

The client maps the Worker's response to three verdicts (`BackendApi`):
`verified`, `rejected` (unknown product or receipt conflict — definitive), and
`unavailable` (transport failure, server error, or HTTP 401). The 401 mapping
is deliberately conservative: the Worker uses 401 both for a genuinely invalid
token and when its lookup against Google fails, so the client retries instead
of refusing. A purchase is **never finished** (consumed/acknowledged) on
`unavailable` — finishing early can strand a paid order whose token can no
longer be verified. Definitive rejections are journaled, recorded under
`purchaseFailures`, excluded from pending balance totals, and finished so Play
stops re-delivering them.

`PlayVerifier` still runs in the client (purchase state, package, product ID;
licensing-key signature) but is now diagnostic only: it no longer vetoes
grants, because a local refusal must never override the Worker's verdict, and
client-side checks are bypassable by a modified client anyway.

Known limitations, in order of importance:

1. **The Worker trusts the body's `userId` (v1).** Anyone who knows an account
   uid and holds a valid purchase token for a product could ask for the grant
   to land on that uid. Tokens are bound to the purchasing Google account, but
   the Play purchase record does not expose the buyer identity the Worker
   could check it against. Hardening: require a Firebase ID token on
   `/verify-purchase` and derive the uid from it, never from the body.
2. **Refunds after grant are not clawed back.** Purchase state is checked at
   verification time only; there is no realtime-developer-notification handler
   yet to revoke coins/entitlements on refund or revocation.
3. **Until the stage-2 rules publish** (after the cutover build rolls out), a
   modified client can still write its own economy fields directly through the
   SDK. Server-side verification closes the honest-app forgery path; the rules
   are the hard boundary. See the next section.

These are concrete hardening concerns, not evidence that the normal Google Play
purchase flow is broken, and not a reason to disable monetization.

## Firestore persistence and security rules

Two writers exist, with different trust paths:

- **The Worker** authenticates as a Google Cloud service account
  (`roles/datastore.user`) and bypasses Firestore security rules entirely. It
  is the sole writer of rewarded-ad fields (`adsWatchedToday`, `lastAdDate`,
  ad-minted `coins`) and, with the cutover build, of purchase grants and
  entitlements.
- **The client** (Firebase Auth, owner-scoped) writes profile/saves/progress
  and — until the rules stage below — economy fields.

The checked-in `firestore.rules` allow an authenticated owner to
read/create/update their own `players/{uid}` document. Purchase and failure
ledger rows are append-only while the player document exists (client updates
denied; deletion only after the parent is gone), which keeps receipts and
failure evidence tamper-resistant from the client.

Stage 1 (checked in; publish via Firebase console or
`firebase deploy --only firestore:rules`): client updates may not change
`adsWatchedToday` or `lastAdDate`. The legitimate client never writes those
fields (its daily-ad mirror is local SharedPreferences), so this cannot break
the shipped app, and it stops a modified client resetting its ad counter.

Stage 2 is now written into the checked-in `firestore.rules`, ready to
publish: client updates may not increase `coins` (decreases/spends still
allowed) and may not change `multimediaUnlocked`/`unlockedEntitlements`;
only the Worker grants. **Publish it as soon as the cutover build's
production rollout has completed** (the early Episode 2 drop replaces the
announced January 14, 2027 date) — publishing before the cutover build is
live would reject purchase grants from the still-live Episode 1 build,
which grants client-side.
Until then, a modified client can still write its own economy fields —
the pre-existing exposure the live game already runs with.

`GameStore` reports confirmation separately from the local grant through
`cloudSynced`. If a test or release reports `cloudSynced == false`, the order
is journaled pending (with its token) and will replay on launch/restore;
compare the deployed rules, Worker secrets, and network with this model before
inferring that Play checkout is broken.

Because coin packs are consumable, recovery matters: the journal stores the
purchase token, so a same-install replay can confirm with the Worker without
Play re-delivering. After reinstall, restore replays Play-owned purchases
through the same idempotent verification (already-granted orders grant
nothing twice) and finishes them. The non-consumable Multimedia Package
restores the same way. These are persistence checks, not a reason to make the
premium story free.

## Reserved product IDs

| Product id | Intended effect | Play completion |
| --- | --- | --- |
| `coins_100` | 100 coins | Consume after Worker-confirmed grant |
| `coins_500` | 500 coins | Consume after Worker-confirmed grant |
| `coins_1500` | 1,500 coins | Consume after Worker-confirmed grant |
| `multimedia_pack` | Permanent package entitlement | Acknowledge after Worker-confirmed grant |

## Account deletion

`AccountDeletion` removes story collections, deletes the player document, deletes
purchase/failure subcollections after the parent is gone, then deletes the Firebase
Auth user. Verify this ordered teardown against the live rules and any purchase
records outside Firestore before release. Worker-written receipts live in the
same `purchases` subcollection and are removed by the same teardown; the
Worker keeps no separate purchase store.
