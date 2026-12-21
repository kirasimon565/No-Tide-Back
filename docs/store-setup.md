# Google Play store setup

## Current release policy: purchases disabled

No trusted Play purchase-grant or coin-spending backend exists in this
repository. `StoreSkus.paidEconomyEnabled` is therefore `false`: the app does not
load the Play catalogue, open checkout, or restore purchases. All premium story
choices and Multimedia content are included free, and coin-gated choices do not
require a balance. Do not activate the reserved products for production sales.

The checked-in Firestore rules deny client writes to economy fields and purchase
rows. They are not proof that the live Firebase project has deployed these
rules; verify the project before release. If an older app version can still
reach active Play products, disable those products before deploying restrictive
rules, or players could pay without receiving a grant.

See [payments.md](payments.md) for the required trusted-backend work to re-enable
paid products. A client-side signature/key check is not trusted server
verification and does not authorize Firestore writes.

## Reserved Play product IDs

These IDs and their intended effects are retained for future backend-backed
sales, but must not be enabled for production now:

| Product id | Intended effect | Type |
| --- | --- | --- |
| `coins_100` | 100 coins | Consumable |
| `coins_500` | 500 coins | Consumable |
| `coins_1500` | 1,500 coins | Consumable |
| `multimedia_pack` | Permanent Multimedia Package | Non-consumable |

## Future billing setup

After the trusted backend and rules tests described in [payments.md](payments.md)
are deployed and reviewed, configure Play products and testing tracks. Play
Billing is currently `8.0.0`; check current Play Console requirements before
uploading. A Play-delivered test install is required for real billing tests; a
sideloaded APK is not a valid billing test.

`NTB_PLAY_LICENSING_KEY` is public client-side verification material only. Its
presence does not make a purchase or Firestore grant trusted. The current release
workflow still carries existing key validation; it is no longer required to
open a purchase flow because the flow is disabled.

## Store graphics and signing

The screenshots, icon and feature graphic are generated rather than captured —
see [store-graphics.md](store-graphics.md).

The `.aab` must carry the production certificate, and CI refuses to publish one
that does not. Start at [release-signing.md](release-signing.md):
`tool/setup_signing.sh <keystore>` installs the keystore and prints the secrets.

See [release-checklist.md](release-checklist.md) for the current checks and
manual Play Console steps.
