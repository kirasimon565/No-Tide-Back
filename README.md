# No Tide Back

**Episode 1: The Contract** — a dark maritime psychological thriller told entirely through a
simulated phone. Built with Flutter + Riverpod 3, Firebase (Auth + Firestore) for accounts and
cloud saves, and a custom `.ntb` script engine that drives every message, choice and haptic.
Paid economy is enabled through the existing Google Play Billing flow; premium story content remains purchase-gated.

```
Package / Application ID : com.eyeswatchinggames.no_tide_back
Studio                   : EyesWatching Games
Episode 1 script         : 4 linked parts, 38 scenes, 68 gotos, 700+ messages
Firebase project         : no-tide-back (android/app/google-services.json)
Build verified by CI     : flutter 3.50.x stable · Gradle 9.5.0 · AGP 9.3.1 · JDK 21
```

**CI:** GitHub Actions runs `flutter analyze` and `flutter test` before building Android
artifacts. Check the current branch's Actions for the latest result; this README does not
assert that an unvalidated worktree is green.

---

## 1. Quick start

```bash
flutter pub get
flutter run                             # debug game (Google Play Billing store active, Firebase live)
tool/build.sh debug                     # debug APK, versioned from ./version.yml
tool/build.sh apk                       # release APK (android/key.properties if present)
tool/build.sh aab                       # Play App Bundle
```

### Versions

`version.yml` in the repository root is the **only** place a version number lives. It is
one line:

```yaml
version: 1.0.1
```

Edit that line and build; the number in the UI, in the APK and in CI artifact names all
follow from it:

```bash
tool/build.sh apk
```

`tool/build.sh` reads it and passes it as `--build-name` **and**
`--dart-define=NTB_VERSION=…`, which `AppConfig.version` reads. So the number in the
studio intro and the title screen footer, `versionName` in the APK, and the artifact
name are all the same string; there is no second place to edit and no `v1.0.0` literal
in the Dart source. The Android build number is `NTB_BUILD_NUMBER` when CI sets it,
otherwise derived from the version (`major*10000 + minor*100 + patch`).

## In-app purchases — Google Play Billing

`StoreSkus.paidEconomyEnabled` is `true`. The store uses the direct Google Play
Billing integration for the coin packs and permanent Multimedia Package. Checkout,
restore, local receipt processing, grants, and Play acknowledgement/consumption are
active; product IDs are `coins_100`, `coins_500`, `coins_1500`, and
`multimedia_pack`. Release checkout requires the public Play licensing key and
products configured for the Play-distributed build.

The purchase flow journals a grant locally and reports its Firestore mirror status
separately. The checked-in Spark-plan rules allow an authenticated owner to write
their own `players/{uid}` document, including economy fields; purchase and failure
rows are owner-readable and append-only while the parent exists (create allowed,
update denied, delete only after parent removal). This intentionally trusts the
signed-in client for its Firestore economy mirror. Firestore rules do not verify a
Google Play receipt or prevent a modified client from changing its own balance.
Confirm the deployed rules and tested environment when diagnosing cloud sync;
this is separate from Play checkout and not a reason to make premium content free.
See [payments.md](docs/payments.md) for the current flow and verification boundary.

---

## 2. Assets: where everything lives

Every file referenced by the scripts (`@image`, `@video`, `@audio`, `@sound`, `@music`) is resolved
by `lib/core/constants/asset_catalog.dart` from its bare name, so the `.ntb` scripts stay
untouched.

| Folder | Contents |
| --- | --- |
| `assets/scripts/` | `episode_01_part_1.ntb` … `part_4.ntb` |
| `assets/images/branding/` | `studio_logo.png` (Screen 0), `app_icon.png` (launcher source and Play listing icon) |
| `assets/images/title/` | `bg_title_screen.png` |
| `assets/images/chat/` | `bg_chat_dark.png` |
| `assets/images/hacking/` | `bg_hacking_grid.png` |
| `assets/images/overlays/` | `overlay_red_alert.png`, `overlay_vhs_static.png` |
| `assets/images/characters/` | `avatar_*.png` (8 cast portraits) |
| `assets/images/evidence/` | `img_*.jpg` (in-thread photos + decrypted frame) |
| `assets/images/documents/` | `doc_*.jpg` (contracts, logs, Multimedia Package notes) |
| `assets/video/` | `vid_abigail_corrupted_01.mp4` |
| `assets/audio/bgm/` | `bgm_*.mp3` music beds |
| `assets/audio/sfx/` | chimes, alarms, `hack_success` / `hack_fail` |
| `assets/audio/voice/` | `aud_hallway_scream_01.ogg` |
| `assets/fonts/` | Inter + JetBrains Mono (SIL OFL 1.1, see `OFL.txt`) |

### Changing the Android launcher icon

The installed home-screen icon is loaded from the native Android mipmap resources,
not directly from Flutter's asset bundle. Replace `assets/images/branding/app_icon.png`
with the new square PNG. GitHub Actions runs the generator automatically for APK and
release builds. For a local build, regenerate the launcher resources with:

```bash
dart run flutter_launcher_icons
```

The generator settings live in `pubspec.yaml`; it writes the `ic_launcher` mipmap
resources and adaptive icon using the configured red background (`#A81212`). The
manifest points to `@mipmap/ic_launcher`. Commit locally regenerated
`android/app/src/main/res/mipmap-*` files if you want the checked-in resources to
match the source icon too.

---

## 2b. Design system — "slate terminal"

The UI follows the production language of Dreadmoor (the studio's other
release), not a Material dashboard:

| Token | Value | Used for |
| --- | --- | --- |
| canvas | `#1E252B` slate | every screen background (never pure black) |
| panel | `#2A3239` | cards, rows, plates |
| chrome | `#161C21` | status bar, headers, docks |
| accent | `#00ACC1` cyan | **the only** interactive colour |
| danger | `#B71C1C` crimson | relay lost, redacted, horror beats |
| premium | `#FBC02D` | coins, locked pack |

Rules the code follows:

- **Flat, not floating.** Panels are a fill plus a 0.7px steel border. No drop
  shadows, no elevation, corner radii stay at 0–3px (the old build used 12–18px
  everywhere, which is what made it read as a generic app).
- **Two type voices.** `Michroma` (bundled at `assets/fonts/`) is the console
  voice: labels, headers, buttons, titles, always upper-case and letter-spaced.
  `Inter` is the human voice: chat bodies, prose, form input. No runtime font
  download, so the UI renders on a plane.
- **One accent.** Cyan means "you can touch this". Crimson means danger. Coins
  are the only yellow. Character name tags in group chats carry their own muted
  colour so a 795-message log stays readable.

Shared widgets in `lib/ui/widgets/common_widgets.dart`: `ConsoleHeader`,
`SlatePanel`, `ConsoleButton`, `GhostButton`, `StatusPill`, `RuleLabel`,
`GlassChrome`, `SlateNoise`. `NtbCard` / `NtbTag` / `NtbDivider` are thin
aliases onto these so nothing can drift back to the old look.

---

## 3. Screens

| # | Screen | File |
| --- | --- | --- |
| 0 | Studio boot (pure black, logo fade + hold, tap-to-skip) | `ui/screens/studio_intro_screen.dart` |
| 1 | Splash & Google Sign-In (Firestore sync) | `ui/screens/splash_auth_screen.dart` |
| 2 | Home Hub (episodes, resume, coins, pack) | `ui/screens/home_hub_screen.dart` |
| 3 | Player identity (name + pronouns) | `ui/screens/player_setup_screen.dart` |
| 4 | Simulated phone inbox (9 threads) | `ui/screens/phone_inbox_screen.dart` |
| 5 | Chat room (script playback + choices) | `ui/screens/chat_room_screen.dart` |
| 6 | Terminal — signal tuner & decryption | `ui/screens/terminal_screen.dart` |
| 7 | Evidence vault & case board | `ui/screens/evidence_vault_screen.dart` |
| 8 | Store & Multimedia Package sheet | `ui/widgets/store_modal_sheet.dart` |
| 9 | Episode end stinger → Episode 2 waiting hub | `ui/screens/episode_end_screen.dart`, `ui/screens/episode_waiting_screen.dart` |

---

## 4. Script engine

`lib/engine/ntb_parser.dart`

* Concatenates the four parts into one instruction stream and indexes every `:: scene_label`, so
  `@goto` jumps across part boundaries (`@goto ep1_part3_chaos` from the end of part 2 works).
* Indentation becomes a tree: `@choice` owns its `@reply` / `@choice_locked` / `@choice_if`
  options, and each option owns the nested `@set` / `@goto` body.
* `@comment` lines are stripped, `@metadata` is captured for the hub, and every `@goto` target is
  validated (unresolved targets surface as warnings instead of crashing mid-scene).

`lib/engine/ntb_interpreter.dart`

* Async pull-based state machine. `run()` executes until it needs the player, then returns — which
  makes "resume from checkpoint" a matter of `run(startIndex)`.
* Every directive the scripts use is handled: `@set`, `@if/@elseif/@else/@endif`, `@goto`,
  `@character`, `@online/@offline`, `@environment`, `@ui open`, `@notification`, `@typing`,
  `@delay`, `@message`, `@thought`, `@system_message`, `@image/@video/@audio`,
  `@react_message`, `@choice/@reply/@choice_if/@choice_locked`, `@add_evidence`,
  `@custom action="launch_hacking_tool" | "database_lookup"`, `@wait_input`, `@sound`,
  `@music/@stop_music`, `@vibration`, `@camera effect`, `@network`, `@autosave`,
  `@unlock_achievement`, `@fade_in/@fade_out`, `@show_text`, `@end_scene`.
* `{player_name}`, `{they}`, `{them}`, `{their}`, `{bro_sis}` are interpolated before anything is
  rendered or persisted.
* `@if` chains are resolved by indentation, including compound expressions
  (`sister_suspicious == true && home_safe == false`).

`lib/engine/ntb_expression.dart` is a tiny evaluator for those conditions.

---

## 4b. Screen 9 — the stinger and the waiting hub

`@end_scene` (part 4, line 606) does not drop the player back to a menu. Screen 9 runs the
authored tail of the script and then parks them on a persistent waiting dashboard:

**Stinger** (`ui/widgets/episode_stinger.dart`) — executes the directives in script order:

| Directive | What the screen does |
| --- | --- |
| `@autosave slot="ep1_complete"` | commits the checkpoint, shows the cloud tick in the toast |
| `@unlock_achievement ach_ep1_clear` | achievement banner slides down over the fading scene |
| `@fade_out duration="3"` | 3 s fade to pure `#000000` with drifting ocean mist |
| `@stop_music fade_out="2"` → `@music bgm_to_be_continued.mp3` | crossfade |
| `@fade_in` + `@show_text` × 4 | NO TIDE BACK → EPISODE 2: SIDE EFFECTS → IN DEVELOPMENT → *hang in there until the next episode.* (italic, `#94A3B8`, faint `#22D3EE` glow) |
| `@fade_out duration="2"` | hands off to the waiting hub |

The cards come from the interpreter: `@show_text` is captured as an ordered `ShowTextLine`
list per run, so the stinger replays exactly what the script emitted (with
`defaultStingerCards` as the fallback when arriving from a finished save).

**Waiting hub** (`ui/screens/episode_waiting_screen.dart`):

* Crimson `⚠ SECTOR FOUR RELAY: OFFLINE — AWAITING SIGNAL RESTORATION` pill over a pulsing
  sonar sweep, last known coordinates `50 MILES OFFSHORE`.
* Episode badge: `EPISODE 1 COMPLETED • 100%` next to `EPISODE 2: SIDE EFFECTS — IN DEVELOPMENT`.
* Horizontally swipeable last-known-status cards for every character at `01:03 AM`
  (Suite A-2 signal lost, Jessica severed, Kathy unreachable, Kai standing by, Mom & Chloe
  unaware) — each card opens that thread in **read-only archive mode**.
* While You Wait: Review Chat Logs, Open Evidence Vault (`n/5 COLLECTED`), Replay Episode 1,
  Follow EyesWatching Games (copies the studio link), or open the relay store to manage
  Google Play purchases.

`ChatRoomScreen(readOnly: true)` suppresses the composer, the choice drawer and the puzzle
push, so re-reading history can never advance the script or spend coins.

Home Hub's RESUME RELAY detects a completed save and becomes `WAITING FOR SIGNAL` →
`ENTER WAITING HUB`, so a finished player always lands here until Episode 2 ships.

---

## 5. Unlocks & economy (Google Play Billing)

* `players/{uid}` stores the player's profile, active save and story-owned fields.
* `players/{uid}/saves/{slotId}` holds full snapshots (`save_slot_1..3`, `ep1_complete`).
* `players/{uid}/achievements/{id}` holds achievements.
* The app journals accepted Play purchases locally and attempts a Firestore mirror;
  `PurchaseResult.cloudSynced` distinguishes a confirmed mirror from a local grant.

`StoreSkus.paidEconomyEnabled` is `true`. An unowned account starts with zero
coins and no Multimedia entitlement. Premium dialogue, decryption boosts and
Multimedia archive content are unlocked through the package or coin packs bought
with Google Play Billing. The first two Multimedia findings in each part remain
free samples; the remaining content is inside `@if multimedia_package_owned == true`
with a `@package_notice part="N"` after the sample.

The checked-in Firestore rules let an authenticated owner write their own player
document, including `coins` and `multimediaUnlocked`. Purchase and failure rows may
be created by their owner while the parent player exists, cannot be updated, and
can be deleted only after the parent is gone. This is the current Spark-plan
client-trusted mirror model, not server-side Play verification: Firestore rules do
not validate receipts, and a modified client can still write its own economy state.
Confirm deployed rules against the environment used for real Play tests; cloud
mirror status is distinct from Play purchase/grant/acknowledgement. See
[payments.md](docs/payments.md) for the current behavior and verification limits.

---

## 6. Local mirror

`lib/services/local_store.dart` + `lib/services/isar_service.dart` implement the
ChatThread / ChatMessage / EvidenceItem / GameSaveState collections from the design document as
JSON documents in `shared_preferences`: synchronous reads (no spinner before the first frame) and
per-thread batched writes, which is what keeps a 700-message feed instant.

The storage layer is isolated behind `IsarService`, so swapping in Isar later only means
re-implementing that one class.

---

## 7. Android signing via repository secrets

The keystore is **never** committed. Add these secrets
(Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | store password |
| `ANDROID_KEY_ALIAS` | key alias |
| `ANDROID_KEY_PASSWORD` | key password |

The release workflow decodes the keystore into `android/app/upload-keystore.jks`, writes
`android/key.properties`, builds, uploads the artifacts, and deletes signing material in an
`always()` step. Release jobs refuse to publish unsigned or debug-signed artifacts; see
[release-signing.md](docs/release-signing.md).

For local signed builds, create `android/key.properties` yourself:

```properties
storeFile=upload-keystore.jks
storePassword=…
keyAlias=…
keyPassword=…
```

Both files are git-ignored.

---

## 8. Workflows

| File | Trigger | Output |
| --- | --- | --- |
| `.github/workflows/ci.yml` | push / PR | `flutter analyze`, unit tests, `.ntb` asset + label validation |
| `.github/workflows/build-apk.yml` | push / PR / manual | APK (and optionally AAB), manual inputs for build type + store rail |
| `.github/workflows/release.yml` | tag `v*` | split-ABI + universal APK attached to a GitHub Release |

Manual run (Actions → Build Android APK → Run workflow) lets you pick `apk` / `aab` / `both` and
the store rail (`googleplay` / `amazon` / `samsung`).

---

## 9. Tests

```bash
flutter test          # run the current suite; use CI for the latest result
```

| File | What it covers |
| --- | --- |
| `test/ntb_engine_test.dart` | pronoun interpolation, the expression evaluator, scene indexing, `@choice` nesting, `@if` block skipping, the nine-thread seed |
| `test/episode_playthrough_test.dart` | drives the **real** four-part script from `:: ep1_start` to `END OF EPISODE 1: THE CONTRACT` with a scripted player: verifies all `@goto` targets resolve, no `{token}` leaks into a message, and package-owned plus unowned purchase-gate branches |
| `test/widget_smoke_test.dart` | mounts every screen plus `MessageBubble`, **drives `BEGIN DEVICE` to the phone** (the boot-freeze regression), checks the asset tree, the declared fonts, and the four script files |
| `test/game_store_purchase_flow_test.dart` | verifies Play checkout, verification, grants, cloud-sync reporting, coin consumption, package acknowledgement, and explicit disabled-mode behavior |
| `test/paid_economy_mode_test.dart` | checks that paid economy is enabled and premium actions are not granted to signed-out players without a balance |
| `test/account_deletion_test.dart` | checks UID binding, deletion order, retry behavior and readable failures |
| `firestore-rules-tests/firestore.rules.test.mjs` | runs Firestore emulator checks for owner economy writes, UID isolation, append-only purchase ledgers and deletion order |

The playthrough is the interesting one — CI publishes its summary as a check notice:

```
PLAYTHROUGH messages=795 choices=29 scenes=34 evidence=17 pings=14 sounds=23
            ended=true endTitle=END OF EPISODE 1: THE CONTRACT
```

That run also caught real control-flow issues during development (choice loops that a
"always pick the last option" player never escapes), which is why the scripted player
dismisses the drawer once a scene repeats.

---

## 10. Validation status

Validation results from older CI runs do not cover this worktree. In the current
workspace, Flutter/Dart, Firebase CLI and Java are unavailable, so the changed
Flutter tests/analyzer/build and Firestore emulator rules tests have not run. Do
not treat this README or the existence of earlier build artifacts as a current
release sign-off. Check the branch's CI and run the rules suite before release.
