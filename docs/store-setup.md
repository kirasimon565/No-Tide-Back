# Google Play store setup

## Current release policy: Google Play Billing enabled

`StoreSkus.paidEconomyEnabled` is `true`. The app uses the direct Google Play
Billing implementation in
`android/app/src/main/kotlin/com/eyeswatchinggames/no_tide_back/PlayBilling.kt` for
coin packs and the permanent Multimedia Package. The purchase path loads the Play
catalogue, starts checkout, verifies the callback in the client, applies the
grant, then consumes coin packs or acknowledges the package. Restore is available
from the store sheet. The project owner has confirmed a real tester completed the
purchase/verification/grant/finish path end-to-end.

| Product id | Effect | Type |
| --- | --- | --- |
| `coins_100` | 100 coins | Consumable |
| `coins_500` | 500 coins | Consumable |
| `coins_1500` | 1,500 coins | Consumable |
| `multimedia_pack` | Permanent Multimedia Package | Non-consumable |

## Play Console and build requirements

1. Create/maintain these exact product IDs and their prices in the app's Play
   Console listing. Verify the test track and tester account are eligible.
2. Install the signed release from Google Play or a valid Play test track before
   testing real checkout. Sideloaded builds do not receive the Play catalogue.
3. Provide `NTB_PLAY_LICENSING_KEY` to the release build so the client-side
   signature check is configured. The key is public client material, not a
   server credential. CI accepts it from the repository variable or secret and
   validates its format.
4. Test purchase, callback verification, grant, acknowledgement/consumption,
   restore, pending orders, cancellation, and account switching using the live
   Play test track. Do not infer the live product state from the source IDs alone.

The checked-in Spark-plan Firestore rules allow an authenticated owner to write
their own `players/{uid}` document, including economy fields. Purchase and failure
rows are owner-readable and append-only while the parent exists; updates are
forbidden and deletion is allowed after the parent is removed. This is a
client-trusted persistence model, not server-authoritative Play verification:
Firestore rules cannot validate Play receipts, and a modified client can change
its own economy values. Confirm the deployed rules match this file and verify the
account mirror against the same environment used for the successful real-tester
flow. A failed mirror is reported separately from the Play grant
(`PurchaseResult.cloudSynced`); it is not a reason to disable the Play storefront.

The client verifier is not server-authoritative: it checks purchase state,
package, and product metadata locally; the local signature mismatch is currently
diagnostic, and there is no Play Developer API token lookup in this repository.
That is a concrete hardening opportunity, not evidence that the normal purchase
flow is broken. See [payments.md](payments.md) for the exact boundary.

## Store graphics and signing

The screenshots, icon and feature graphic are generated rather than captured —
see [store-graphics.md](store-graphics.md).

The `.aab` must carry the production certificate, and CI refuses to publish one
that does not. Start at [release-signing.md](release-signing.md):
`tool/setup_signing.sh <keystore>` installs the keystore and prints the secrets.

See [release-checklist.md](release-checklist.md) and
[play-console-guide.md](play-console-guide.md) for the manual Play Console steps.
