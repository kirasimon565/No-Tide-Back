# No Tide Back

**Episode 1: The Contract** — a dark maritime psychological thriller told entirely through a
simulated phone. Built with Flutter + Riverpod 3, Firebase (Auth + Firestore) for economy and
cloud saves, and a custom `.ntb` script engine that drives every message, choice and haptic.

```
Package / Application ID : com.eyeswatchinggames.no_tide_back
Studio                   : EyesWatching Games
Episode 1 script         : 4 linked parts, 38 scenes, 68 gotos, 700+ messages
Firebase project         : no-tide-back (android/app/google-services.json)
Build verified by CI     : flutter 3.50.x stable · Gradle 9.5.0 · AGP 9.3.1 · JDK 21
```

**Status:** `flutter analyze` clean, `flutter test` green, and the release APK + AAB build
successfully in GitHub Actions on every push to this branch.

---

## 1. Quick start

```bash
flutter pub get
flutter run                             # debug (billing simulated, Firebase live)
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

The game has exactly three billing rails: **Google Play**, **Amazon Appstore** and
**Samsung Galaxy Store**. All three go through RevenueCat; there is no hosted
checkout, no second payment provider and no server component.

```bash
flutter build apk --release --dart-define=NTB_STORE=googleplay   # default
flutter build apk --release --dart-define=NTB_STORE=amazon       # RevenueCat Amazon key
flutter build apk --release --dart-define=NTB_STORE=samsung      # RevenueCat Galaxy key
```

`NTB_STORE` is only the **fallback** rail. At startup the app asks Android for its install source
(`getInstallSourceInfo`, via the `…/store` channel):

| installer package | rail |
| --- | --- |
| `com.android.vending` | Google Play |
| `com.amazon.venezia` | Amazon Appstore |
| `com.sec.android.app.samsungapps` | Samsung Galaxy Store |

So one APK behaves correctly on all three stores, and a sideload keeps whatever the build was
compiled with. RevenueCat's generic key is used only on a genuine Play install; every other store
uses its own key, which is why an Amazon install is never handed the Play project.

| build | what a BUY does |
| --- | --- |
| any store, key configured | Opens the store's own purchase screen, then writes the grant to Firestore |
| store with no key for this build | Says which store is missing a key — before it takes a tap |
| debug, no key at all | Simulated grant, flagged in the sheet as sandbox |

### RevenueCat: products, not currency

RevenueCat's dashboard offers **in-app currency** alongside products. Do not use it for this
game — it is the wrong feature and its form will not accept the SKUs:

| | in-app currency | what the app needs |
| --- | --- | --- |
| code limit | 10 characters | `coins_100`, `coins_500`, `coins_1500`, `multimedia_pack` |
| what it is | a spendable balance RevenueCat tracks and debits for you | a real store product (`StoreProduct` / one-time `INAPP`) |
| what the SDK calls | currency APIs the app does not call | `Purchases.getProducts` + `purchaseStoreProduct` |

`GameStore._buyWithRevenueCat` looks the SKU up as a product; a currency code is invisible to it,
so it reports `no product`. The coin balance in this game lives in Firestore
(`players/{uid}.coins`), granted by `grantCoins` — never in RevenueCat.


### Products and restore

**Entitlements are optional.** `Attach` is offered next to every product, but this game reads
purchases (`CustomerInfo.allPurchasedProductIdentifiers`), not entitlements, because it sells
fixed packs rather than subscriptions. Leave them unattached, or create one `multimedia` entitlement
and attach only `multimedia_pack` — both work now. Before, restore looked *only* at entitlements, so
a correct catalogue showed "nothing to restore".

Create these as **products** (one-time / non-consumable), with the identifier matching exactly:

| identifier | type | Play Console product id |
| --- | --- | --- |
| `coins_100` | non-consumable | `coins_100` |
| `coins_500` | non-consumable | `coins_500` |
| `coins_1500` | non-consumable | `coins_1500` |
| `multimedia_pack` | non-consumable | `multimedia_pack` |

Coin packs are consumables in spirit, but the grant is idempotent on the order id in Firestore, so
a non-consumable keeps the SKU simple and prevents a re-purchase of the same pack from being
blocked. Grant them once per order and never let the store's own consumption logic decide the
balance.

### Testing payments without a Galaxy or Fire device

The billing rails are constrained by hardware, not by code:

| rail | what you need to run it |
| --- | --- |
| Google Play | any Android phone with a Play account — Google's licence-test track, no real charge |
| Samsung Galaxy Store | a Samsung device (the store ships only there) |
| Amazon Appstore | a Fire tablet / Fire TV — Amazon closed the Appstore for non-Amazon Android on 20 Aug 2025 |

So the everyday phone is a **Play** device, and that is enough to test everything except the two
store-specific clients. There are three levels, cheapest first:

**1. RevenueCat Test Store (no store setup, no charge).** Create a Test Store on the project's
*Apps & providers* tab, copy the `test_…` key, and give it to the app **in a debug build only**:

```bash
flutter run --dart-define=REVENUECAT_TEST_KEY=test_xxxxxxxx
# or: Actions → Build Android APK → build_type=debug + test_store_key
```

**A `test_` key in a release build is fatal, by RevenueCat's design**: the SDK shows *Wrong API Key*
and terminates the app on the first purchase. So release builds never receive one — the workflow
refuses to bake a test key into an APK/AAB, and `GameStore` treats a test key as absent in release
mode (anything else would kill the app on a BUY). Use `build_type=debug`, which produces
`no-tide-back-test-apk-<version>-<run>`.

The debug build deliberately keeps the **same application id** as the release build: `google-services.json`
declares one client (`com.eyeswatchinggames.no_tide_back`), and an `applicationIdSuffix ".debug"` would
both break the google-services task and sign in to nothing — a test purchase would have no
`players/{uid}` to credit. Debug builds are also signed with the **release keystore** when CI has it:
a CI-generated debug key changes every run, so its SHA-1 is not registered in Firebase and Google
Sign-In (required before any purchase) would fail with `sign_in_failed`. Same id + same signature
also means the test APK installs over your release build instead of conflicting with it.

A BUY now opens RevenueCat's own sheet with *successful / failed / cancelled* instead of a store
sheet, and the result still travels the real path: `purchaseStoreProduct` → `applyPurchase` →
Firestore `players/{uid}` + `purchases/{orderId}`. This is what verifies the part that broke before
(the grant landing in the document) without money or a store account.

Debug builds can also paste the key in-app: store sheet → **SAVE TEST KEY**, then restart — the SDK
reads its key once per launch. The sheet shows `RAIL: … · KEY: TEST STORE` while it is active, so a
test build can never be mistaken for a live one. `CLEAR TEST KEY` reverts to the store keys.

**2. Google Play licence testing (the real Play client).** Add the phone's account under Play Console
→ *Setup → Licence testing*, upload the AAB to an internal-testing track, install from that opt-in
link, and buy. The purchase uses the genuine Play sheet, is free, and can be refunded/cancelled from
the console. Products must be **active** and the app's build must carry a version code Play has seen.

**3. Galaxy / Fire.** Only needed to prove those two store clients — and both can be validated
without owning the device by installing the released APK on a Fire tablet emulator (Amazon) or a
Galaxy device in a cloud device farm. The app's own logic does not depend on them any more: the rail
is chosen from the installer package, and a missing key is reported as `KEY: NO KEY` in the sheet
rather than as a failed payment.

`NTB_ALLOW_SIMULATED_PURCHASES=true` still exists for widget tests and CI, but it is a debug-only
shortcut that never touches RevenueCat — it proves the Firestore write, not the store integration.
A **configured** rail never falls back to it: if a key is present and the purchase fails, the sheet
reports RevenueCat's own reason (`no product "coins_100"`, `…`, a cancelled sheet) instead of faking
a grant.

### Where a purchase is stored

One document is the source of truth, whichever store took the money: `players/{uid}`.

```
players/{uid}
  coins: 1500                     # incremented transactionally
  multimediaUnlocked: true        # the permanent package
  unlockedEntitlements: [sku,…]   # appended on every payment
  updatedAt: <serverTimestamp>
  purchases/{orderId}             # ledger row: sku, store, createdAt
```

`applyPurchase` returns the post-write document and raises
`PurchasePersistenceException` if the cloud write fails, so the store sheet can distinguish
"paid and saved" from "paid but not saved" — it never claims the cloud copy exists when it does
not. `RESTORE` reads that document first (that is what recovers a purchase after a reinstall)
and only falls back to RevenueCat.

**Things only the project owner can do**, and the app cannot charge without them:

1. Create the four products in **each** store console you intend to ship on — Play Console, Amazon
   Developer (Fire devices), Galaxy Store Seller Portal — with identifiers matching exactly:
   `coins_100`, `coins_500`, `coins_1500`, `multimedia_pack`. Then import them into that store's
   RevenueCat project. For a Test Store, the same identifiers are created in the dashboard instead.
2. Set the Play key as the `REVENUECAT_ANDROID_KEY` build define, and keep the Amazon / Galaxy
   keys in `StoreSkus.installerKeys`. A store without a key is named in the sheet instead of
   failing silently.
3. Deploy the Firestore rules (`firebase deploy --only firestore:rules`) so
   `players/{uid}` is writable by its owner; otherwise the payment succeeds and the sheet says
   `NOT SAVED TO THE CLOUD` instead.

---

## 2. Assets: where everything lives

Every file referenced by the scripts (`@image`, `@video`, `@audio`, `@sound`, `@music`) is resolved
by `lib/core/constants/asset_catalog.dart` from its bare name, so the `.ntb` scripts stay
untouched.

| Folder | Contents |
| --- | --- |
| `assets/scripts/` | `episode_01_part_1.ntb` … `part_4.ntb` |
| `assets/images/branding/` | `studio_logo.png` (Screen 0), `app_icon.png` (launcher, from `ico.png`) |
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

Launcher icons in `android/app/src/main/res/mipmap-*` were generated from `ico.png`
(legacy + adaptive + monochrome). `android/app/src/main/res/values/colors.xml` holds the
red adaptive-icon background.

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
| 6 | Hacking & decryption tool | `ui/screens/hacking_tool_screen.dart` |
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
* While You Wait: Review Chat Logs, Open Evidence Vault (`n/5 COLLECTED`), Replay Episode 1
  (re-asserts the Firestore economy first, so coins and the Multimedia Package survive),
  Follow EyesWatching Games (copies the studio link), plus the Multimedia Package upsell when
  it is not owned.

`ChatRoomScreen(readOnly: true)` suppresses the composer, the choice drawer and the puzzle
push, so re-reading history can never advance the script or spend coins.

Home Hub's RESUME RELAY detects a completed save and becomes `WAITING FOR SIGNAL` →
`ENTER WAITING HUB`, so a finished player always lands here until Episode 2 ships.

---

## 5. Two-way unlock & economy

* `players/{uid}` holds `coins`, `multimediaUnlocked`, `profile`, `activeSave`.
* `players/{uid}/saves/{slotId}` holds full snapshots (`save_slot_1..3`, `ep1_complete`).
* `players/{uid}/achievements/{id}` holds `ach_ep1_clear` etc.
* `players/{uid}/purchases/{orderId}` is the idempotent purchase ledger.

The rule is implemented once, in `EconomyNotifier` + `GameStateNotifier.requestPremiumUnlock`:

```
if multimediaUnlocked == true            → unlock for free (0 coins)
else if coins >= cost                    → Firestore transaction deducts coins
else                                     → open StoreModalSheet over the chat, keep script position
```

The same check powers the Hacking Tool auto-bypass ("FREE WITH MULTIMEDIA PACK" vs "🪙 10 COINS").

Each part's Multimedia Package block is split in two: the first two finds are **free for
everyone**, and the rest sits inside `@if multimedia_package_owned == true` with a
`@package_notice part="N"` right after the sample. The interpreter seeds that flag from
`EconomyNotifier` on launch and re-seeds it live if the pack is bought mid-episode — without
that, the flag stayed false for buyers too and the pack was invisible to every account.

`firestore.rules` (repo root) contains the security rules — deploy with
`firebase deploy --only firestore:rules`.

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
| `REVENUECAT_ANDROID_KEY` | optional, RevenueCat public SDK key |

The workflow decodes the keystore into `android/app/upload-keystore.jks`, writes
`android/key.properties`, builds, uploads the artifacts, and deletes the signing material in an
`always()` step. If the secrets are absent the build still succeeds with the debug signature and
the run summary says so.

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
flutter test          # 25 tests, ~7 s
```

| File | What it covers |
| --- | --- |
| `test/ntb_engine_test.dart` | pronoun interpolation, the expression evaluator, scene indexing, `@choice` nesting, `@if` block skipping, the nine-thread seed |
| `test/episode_playthrough_test.dart` | drives the **real** four-part script from `:: ep1_start` to `END OF EPISODE 1: THE CONTRACT` with a scripted player: verifies all 68 `@goto` targets resolve, every scene is reachable, no `{token}` leaks into a message, and that the Multimedia-Package path takes the premium branches |
| `test/widget_smoke_test.dart` | mounts every screen plus `MessageBubble`, **drives `BEGIN DEVICE` to the phone** (the boot-freeze regression), checks the asset tree, the declared fonts, and the four script files |

The playthrough is the interesting one — CI publishes its summary as a check notice:

```
PLAYTHROUGH messages=795 choices=29 scenes=34 evidence=17 pings=14 sounds=23
            ended=true endTitle=END OF EPISODE 1: THE CONTRACT
```

That run also caught real control-flow issues during development (choice loops that a
"always pick the last option" player never escapes), which is why the scripted player
dismisses the drawer once a scene repeats.

---

## 10. Verified build status

| Check | Result |
| --- | --- |
| `flutter analyze` | clean (no errors or warnings in `lib/` or `test/`) |
| `flutter test` | 25 passed |
| `.ntb` validation | 47 media references resolve, all `@goto` labels exist |
| Release APK (universal) | built, ~62 MB |
| Release APK (arm64-v8a) | built, ~56 MB |
| Release AAB (Play) | built, ~65 MB |
| Keystore signing | verified with a throwaway keystore (`apksigner verify` passes) |

Bundle size is dominated by art, music and the one MP4 — that is expected for a
fully-offline narrative game. The AAB is what Play ingests; Play then ships per-ABI
splits, so installs are much smaller.
