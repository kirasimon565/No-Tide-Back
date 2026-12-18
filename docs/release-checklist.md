# Release checklist

What has to be true before this app goes to Play, split into what the code
already guarantees and what only a person can do in the Play Console. The
second table is the one that blocks a release.

**The critical path is item 13 in the Play Console list, not the code.** A
personal developer account cannot publish publicly until a closed test has had 12
testers opted in for 14 continuous days and a production application is
approved. That is roughly three weeks of calendar time; the build itself is not
what holds the release.

## In the code

| Check | Where |
| --- | --- |
| Release build is minified, resources shrunk, symbols off | `android/app/build.gradle` |
| A release build is **unsigned** rather than debug-signed when no keystore is present | `build.gradle` refuses the debug fallback |
| The `.aab` is checked against the production certificate before publishing | `tool/verify_release_signature.sh`, run by both release workflows |
| Crashes and non-fatal faults reach Crashlytics, tagged with scene and thread | `lib/core/util/crash.dart` |
| A purchase is only granted if Play's signature over the receipt verifies | `lib/services/play_signature.dart`, golden vectors in `test/play_signature_test.dart` |
| `debuggable=false`, `allowBackup=false`, no cleartext traffic | `AndroidManifest.xml` |
| No raw exceptions, stack traces or script diagnostics on screen | `lib/core/util/report.dart` — the log gets the detail, the player gets a sentence |
| No test-store key or billing-rail overlay in a release build | `game_store.dart` refuses a `test_` key when `kReleaseMode`; the rail line is debug-only |
| Every media file a script names exists on disk | CI job *Validate .ntb scripts* |
| No authoring markup or unexpanded `{tokens}` in dialogue | same job |
| Player replies and filed documents survive save/reload | `test/chat_message_roundtrip_test.dart` |
| The episode plays start to finish and ends | `test/episode_playthrough_test.dart` |
| Store graphics meet Play's exact dimensions and alpha rules | *Store graphics* workflow, `verify_play_assets.py` |
| In-app account deletion exists, and wipes the server before the phone | `lib/services/account_deletion.dart` |

## On a real phone, before upload

`tool/qa_device.sh` prints the full pass (airplane mode, lock screen, calls,
font size, purchases, the ending). It exists because none of the above can be
seen from CI: no emulator, no camera, no hardware video decoder, no lock screen.

## In the Play Console (a person must do these)

1. **Signing key.** Follow [release-signing.md](release-signing.md) once:
   `tool/setup_signing.sh` installs the keystore, prints the secrets, and both
   workflows now refuse to publish anything unsigned or debug-signed. Set
   `NTB_EXPECTED_SHA256` so the check is an exact match, not just "not debug".
2. **Products.** The four one-time products must exist and be *active*:
   `coins_100`, `coins_500`, `coins_1500`, `multimedia_pack`.
3. **The licensing key.** Play Console → **Monetise with Play → Monetisation
   setup → Licensing** → copy the key into the repository variable
   `NTB_PLAY_LICENSING_KEY`. This is what lets the app verify a receipt; without
   it a release build refuses every purchase rather than granting one it cannot
   check. There is no function to deploy and no Firebase plan to upgrade — see
   [payments.md](payments.md).
4. **Firestore rules.** `firebase deploy --only firestore:rules`. These rules
   are deployed to the Firebase project, not packaged in the APK. Account
   deletion removes saves, achievements and messages first, deletes
   `players/{uid}`, then clears `purchases` and `purchaseFailures` in the only
   window the rules allow. Deploy the checked-in rules before releasing.
5. **Billing library deadline.** Play refuses new builds on Billing 7 or lower
   (deadline passed 31 Aug 2026). This build is on Billing 8.0.0. The next
   deadline in that cycle is 31 Aug 2027.
6. **Data safety form.** The app signs in with Google and stores a display name,
   email address, player profile and purchase history in Firestore. Declare:
   * collected — name, email, purchase history, app activity (game progress);
   * purpose — app functionality and account management;
   * encrypted in transit — yes;
   * deletable — **say "yes, in-app"**. The path is the player's own dossier:
     account controls at the foot of the page → *Delete my account* → tick the
     box, type `delete`. It erases `players/{uid}`, all five child collections
     (`saves`, `achievements`, `messages`, `purchases`, and `purchaseFailures`),
     the phone's mirror, and the Google sign-in itself.
7. **Privacy policy URL.** Required, and it must be reachable without signing in.
   It is not in the app; it does not have to be, but the console needs one.
8. **Say it's episodic.** Episode 1 is the whole of what ships, and episode 2 is
   in development - that is the format, not an apology. Use a short description
   that says so plainly ("an episodic thriller; episode 1 out now") so nobody
   downloads it expecting five chapters tonight. Reviewers accept episodic
   releases; what stalls a review is a listing that hides the scope.
9. **Content rating questionnaire.** Horror themes, threat, bloodless violence,
   no sexual content, no gambling. Expect Teen/PEGI 12 — the questionnaire
   decides, not this file.
10. **Target API level.** Play requires a recent `targetSdk`; check
   `android/app/build.gradle` against Play's current floor before uploading.
11. **App access instructions.** The listing must explain how a reviewer gets into
   the app if anything is gated. Nothing here is gated by an invite in-app, but
   the account sign-in should be described.
12. **Screenshots, icon, feature graphic.** `docs/store-graphics/`; upload order is
   `phone-1` first, which is the choice drawer.
13. **"This App Bundle contains native code, and you've not uploaded debug
    symbols"** — expected, not a blocker. `android/app/build.gradle` sets
    `ndk { debugSymbolLevel "none" }` on purpose, and `tool/build_aab.sh`
    tolerates Flutter's known strip-symbols regression
    (flutter/flutter#186810, #187388). The cost is that a crash *inside*
    Flutter's native engine shows unsymbolicated frames in Play Console. Dart
    crashes — which is where game code fails — reach Crashlytics with full
    stack traces and scene tags regardless. See *Debug symbols* in
    [play-console-guide.md](play-console-guide.md#debug-symbols). Do not chase
    this before the closed test.
14. **CLOSED TEST, 12 testers × 14 continuous days — start this first.** The
    account is personal, so production stays closed until this is done and an
    application is approved. It is the longest step by far and every other item
    on this list can run while it counts down: finish app setup, upload the AAB
    to **closed testing**, recruit 12 real testers who actually opt in, wait 14
    days, ship one update mid-test, then **Apply for production** on the
    Dashboard. Recruit more than 12. Details and the timeline:
    [play-console-guide.md](play-console-guide.md#the-12-tester-rule--this-is-the-gate).

## The first week after release

1. **Watch Crashlytics**, not the store. A crash cluster on one device model is
   fixable in a day; the same thing in reviews costs you installs permanently.
   `https://console.firebase.google.com/project/no-tide-back/crashlytics`
2. **Watch Android vitals** in the Play Console once it populates. Play flags a
   release at roughly 1.09% crash rate / 0.47% ANR, and a release that crosses
   both thresholds loses discovery.
3. **Read the first ten reviews for the word "stuck".** In a game that is all
   chat screens, a soft-lock reads as a broken app, and the player will not
   report the scene.
