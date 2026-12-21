# Release checklist

What has to be true before this app goes to Play, split into code checks,
project-owner configuration, and manual Play Console steps. This build has no
trusted purchase-grant or coin-spending backend, so paid products are disabled
in code and premium story content is included free. See
[payments.md](payments.md) before re-enabling sales.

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
| Paid checkout, restore, client grants, and coin spending are fail-closed by default | `StoreSkus.paidEconomyEnabled` and `GameStore` |
| The Play verifier is only client-side validation, not trusted server verification | `lib/services/play_verifier.dart`; do not enable paid products on this basis |
| `debuggable=false`, `allowBackup=false`, no cleartext traffic | `AndroidManifest.xml` |
| No raw exceptions, stack traces or script diagnostics on screen | `lib/core/util/report.dart` — the log gets the detail, the player gets a sentence |
| Every media file a script names exists on disk | CI job *Validate .ntb scripts* |
| No authoring markup or unexpanded `{tokens}` in dialogue | same job |
| Player replies and filed documents survive save/reload | `test/chat_message_roundtrip_test.dart` |
| The episode plays start to finish and ends | `test/episode_playthrough_test.dart` |
| Store graphics meet Play's exact dimensions and alpha rules | *Store graphics* workflow, `verify_play_assets.py` |
| In-app account deletion exists, and wipes the server before the phone | `lib/services/account_deletion.dart` |
| Firestore owner-scope, economy-denial, ledger, and delete-order rules pass the emulator suite | `firestore-rules-tests/firestore.rules.test.mjs` in CI |

## On a real phone, before upload

`tool/qa_device.sh` prints the full pass. Run the normal launch, account,
Airplane Mode, lock-screen, call interruption, font-size, and episode-ending
checks. No checked-in IAP call path is currently enabled; do not make a real
charge during this release unless the trusted backend gate below has been met.

## In the Play Console (a person must do these)

1. **Signing key.** Follow [release-signing.md](release-signing.md) once:
   `tool/setup_signing.sh <keystore>` installs the keystore and prints the
   secrets. Both workflows refuse to publish anything unsigned or debug-signed.
   Set `NTB_EXPECTED_SHA256` so the check is an exact match.
2. **Products.** The IDs `coins_100`, `coins_500`, `coins_1500`, and
   `multimedia_pack` are reserved for a future backend-backed implementation.
   Keep production sales inactive. Before installing restrictive rules, also
   check whether an older live app can still charge against active products;
   disable them first if it can.
3. **Licensing key.** `NTB_PLAY_LICENSING_KEY` is public client-side
   verification material. It is not needed to open checkout in this disabled
   build, is not a server credential, and does not make a paid grant secure.
4. **Firestore rules.** `firestore.rules` now prevents client economy writes,
   client purchase-ledger creation, and writes to deleted account children.
   Confirm these rules are tested and deployed to the intended Firebase project.
   Do not enable paid IAP until a trusted grant/spend backend, backend-only
   economy writes, emulator rule tests, and end-to-end billing tests exist; see
   [payments.md](payments.md).
5. **Billing library.** Play Billing is 8.0.0. Check the current Play Console
   requirement before uploading.
6. **Data safety form.** The app signs in with Google and stores a display name,
   email address and player story/profile data in Firestore. Declare the
   collected data and purpose accurately for the build being released. If
   purchase history is retained from an earlier version, include it as
   applicable. Confirm encryption and deletion answers against the live setup.
   In-app account deletion is under account controls and erases the player's
   Firestore data, device mirror and Google sign-in.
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
