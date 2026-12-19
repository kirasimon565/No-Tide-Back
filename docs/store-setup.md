# The store

Two things have to exist outside this repository before a player can be
charged, and neither of them can be committed: the products in Play Console, and
the server credential that proves a purchase is real.

## 1. Products in Play Console

Play Console → (this app) → **Monetise → Products → One-time products**. Create
these four, with exactly these ids:

| Product id        | What it is                                        |
| ----------------- | ------------------------------------------------- |
| `coins_100`       | 100 coins — consumed, can be bought again         |
| `coins_500`       | 500 coins — consumed                             |
| `coins_1500`      | 1,500 coins — consumed                           |
| `multimedia_pack` | the entitlement — acknowledged and kept          |

Until they exist the app is honest about it: the store sheet loads Play's
catalogue when it opens, shows Play's own formatted price on each tile when a
product exists, and prints "this build has no products on Google Play yet"
instead of a BUY button that cannot work. No charge is attempted.

Play rejects any new app or update built on **Play Billing 7 or lower** (the
deadline was 31 August 2026, the extension closed 1 November 2026). This build is
on `com.android.billingclient:billing:8.0.0`. The next deadline in that cycle is
31 August 2027, for Billing 8 itself.

## 2. Verification happens on the phone

There is no function to deploy, and no Firebase plan to upgrade.

Play signs every purchase with the app's **licensing key**. The app ships the
*public* half of that key and checks the signature itself
(`lib/services/play_signature.dart`), so a receipt that was edited after Google
issued it — a `coins_500` order rewritten to claim `coins_1500` — is rejected
before anything is granted.

The key comes from Play Console → **Monetise with Play → Monetisation setup →
Licensing**, and is passed into the build:

```
export NTB_PLAY_LICENSING_KEY='<the key>'
tool/build.sh aab
```

In CI it is the repository **variable** `NTB_PLAY_LICENSING_KEY`
(Settings → Secrets and variables → Actions → Variables). A variable, not a
secret: it is a public key, and publishing it lets someone check a purchase, not
forge one.

**Without it, release builds refuse every purchase.** The store sheet notices
(`PlayVerifier.isConfigured`), closes itself, and says nothing will be charged.
That is the safe direction — but it also means a build without the key cannot
sell anything, which is why the build summary in CI prints whether the key was
found.

### What this does not catch, on purpose

Verifying against Play's Developer API would also catch refunds, chargebacks and
cancelled orders, because it reads the live state of the purchase. This check
reads the receipt Google signed, so it catches forgery but not a later refund.

That trade was made for one reason: the Developer API needs a service account
and a Cloud Function, Cloud Functions need the Blaze plan, and Blaze needs a
billing card. The full reasoning, and what it would take to change the decision
later, is in [payments.md](payments.md).

## The order, which is load-bearing

```
buy → verify with Play → grant in Firestore → finish
```

* **grant before finish**: a consumed coin pack cannot be re-delivered. If the
  grant failed after finishing, the money is gone.
* **never finish an unverified purchase**: leaving it open is what makes Play
  hand it back, and the app then finishes it on a later launch
  (`GameStore._recoverDelivered`, wired in the constructor).
* **a pending payment is not a purchase**: `purchaseState != 0` grants nothing
  and finishes nothing; Play re-delivers when the payment clears.
* **release builds refuse to grant without verification.** Debug builds warn and
  allow it, which is what makes a sandbox grant usable on a device.

## Restore

`restorePurchases` asks Play for the account's own list (`queryPurchases`), then
reads `players/{uid}`. Between them, a reinstall or a new phone recovers the pack
and any unconsumed coins, with no third party in between.

## There is no billing SDK

Google Play is the only rail and the app talks to it directly: `PlayBilling.kt`
holds the `BillingClient`, `play_signature.dart` verifies the signature Google
puts on every receipt, and `GameStore` owns the order of operations above.
`purchases_flutter` was removed along with RevenueCat. A build installed from the Galaxy Store or the
Amazon Appstore recognises itself and says purchases are Play-only, rather than
offering a payment sheet that could never complete.

## 3. Store graphics

The screenshots, icon and feature graphic are generated rather than captured —
see [store-graphics.md](store-graphics.md).

## 4. Signing

The `.aab` has to carry your production certificate, and CI now refuses to
publish one that does not. Start at [release-signing.md](release-signing.md):
`tool/setup_signing.sh <keystore>` does the install and prints the secrets.

## 5. Before you publish

See [release-checklist.md](release-checklist.md): the checks the code already
enforces, and the ten things only a person can do in the Play Console.
