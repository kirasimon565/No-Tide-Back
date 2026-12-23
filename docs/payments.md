# Payments: active Google Play Billing flow

## Current release behavior

`StoreSkus.paidEconomyEnabled` is `true`. The app uses its existing direct Google
Play Billing integration for `coins_100`, `coins_500`, `coins_1500`, and
`multimedia_pack`. The store loads Play's catalogue, opens Play checkout, processes
purchases/restores, applies grants, and consumes coin packs or acknowledges the
permanent Multimedia Package. The project owner has confirmed this purchase,
verification, grant, and finish flow was exercised end-to-end by a real tester.
Do not disable paid content based on an unverified assumption about Firestore.

The release checkout path requires a valid `NTB_PLAY_LICENSING_KEY` so the
client-side Play signature check can run. Product IDs and availability must also
be configured in Play Console, and real checkout must be tested from a Play-
delivered build with an eligible tester account. A sideloaded APK cannot query
Play's production catalogue.

`GameStore` records the accepted purchase in its local UID-scoped journal, applies
the grant, attempts the Firestore mirror, and reports `cloudSynced` separately.
Play finishing occurs after the grant path: coin packs are consumed, while the
Multimedia Package is acknowledged. Restore queries Play-owned products and uses
the same purchase handling path.

## Concrete verification boundary

`PlayVerifier` runs in the client. It checks the Play purchase state, package name,
and product ID. The licensing-key signature check is currently diagnostic: a
signature mismatch is recorded but is not itself a rejection, and the app does
not call Google's Play Developer API to re-check current purchase state.
Consequently, a modified client or a refund/chargeback after purchase may not be
caught by this client-only path. This is a concrete hardening concern; it is not
evidence that the normal Google Play purchase flow is broken, and it is not a
reason to disable monetization.

If server-side verification is added later, it should validate purchase tokens
against Play, bind grants to the expected account/product, handle refunds and
revocations, and remain idempotent. Keep that work separate from the enabled
client billing path unless a verified release blocker is found.

## Firestore mirror and account persistence

The checked-in Spark-plan `firestore.rules` allow an authenticated owner to
write their own `players/{uid}` document, including economy fields. Owners can
read/create purchase and failure ledger rows while their player document exists;
ledger updates are denied, and deletion is allowed only after the parent is gone.
This is an intentional client-trusted Firestore mirror model, not Play receipt
verification: the rules cannot validate a Google Play token, and a modified
client can write its own economy fields. `GameStore` reports the Firestore mirror
separately from the local grant through `cloudSynced`. If a test or release reports
`cloudSynced == false`, compare the deployed rules and environment with this
checked-in model; do not infer from the mirror status alone that Play checkout,
verification, grant, or acknowledgement is broken.

Because coin packs are consumable, a failed account mirror can affect balance
recovery after reinstall or on another device. Confirm the actual deployed
persistence path as part of QA. The non-consumable Multimedia Package can be
restored from Google Play. These are persistence checks, not a reason to make the
premium story free.

## Reserved product IDs

| Product id | Intended effect | Play completion |
| --- | --- | --- |
| `coins_100` | 100 coins | Consume after grant |
| `coins_500` | 500 coins | Consume after grant |
| `coins_1500` | 1,500 coins | Consume after grant |
| `multimedia_pack` | Permanent package entitlement | Acknowledge after grant |

## Account deletion

`AccountDeletion` removes story collections, deletes the player document, deletes
purchase/failure subcollections after the parent is gone, then deletes the Firebase
Auth user. Verify this ordered teardown against the live rules and any purchase
records outside Firestore before release.
