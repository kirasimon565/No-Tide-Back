# Google Play Console setup notes

This is a project checklist, not current Play policy or account-specific advice.
Console labels and requirements change; ask the project owner to confirm this
account's current merchant, testing, review and release requirements before
acting. No launch date or payout eligibility is inferred here.

> **Current release: Google Play Billing is enabled.**
> `StoreSkus.paidEconomyEnabled` is `true`; the store loads the configured Play
> products and supports checkout, restore, grants, and Play acknowledgement or
> consumption. The project owner has confirmed a real-tester end-to-end purchase
> test. The checked-in Spark-plan `firestore.rules` allow an authenticated
> owner to write their own player document, including economy fields. Purchase
> and failure rows are owner-readable; creates require the parent, updates are
> denied, and deletes are allowed only after parent removal. Confirm the live
> project uses these rules when checking cloud sync. This is client-trusted
> persistence, not server-side Play receipt verification, and is not a reason to
> disable the tested Play storefront.
>
> Play merchant/payout setup is separate from Firebase authorization. A future
> server-side verification path is a hardening option, not the condition for
> keeping the currently tested billing flow enabled.

---

## 0. What you are setting up, and why it is two separate accounts

Two different Google accounts get confused constantly, so before anything:

| Account | What it is for | Do you have it |
| --- | --- | --- |
| **Play Console** (developer account) | Products, prices, merchant setup, testing and review. | Project owner must confirm current access and account status. |
| **Firebase** | The app uses Firebase Auth and Firestore for account and cloud data. | Confirm the live project and plan with the project owner. |
| **Optional verification backend** | Future server-side purchase-token and coin-spend hardening. | Not configured in this repository; it is not a prerequisite for the currently enabled Play flow. |

Merchant setup, Firebase plan eligibility, and optional backend hosting are
separate questions. Confirm any future hosting and billing requirements with the
project owner; none of these questions changes the current paid-store switch.

---

## 1. Payments profile and payout setup

Account-specific merchant eligibility and payout requirements have not been
revalidated for this project. Earlier notes about Egypt, EGP/USD, WorldFirst,
Egypt Post, payout thresholds, selling without a payout method, unverified-bank
consequences, and changing the payments-profile country are not current policy
advice and must not be used as instructions.

Before creating or changing a payments profile or adding payout details, ask the
project owner to confirm the current requirements in this Play Console account
and, where needed, with official Play support. Confirm all of the following for
this exact account:

- merchant eligibility and accepted payments-profile country/entity;
- required identity, address, and tax information;
- supported payout methods, currencies, recipient-country and account-holder
  rules, and any bank routing details the form requires;
- payout schedule/threshold and the current consequences of a missing or
  unverified payout method;
- the supported process and effects of changing a payments-profile country.

Use only accurate details belonging to the actual account holder. Do not enter a
third party's or hypothetical bank details to test the form, and do not put bank
account numbers in repository files, public issues, or support messages. Keep a
dated copy of any official, account-specific answer outside this repository.

Console labels and navigation change. Open the payments/monetisation area from
the current Play Console UI, and follow its prompts only after the project owner
has confirmed the account-specific requirements. This setup is separate from
the Firestore security gate above: payout configuration does not authorize
purchase grants or coin spending in the app.

---

## 2. Active product IDs

The app queries Play for these in-app products and uses the returned localized
price in the store sheet. Confirm each ID, product type, status, and regional
price in the project's Play Console listing and test track.

| Product id | Product | Effect | Type |
| --- | --- | --- | --- |
| `coins_100` | Starter Pack | 100 coins | Consumable |
| `coins_500` | Relay Pack | 500 coins | Consumable |
| `coins_1500` | Deep Water Pack | 1,500 coins | Consumable |
| `multimedia_pack` | The Multimedia Package | Permanent package entitlement | Non-consumable |

Product setup and merchant requirements are account-specific. Verify the active
catalogue and test with a Play-eligible tester account; source identifiers alone
do not confirm product availability.

### What the current app should show

The store queries Play and offers the products Play returns. It shows a clear
unavailable-product or unavailable-checkout message when the catalogue, install
source, or required licensing key is missing. A paid price and checkout button
are expected on an eligible Play test install with products configured.

---

## 3. Licensing key (required for release checkout)

The licensing key is public client-side material. The release purchase flow
requires `NTB_PLAY_LICENSING_KEY` to be configured so the local signature check
can run. The key and local check are not server-authoritative purchase-state
verification and do not authorize Firestore writes.

Obtain the key from the Play Console licensing page and pass it as a repository
variable or secret to the release workflow. The workflow validates a supplied
key; a bad value fails the build. If no key is configured, a release build can
still complete, but checkout is unavailable. See [payments.md](payments.md) for
the exact client-verification boundary.

---

## 4. Release build and test-track checks

### Upload to a test track

1. Build the AAB: **Actions → Build Android APK → Run workflow**, `build_type:
   aab` (or `tool/build.sh aab` locally).
2. Sign it with the release keystore; Play rejects debug-signed bundles. See
   [release-signing.md](release-signing.md).
3. Use the current Play Console flow to upload the bundle to a suitable test
   track and confirm any account-specific test/review requirements.

### Verify active billing

Install the signed build from the intended Play test track with a license-tester
account. Confirm Play returns the configured products and localized prices; then
test a purchase, the client verification result, grant, coin consumption or
package acknowledgement, restore, pending state, cancellation, and duplicate
re-delivery. Record `PurchaseResult.cloudSynced` separately from whether the Play
transaction completed. A local signature diagnostic does not prove current
refund/revocation status; see [payments.md](payments.md).

---

## 5. The rest of the listing (not payments, but it blocks release)

Paid checkout is enabled in this release. Complete the Play forms against the
actual app version, active product catalogue, and live Firebase data.

### Data safety — the form that needs a deletion route

Play Console → **Policy → App content → Data safety**. Confirm every answer with
the project owner and the data actually retained by the deployed Firebase
project. Google account details and story progress are used for account and
cloud-save functionality. The app also processes Google Play purchase data and
retains account-scoped purchase/grant records; declare the data and purpose
accurately for the deployed build, and confirm retention/deletion against the live
setup.

* **Advertising ID (AdMob):** rewarded ads are live in 3.0.0, so declare
  **Device or other IDs → Advertising ID** as collected and shared (with Google
  AdMob), purpose **Advertising or marketing**; ad-serving device/IP data rides
  the same declaration. In the EEA/UK, UMP consent gates ad requests and a
  decline serves limited ads — the declaration covers the deployed build either
  way. Separately, **App content → Ads** must say **Yes, contains ads**. Publish
  the updated privacy policy and `delete-account.php` on the studio site first,
  then set the Data safety deletion URL to the deletion page (not a policy
  anchor).

* Encrypted in transit: verify against the live setup.
* Users can request deletion: confirm the deployed in-app route and server rules.
  The path is the player's dossier → **Delete my account** → tick the box → type
  `delete`. The client removes saves, chat, profile, legacy purchase records,
  local data and Firebase sign-in, in that order; verify the route on the live
  project before submitting.
* Crash-report categories and identifiers must match the current Firebase
  Crashlytics configuration and policy.

### Privacy policy

A URL that opens **without signing in**. It can be a page on GitHub Pages, a
Notion page set to public, a Google Doc published to the web. It must name the
studio, say what is collected, say how to delete it, and give a contact address.

**The text is written: [`privacy-policy.md`](privacy-policy.md).** Two blanks to
fill before publishing — the date and a support email.

**Publish it on the studio site, not GitHub Pages.** `eyeswatching-games.pp.ua`
already exists and is already in the store listing as the developer website, so
putting the policy on the same domain means one consistent identity rather than
a `github.io` URL that looks like a different outfit. Any of these work:

* `https://eyeswatching-games.pp.ua/privacy.php` — matches the existing
  `game.php` / `games.php` pattern.
* `https://eyeswatching-games.pp.ua/privacy-policy.html` — static file.

**Deployment status: not verified in this checkout.** Earlier project notes say
`privacy-policy.php` and `delete-account.php` were deployed and reachable, but
this repository contains no `site/` directory and this branch cannot confirm
that either page is still live or matches the current source. Before submission,
open both URLs in a signed-out/private browser and compare the published policy
with [`privacy-policy.md`](privacy-policy.md), including its updated Play payment
and refund wording. The routes recorded in earlier notes are:

* Privacy policy URL → `https://eyeswatching-games.pp.ua/privacy-policy.php`
* Deletion URL → `https://eyeswatching-games.pp.ua/delete-account.php`

Do not mark the console fields complete until both pages are reachable over
HTTPS without signing in and the policy copy is current.

**One page containing both is fine — but the deletion route has to exist as its
own URL.** A policy page that mentions deletion in a section does not satisfy
Play's *account deletion* requirement; the Data safety form has a **separate
field for a deletion URL**, and reviewers click it. A section anchor
(`privacy-policy.php#deletion`) may be accepted or may be rejected depending on
the reviewer, so the reliable option is a second PHP file that reuses the
policy's header and footer and contains only the deletion instructions.

If a second page is genuinely not possible, the anchor is worth trying — but
treat it as a coin flip, and know that a rejection there costs a review cycle,
not just an edit.

The in-app route is what earns "yes, in-app" on the form. The URL is what covers
the person who has already uninstalled, which is the case the form is really
probing.

Whatever you publish, open the URL in a private window before pasting it into
Console. A page behind a sign-in is the most common reason this field is
rejected — and check it over `https`, since the site must serve the policy over a
secure connection for Play to link it.

### Debug symbols

If Play reports that native symbols are missing, do not dismiss it until the
AAB has passed `python3 tool/verify_aab_symbols.py` and the Play Console status
has been checked after upload:

> This App Bundle contains native code, and you've not uploaded debug symbols.
> We recommend you upload a symbol file...

**What it means.** Most of the game's logic is Dart, compiled into `libapp.so` —
which is native code. When a release build is made, the *names* of functions and
line numbers are stripped out of the shipped binary to make it smaller. The
stripped names live in a separate symbol file. If you give Play that file, it can
turn a crash's raw memory addresses back into function names and line numbers.

**What it costs you to ignore it.** A crash that happens *inside* Flutter's
engine — rendering, the Dart VM itself — shows up in Play Console's Android
Vitals as addresses with no names. A crash in *game code* is a Dart exception,
and Dart exceptions go to Crashlytics with a real Dart stack trace, the scene
key and the thread id, symbols or no symbols. Since the game is Dart and the
engine is Google's, the unsymbolicated case is the rarer one and the less
actionable one.

**What this project does.** `android/app/build.gradle` sets
`ndk { debugSymbolLevel "SYMBOL_TABLE" }` so Play receives compact native
symbol tables for the ABIs in the AAB. That gives function names for native
crash stacks without the larger source-level payload of `FULL`. Verify the
Flutter engine and app-library symbol entries in the generated AAB before
publishing; a successful signature check alone does not prove symbolication.

Dart obfuscation symbols and Crashlytics are separate. This setting does not
change Dart stack traces or replace any Dart `--obfuscate` mapping file.

### Google sign-in: the SHA-1 that has to match

The item most likely to be missed, because **nothing in the build fails when it is
wrong**. Sign-in fails on the device with a `PlatformException` and looks like a
bug in the game.

`android/app/google-services.json` contains exactly **one** Android OAuth client,
bound to a single certificate fingerprint — currently `8aa5d6c6…`. Play only lets
an app sign in if the SHA-1 presented by the *installed* app matches a client in
the Firebase project. With Play App Signing, Google re-signs every install with
**Play's** key, so the certificate on a tester's phone is the Play app-signing
certificate, not the upload key in `ANDROID_KEYSTORE_BASE64`. If the config only
knows your upload key, the testers' sign-in fails.

The order that avoids it — the fingerprint cannot be copied until a bundle exists
in Console:

1. Create the app in Play Console with package `com.eyeswatchinggames.no_tide_back`
   and upload one bundle, so Play generates its app-signing key.
2. **Setup → App signing** → copy the **SHA-1 certificate fingerprint**.
3. Firebase console → project `no-tide-back` → Project settings → Your apps →
   the Android app → **Add fingerprint**. Add the upload-key SHA-1 too, so
   internal builds and Play-signed builds both work.
4. Download the refreshed `google-services.json` and replace
   `android/app/google-services.json`. **Commit it** — it is not a secret.
5. Rebuild. The Firebase plugin reads this file at build time, so the running app
   does not change until a new bundle is uploaded.

If you enable Play App Signing, the app-signing key cannot be changed later
without a support request — copy the fingerprint, do not guess it.

#### When sign-in still fails after adding the fingerprint

The message names the SHA-1, which is right for the symptom and misleading for
the cause. Four things have to be true, and they are not the same thing:

1. **The installed app must be signed by a fingerprint Firebase knows.** Check
   which install you are testing: the Play one, or an APK sideloaded from an
   earlier run. A sideloaded build carries the *upload* key, so it fails even
   when Play's fingerprint is registered. Uninstall both, install only from the
   closed-test link, and retry.
2. **The config must be in the build you installed.** `google-services.json` is
   read at build time. Editing it and uploading a bundle does nothing until a
   *new* bundle containing that edit is built and rolled out. Confirm the app
   version on the device is the one whose run used the new file.
3. **The Google Cloud OAuth client must still match.** Firebase's fingerprint
   entry drives the service config, but the sign-in itself is validated against
   the Android OAuth *client* in the Cloud project (`APIs & Services →
   Credentials`, project `no-tide-back`). If that client is restricted or was
   recreated, a correct fingerprint set still fails.
4. **Play may re-sign twice.** With Play App Signing there is an *app signing
   key* and, when you upload your own keys, a separate *upload key*. Copy the
   fingerprint from **Setup → App signing** — the one labelled app signing
   certificate — not from a certificate page that shows the upload key.

**Read the right block.** The App signing page has two certificate blocks with
near-identical buttons, and picking the wrong one produces a fingerprint that is
real, registered, and useless for verifying Play installs:

| Block | What it is | Needed for |
| --- | --- | --- |
| **App signing key** → Classical key | the current key Play signs with | Firebase (Android 13–16) |
| **App signing key** → Post-quantum key | ML-DSA-65 half of the pair | Firebase (Android 17+) |
| **Upload key** | *your* keystore | signing the bundle, and sideloaded builds only |

The **Upload key** block is the trap: it looks like the important one and its
fingerprints legitimately match a sideloaded build, which then signs in fine.
A sideload working proves nothing about Play.

Three further checks on that page:

* **Install base** under the app signing key is the share of *installs* Play has
  moved to that key. A new key shows `0.0%` for days; it is not the share of
  devices that can verify it. `Previous app signing keys` reveals how recently
  the current key took over.
* **Digital Asset Links JSON** further down contains the **SHA-256 of the app
  signing key**. That is a free, unambiguous way to identify which key is
  current: compare it with the SHA-256 the app prints.
* **Copy all certificate fingerprints** copies every one of them at once, which
  is a faster way to fill Firebase than copying four values by hand.

**Quantum-ready hybrid signing changes the count.** New apps are enrolled by
default, and then **Setup → App signing** lists a *classical* key and a
*post-quantum* key — and Play's own help says to register fingerprints for
**three** keys: the new classical key, the post-quantum key used on Android 17+,
and the older classical key that Android 16 and below still verify with. A user
report on a Play-installed build shows the *post-quantum* SHA-1 being the one the
device presents, which is why registering only the "classical key SHA-1" fails.

So with hybrid signing the list to register in Firebase is:

| Key | Where it comes from |
| --- | --- |
| Upload key (SHA-1, SHA-256) | your keystore — the one in the build summary |
| App signing key, classical | Play Console → App signing |
| App signing key, **post-quantum** | Play Console → App signing, second section |
| Deployment certificate, if offered | *Download certificates* on the same page |

**Download certificates** on that page gives a ZIP of three DER files:

| File | What it is |
| --- | --- |
| `hybrid_classical_cert.der` | classical half of the hybrid pair (Android 13–16) |
| `hybrid_pqc_cert.der` | post-quantum half (Android 17+), hence the larger file |
| `deployment_cert.der` | the certificate Play actually distributes with |

Each one's fingerprint is computed from the DER, not from a keystore. The
simplest route needs no computer: open the `.der` in a *certificate viewer* app
from Play (search "certificate viewer"), which shows the SHA-1 as
`AA:BB:CC:…`. Or, with a computer:

```sh
openssl x509 -inform der -in hybrid_pqc_cert.der -noout -fingerprint -sha1
openssl x509 -inform der -in hybrid_pqc_cert.der -noout -fingerprint -sha256
```

Certificates are public — they contain no private key — so sharing them is safe.
The reliable way to find the one your device actually uses: install from Play,
fail a sign-in, and read the certificate list the app now prints. It cannot be
guessed from the console, because which key verifies depends on the Android
version of the device.

Four fingerprints can legitimately be registered: upload key, Play app signing
key, and the debug key if a debug build is ever installed. Their base64 form (the
`client_id` line in a regenerated config) is what Firebase actually emits:

```
1bf655d74655825d0bed52529335c84d8e747c0b  ->  1CDZt7IpWaX1VmgVfJbHhDVDc2o=
8aa5d6c6f9cf525037c26f4af66e321cfe5fbe6b  ->  aPv5ouQBe4PrfCDzEm0PnuUKbw8=
```

**A fifth cause, and the one that survives the other four: the Google Sign-In
plugin version.** `pubspec.yaml` pins `google_sign_in: ^6.2.1`. From Google Play
Services 24.x, Google deprecated the legacy `requestIdToken` flow that plugin
version uses. The symptom is exactly this: `sign_in_failed` with status `10`, on
a correctly configured project, with the right fingerprints, on the right build.
Nothing about the app's configuration is wrong and no amount of fingerprint work
fixes it.

The check is one line in the log:

```
adb logcat | grep -iE "sign_in_failed|Auth.GOOGLE_SIGN_IN_API|12500|10:"
```

A message mentioning the legacy API, or `12500`, means the fix is a plugin
upgrade to `google_sign_in: ^7.x` — which changes the API (`GoogleSignIn.instance`,
`initialize()`, `attemptLightweightAuthentication()`), not just the version
number.

**That migration is done** (`game_store.dart`): singleton plus a once-only
`initialize()`, `authenticate()` instead of `signIn()`, a synchronous
`authentication.idToken`, and `GoogleAuthProvider.credential(idToken:)` without an
access token — v7 deliberately keeps the access token out of the authentication
result, and Firebase does not need one. Failures are mapped from
`GoogleSignInExceptionCode` instead of string-matching "10", because v7 replaced
platform codes with typed ones.

**One v7 requirement that is easy to miss:** Android's Credential Manager needs a
**web** OAuth client id as `serverClientId`, and it reads it from the
`oauth_client` entry with `client_type: 3` in `google-services.json`. This project
has exactly one such entry, so omitting the argument works. If that entry is ever
removed, sign-in fails with `clientConfigurationError` even though every SHA-1 is
registered.

### A fingerprint added in Firebase does not need a new build

`google-services.json` carries **OAuth client IDs, API keys and the hashes that
were registered when it was generated** — Play Services sends the *live* SHA-1 of
the installed APK to Google at sign-in time. Firebase's fingerprint list is read
server side. So:

* adding or fixing a fingerprint in Firebase → **no rebuild**, the same AAB works
  on the next launch;
* replacing `google-services.json` → **requires a rebuild**, because the client
  IDs are compiled in. If the file changed, the currently-installed build still
  contains the old IDs.

This is why "I added the fingerprint and it still fails" is usually the wrong
build being tested — not the fingerprint being wrong. Firebase does *not* rewrite
`google-services.json` when a fingerprint is added, so re-downloading it after a
fingerprint change returns a file with the same `certificate_hash` values.

If the app still reports the error after all of the above, capture the real
exception:
`adb logcat | grep -i "sign_in_failed"`. `GoogleSignIn` puts the underlying
Play Services failure in `error.details`, and the app's message deliberately
replaces it with advice — so the log is the only place the true code appears.

### The rest

* **Content rating** — horror themes, threat, no sexual content, no gambling.
* **App access** — the game needs a Google sign-in; say so and why.
* **Target audience** — the rating follows the questionnaire, so answer it as the
  game actually is, not as you would like it to be rated.
* **Screenshots** — `docs/store-graphics/`, `phone-1` first.
* **Say it is episodic** in the short description. Episode 1 is the whole of what
  ships; that is the format.

### Production access and testing requirements

This repository does not establish whether this developer account currently has
a production-access testing gate, or what exact criteria apply. Check the live
Play Console Dashboard and ask the account owner to confirm the account type,
tester count, opt-in conditions, minimum test period, engagement criteria, and
review steps shown for this app. Older project notes mentioned a personal-account
closed test with 12 testers and 14 continuous days; treat that as historical and
unverified, not as current policy.

If the Console requires a closed test, follow its current criteria and track the
actual opt-ins and status there. Do not derive a launch date from a tester-count
day, from “Thursday the 14th day,” or from an assumed review duration. A valid
start date, satisfied account-specific criteria, completed code/security gates,
and the Console's review decision are all separate facts; this document does not
promise that a release can happen on any particular date.

The release checklist and economy-security gate remain in force regardless of
whether a closed-test requirement applies. Product setup or license testing does
not itself grant production access or authorize paid economy writes.

---

## 6. Release order and launch gates

This is a project checklist, not a statement of current Play Console policy.
Confirm account-specific Play requirements with the project owner. Do not infer a
launch date or payout eligibility from this sequence.

1. Confirm the intended release keeps `StoreSkus.paidEconomyEnabled == true` and
   uses the four active product IDs in §2.
2. Review `firestore.rules` and the Firestore emulator suite in
   `firestore-rules-tests/`. The checked-in Spark-plan rules allow each
   authenticated owner to write their own player document, including economy
   fields. Purchase and failure rows are owner-readable and append-only while the
   parent exists; updates are denied and deletion is allowed after parent removal.
   Confirm these rules are deployed in the live/test project used for the
   end-to-end purchase test. This client-trusted mirror is not server-side Play
   receipt verification.
3. Verify account deletion in the live project. The client deletes story
   collections, then the player document, then purchase/failure ledgers, then the
   Auth user. Retry behavior and partial failures must be tested.
4. Configure production signing, build an AAB, and upload to a suitable test
   track (§4 and [release-signing.md](release-signing.md)). Supply the licensing
   key required for release checkout.
5. Complete data safety, privacy policy, content rating, screenshots and app
   access fields using the actual current data practices (§5).
6. Confirm any current testing/review requirements in Play Console; do not rely
   on old durations or assumed dates.
7. Run device QA and the end-to-end Play purchase checks in §4 on the intended
   release build. Verify grant, consume/acknowledge, restore, and cloud-sync
   reporting separately.

### Current billing behavior

The active release path queries Google Play, processes purchases and restores,
grants locally, attempts the Firestore mirror, and consumes/acknowledges the Play
order. The project owner has confirmed this flow was tested end-to-end by a real
tester. An absent or mismatched Play catalogue, missing release key, or failed
cloud mirror should be diagnosed directly; do not replace the paid store with a
free entitlement as a workaround.

### Optional verification hardening

The checked-in client verifier does not call Play's Developer API; signature
mismatch is currently diagnostic rather than fatal, and refunds/revocations may
not be re-queried server-side. A trusted backend could close that gap, but this
is a separate hardening project and not a gate that turns off the existing
purchase flow. See [payments.md](payments.md).

---

## 7. When something is wrong

| What you see | What it means |
| --- | --- |
| Store says premium content is included and purchases are disabled | Check the installed version and `StoreSkus.paidEconomyEnabled`; this is not expected for the active release. |
| Play products are missing | Confirm the Play-delivered install, exact product IDs, product status, tester eligibility, and catalogue response. |
| A paid purchase reports no grant | Preserve the Play order ID; inspect the client purchase trace, local journal, grant result, and `cloudSynced` status before asking the player to buy again. |
| A coin-gated choice appears unavailable | Check account sign-in, coin balance, Multimedia entitlement, and economy-provider initialization. |
| Account deletion says the server refused | Check that the deployed rules match the ordered teardown: story children first, parent next, and purchase/failure ledgers after the parent is gone. Review account-deletion logs and the rules emulator suite. |
| Account deletion asks you to sign in again | Google requires a recent sign-in to delete an account. Sign in, then retry deletion. |

## 8. Optional server-side verification

A trusted backend can verify Play purchase tokens against Google's Android
Publisher API, bind purchases to expected products/accounts, and handle refunds
and revocations. The current client checks and local journal are not
server-authoritative. The checked-in Spark-plan Firestore rules intentionally let
a signed-in owner write their own economy fields; they do not prove that a Play
purchase occurred, and a modified client can change its own economy state. Confirm
the rules are deployed and treat server-side verification as separate hardening,
not as evidence that the already-enabled Google Play checkout and grant path is
absent.
