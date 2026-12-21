# Google Play Console setup notes

This is a project checklist, not current Play policy or account-specific advice.
Console labels and requirements change; ask the project owner to confirm this
account's current merchant, testing, review and release requirements before
acting. No launch date or payout eligibility is inferred here.

> **Current release: paid products are disabled.** There is no trusted purchase
> grant/spend backend in this repository. `StoreSkus.paidEconomyEnabled` is
> `false`, the app does not load Play products or open checkout/restore, and all
> premium story content is included free. The checked-in `firestore.rules` now
> denies client economy and ledger writes, but has not been emulator-validated or
> confirmed deployed to the live project. Do not activate products for production.
> If an older live app can still charge against active products, disable those
> products before deploying restrictive rules. Re-enable paid sales only after a
> trusted backend and rule tests exist; see [payments.md](payments.md).
>
> Play merchant/payout setup is separate from Firebase authorization. Confirm any
> hosting/billing requirement for a future trusted backend with the project owner.

---

## 0. What you are setting up, and why it is two separate accounts

Two different Google accounts get confused constantly, so before anything:

| Account | What it is for | Do you have it |
| --- | --- | --- |
| **Play Console** (developer account) | Products, prices, merchant setup, testing and review. | Project owner must confirm current access and account status. |
| **Firebase** | The app uses Firebase Auth and Firestore for account and cloud data. | Confirm the live project and plan with the project owner. |
| **Trusted backend hosting** | Required for the paid-economy architecture described above. | Not configured in this repository; confirm project eligibility and costs before selecting a backend. |

Merchant setup, Firebase plan eligibility, and trusted-backend hosting are
separate questions. Confirm each for this project; resolving one does not remove
the paid-economy security gate described above.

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

## 2. Reserved product IDs — do not activate for production

The app source retains these identifiers for a future trusted-backend billing
implementation. The current release does not query Play for them and does not
charge for them; the coin packs and Multimedia story content are not paid in
this build.

| Product id | Intended future product | Intended future effect |
| --- | --- | --- |
| `coins_100` | Starter Pack | 100 coins after trusted grant |
| `coins_500` | Relay Pack | 500 coins after trusted grant |
| `coins_1500` | Deep Water Pack | 1,500 coins after trusted grant |
| `multimedia_pack` | The Multimedia Package | Permanent package entitlement after trusted grant |

Do not create or activate these products for production sales until the backend,
Firestore authorization tests, and release switch are implemented and reviewed.
If products already exist, keep them inactive. Check whether an older app
version still in circulation can reach them before changing live product status.

Future product/merchant prerequisites are account-specific and may change. Ask
the owner to confirm the current Console requirements before any future
activation; product setup does not authorize economy writes in the app.

### Future product setup (after the backend gate)

Only after [payments.md](payments.md)'s trusted-backend steps and tests are
complete should an owner create or activate products. Then verify the current
Play Console flow, exact product IDs, regional prices, account status, and test
track requirements. Do not use these source identifiers as permission to accept
real money in the current build.

### What the current app should show

The store is closed by design: it does not ask Play for a catalogue, and it says
all premium choices and Multimedia content are included. An empty Play product
list is not a setup error in this release. If the app offers a checkout button or
shows a paid price, stop release and investigate the build/version before
publishing.

---

## 3. Licensing key (optional client diagnostic)

The licensing key is public client-side material. `PlayVerifier` can run a
local signature diagnostic with it, but neither that check nor key presence is
trusted server verification. It does not authorize writes to Firestore.

No key is needed for this safe release: the store is disabled regardless, and
both CI workflows allow a release build without the key. Do not configure or
publish it as a prerequisite for enabling paid products.

If a future backend-backed release uses the diagnostic, obtain the key from the
Play Console licensing page and pass it as `NTB_PLAY_LICENSING_KEY` (a repository
variable, not a server credential). The build validates a supplied key; a bad
value fails the build. See [payments.md](payments.md) for the actual trusted
verification requirement.

---

## 4. Release build and test-track checks

### Upload to a test track

1. Build the AAB: **Actions → Build Android APK → Run workflow**, `build_type:
   aab` (or `tool/build.sh aab` locally).
2. Sign it with the release keystore; Play rejects debug-signed bundles. See
   [release-signing.md](release-signing.md).
3. Use the current Play Console flow to upload the bundle to a suitable test
   track and confirm any account-specific test/review requirements.

### Verify this safe release

Install the build from the intended track and check the store says premium story
content is included and in-app purchases are disabled. Confirm the coin-gated
story choices, Hacking Tool and Multimedia content remain available without a
purchase. There should be no Play catalogue lookup or checkout button. Do not
activate products or place a test order in this build.

### Future billing validation

Only after the trusted backend, restrictive Firestore authorization, emulator
rule tests, and end-to-end purchase handling are deployed should a project owner
configure a test track and license testers. Then verify token validation,
account binding, idempotent grant/spend, recovery, acknowledgement/consumption,
refund handling and deletion behavior. A local signature test alone is not proof
of secure billing.

---

## 5. The rest of the listing (not payments, but it blocks release)

Paid checkout is disabled in this release. Complete the Play forms against the
actual app version and live Firebase data, not the future product table above.

### Data safety — the form that needs a deletion route

Play Console → **Policy → App content → Data safety**. Confirm every answer with
the project owner and the data actually retained by the deployed Firebase
project. Google account details and story progress are used for account and
cloud-save functionality. Purchase history may remain from earlier versions;
this build does not create new paid orders or purchase-ledger rows. Declare any
legacy data that is still retained, and revisit the form before enabling future
sales.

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

Play says this on upload and it is safe to ignore for now:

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

**Why this project has none.** `android/app/build.gradle` sets
`ndk { debugSymbolLevel "none" }`, and `tool/build_aab.sh` knowingly tolerates
Flutter's upstream "failed to strip debug symbols" regression so that a valid
bundle is not thrown away over a post-build check. Turning symbols on means
changing `debugSymbolLevel` to `"symbol_table"` — which also changes what the
build script has to tolerate, so it is not a one-word change.

**When to do it.** This is not a default release gate. If Android Vitals shows
native crashes you cannot act on, treat symbol changes as a separate fix and
verify them with a build before relying on the result.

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

1. Confirm the intended release uses `StoreSkus.paidEconomyEnabled == false`.
   The store must not query products or open checkout, and all premium story
   content must remain playable for free.
2. Review `firestore.rules`, then require the Firestore emulator suite in
   `firestore-rules-tests/` to pass. It covers player creation/update, economy
   fields, story subcollections, ledgers and deletion ordering. This workspace
   cannot run the emulator, so confirm the branch's CI result before release.
   Deploy only after validating the rules against the live app's writes, and
   confirm deployment with the project owner.
3. Check whether any older live app can still charge against products. Disable
   those products before deploying restrictive rules if it can.
4. Verify account deletion in the live project. The client deletes story
   collections, then the player document, then purchase/failure ledgers, then the
   Auth user. Retry behavior and partial failures must be tested.
5. Configure production signing, build an AAB, and upload to a suitable test
   track (§4 and [release-signing.md](release-signing.md)). A licensing key is
   optional and does not authorize purchase grants.
6. Complete data safety, privacy policy, content rating, screenshots and app
   access fields using the actual current data practices (§5).
7. Confirm any current testing/review requirements in Play Console; do not rely
   on old durations or assumed dates.
8. Run device QA and the release checklist. Do not enable paid sales until a
   trusted grant/spend backend and end-to-end tests are deployed.

### Launching without payments

This branch implements a free safe mode: paid checkout, restore, client grants
and coin spending are disabled; balances are ignored; all premium choices and
Multimedia content are included. The checked-in rules also deny client writes to
economy fields and purchase rows. This does not by itself prove the rules have
been deployed to the live project; verify deployment before release.

A free app launch still depends on the project's account-specific Play, privacy,
signing, data-safety and review requirements. Product activation is not required
for the current build and must stay off if an older client could still charge.

### Future purchase testing

Do not make a test order with this build. After a trusted backend is deployed,
use a suitable internal test track and license tester to validate purchase-token
verification, account binding, duplicate delivery, grants, spending, refunds,
restore, consumption/acknowledgement and account deletion. A licensing key or
client receipt test alone is not proof of trusted verification.

---

### Premium story content in the current free release

The app defaults the Multimedia Package entitlement to included for every
player. Premium choices and Hacking Tool boosts therefore bypass coin spending,
and the full Multimedia archive is available. This is intentional free-release
behavior, not a purchase grant and not proof of any paid economy. Keep the
`paidEconomyEnabled` switch off until a trusted backend and verified rules exist.

---

## 7. When something is wrong

| What you see | What it means |
| --- | --- |
| Store says premium content is included and purchases are disabled | Expected in this release. No Play catalogue lookup or checkout should occur. |
| A paid price or checkout button appears | Unexpected: confirm the installed version and `StoreSkus.paidEconomyEnabled`; do not make a purchase. |
| A coin-gated choice appears unavailable | The free-mode entitlement should unlock it. Check `EconomyNotifier` initialization and the saved interpreter flag. |
| Account deletion says the server refused | The deployed rules may be missing or may not match the ordered teardown. Check rules/deployment and account-deletion logs; do not broaden economy writes. |
| Account deletion asks you to sign in again | Google requires a recent sign-in to delete an account. Sign in, then retry deletion. |

## 8. Trusted server-side economy

Trusted server-side grant and spend authorization is required before paid
products can return. The current client checks and device ledger are not
payment authority. Checked-in Firestore rules deny client writes to economy
fields and purchase rows. The automated emulator suite is configured in CI;
this workspace has not run it and live deployment is unconfirmed. Do not claim
paid products are secure on that basis.

A future service must verify each Play purchase token with Google's Android
Publisher API, bind it to the expected product/package/account, grant idempotently
with server credentials, and spend coins server-side. Keep rules deny-by-default
for economy values and purchase rows. Coordinate backend identity, account
deletion, Play acknowledgement/consumption, hosting costs and recovery behavior
as one architecture. See [payments.md](payments.md).
