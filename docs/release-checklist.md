# Release checklist

What has to be true before this app goes to Play, split into code checks,
project-owner configuration, and manual Play Console steps. Google Play Billing
is active in this branch (`StoreSkus.paidEconomyEnabled == true`). The project
owner has confirmed the purchase, verification, grant, and finish flow was tested
end-to-end by a real tester. This checklist does not replace testing the exact
release build and Play Console configuration.

A personal developer account may also have a closed-test requirement. Confirm
its current status in Play Console; do not assume that the testing period is the
only release blocker.

## In the code

| Check | Where |
| --- | --- |
| Release build is minified, resources shrunk, symbols off | `android/app/build.gradle` |
| A release build is **unsigned** rather than debug-signed when no keystore is present | `build.gradle` refuses the debug fallback |
| The `.aab` is checked against the production certificate before publishing | `tool/verify_release_signature.sh`, run by both release workflows |
| Crashes and non-fatal faults reach Crashlytics, tagged with scene and thread | `lib/core/util/crash.dart` |
| Paid checkout and purchase recovery use direct Google Play Billing | `StoreSkus`, `GameStore`, `PlayBilling.kt` |
| Client checks validate purchase state/package/product; the signature check is diagnostic, not server-authoritative | `lib/services/play_verifier.dart` |
| Purchase grants are journaled locally and the Firestore mirror status is reported separately | `lib/services/game_store.dart`, `PurchaseResult.cloudSynced` |
| `debuggable=false`, `allowBackup=false`, no cleartext traffic | `AndroidManifest.xml` |
| No raw exceptions, stack traces or script diagnostics on screen | `lib/core/util/report.dart` — the log gets the detail, the player gets a sentence |
| Every media file a script names exists on disk | CI job *Validate .ntb scripts* |
| No authoring markup or unexpanded `{tokens}` in dialogue | same job |
| Player replies and filed documents survive save/reload | `test/chat_message_roundtrip_test.dart` |
| The episode plays start to finish and purchase-gated branches are tested | `test/episode_playthrough_test.dart` |
| Store graphics meet Play's exact dimensions and alpha rules | *Store graphics* workflow, `verify_play_assets.py` |
| In-app account deletion exists, and wipes the server before the phone | `lib/services/account_deletion.dart` |
| Firestore owner-scoped economy writes, append-only ledgers, and delete-order rules pass the emulator suite | `firestore-rules-tests/firestore.rules.test.mjs` in CI |

## On a real phone, before upload

`tool/qa_device.sh` prints the full pass. Run the normal launch, account,
Airplane Mode, lock-screen, call interruption, font-size, and episode-ending
checks. Also install from the intended Play test track and verify product lookup,
checkout, purchase-state validation, grant, coin consumption/package
acknowledgement, restore, cancellation, and pending orders. Record whether each
grant reports `cloudSynced`; the Firestore mirror is separate from the Play
transaction finishing successfully.

## In the Play Console (a person must do these)

1. **Signing key.** Follow [release-signing.md](release-signing.md) once:
   `tool/setup_signing.sh <keystore>` installs the keystore and prints the
   secrets. Both workflows refuse to publish anything unsigned or debug-signed.
   Set `NTB_EXPECTED_SHA256` so the check is an exact match.
2. **Products.** Configure `coins_100`, `coins_500`, `coins_1500`, and
   `multimedia_pack` with the intended type and price. Confirm active status,
   regional availability, test-track eligibility and license-tester setup.
3. **Licensing key.** `NTB_PLAY_LICENSING_KEY` is public client-side material
   used by the current release checkout check. Supply it to the build. It is not
   a server credential and does not by itself verify current purchase status.
4. **Firestore rules.** The checked-in Spark-plan rules allow each authenticated
   owner to write their own player document, including economy fields. Purchase
   and failure rows are owner-readable and append-only while the parent exists;
   updates are denied and deletion is allowed after parent removal. Confirm these
   rules are deployed to the live/test project used for the end-to-end purchase
   test. This is a client-trusted mirror, not server-side Play receipt validation;
   keep the deployed project and checked-in rules aligned.
5. **Billing library.** Play Billing is 8.0.0. Check the current Play Console
   requirement before uploading.
6. **Data safety form.** The app signs in with Google and stores a display name,
   email address and player story/profile data in Firestore. Declare the
   collected data and purpose accurately for the build being released. Confirm
   encryption and deletion answers against the live setup.
7. **Privacy policy URL.** Required, and it must be reachable without signing in.
   It is not in the app; the Play Console needs a URL.
8. **Say it's episodic.** Episode 1 is the whole of what ships, and episode 2 is
   in development — that is the format, not an apology. Use a short description
   that says so plainly ("an episodic thriller; episode 1 out now").
9. **Content rating questionnaire.** Answer accurately for the shipped build;
   the questionnaire, not this file, determines the rating.
10. **Target API level.** Check `android/app/build.gradle` against Play's current
    target SDK floor before uploading.
11. **App access instructions.** Explain how a reviewer signs in and reaches the
    content.
12. **Screenshots, icon, feature graphic.** See `docs/store-graphics/`; upload
    `phone-1` first, which is the choice drawer.
13. **Native debug symbols.** The AAB intentionally omits native symbols;
    Dart crashes still reach Crashlytics with stack traces. Revisit if Android
    Vitals shows native crashes the team cannot diagnose. See
    [play-console-guide.md](play-console-guide.md#debug-symbols).
14. **Production access / testing requirements.** Check the current Play Console
    for account-specific closed-testing and production-access requirements.
