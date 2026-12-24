# Phone OS — Episode 2 design notes

The decisions behind the Episode 2 overhaul, including everything the master
spec left undesigned. The spec sections are cited as §1–§10. Where this file
and the spec disagree, the spec wins and this file is wrong.

## Navigation: one stack, Home underneath everything

`splash (root) → PhoneHomeScreen → app screens`. Every OS entry point —
title Continue/Start, registration, episode end, the waiting hub — lands on
Home; the old `pushAndRemoveUntil(isFirst)` calls now target Home instead of
the inbox, so the title screen stays on the stack as Home's back.

Back rules, per screen:

- **Home:** status-bar back, dock Back, or swipe-right-from-left-edge
  (>90px starting within 28px of the edge) → pop to the title screen.
- **Messages / Notes / Blue / Evidence / Tuner manual:** one pop, to Home.
- **Chat rooms, dossiers, profile:** one pop, to whatever opened them.
- **Story-launched puzzles** never use these rules: the overlay host owns
  them, back = abandon, exactly as Episode 1.

First launch after registration: Home forwards its `firstLaunch` flag into
the Messages app, preserving the inbox's long-standing first-frame rule
(close the thread registration opened) without special-casing Home.

State that must survive navigation is not in widgets: accent, wallpaper,
notes, Blue mix, battery and presence all live in providers
(`phone_os_provider`, `game_state_provider`), so killing the app mid-screen
resumes on the same screen with the same values (§10.3).

## The status bar is now hardware (§1)

The old bar hid battery/signal on purpose — right for a floating phone,
wrong for a full-screen OS. Now: back arrow, the *story* clock from
`@environment` (never the device clock), painted signal bars, battery
(starts 100, −1% per whole 4 real minutes, resumed from a stamped anchor
after a kill), coin pill.

`signalLost` = a hallucination is active, **or** `signalStrength ≤ 1`, **or**
the network readout is LOCKDOWN/JAM/TIMEOUT/NO SERVICE/OFFLINE. Then: one
bar, "NO SERVICE" in muted red. Recovery is explicit — `@environment`
ONLINE/RESTORED/CLEAR or any `@network` response restores 4 bars. (Episode 1
left the bar dead forever after a TIMEOUT; that bug is fixed by the restore
rule, and script writers own the lift — see `docs/script-reference.md`.)

## Apps and their rest screens

- **Messages (§2):** the secure-phone inbox, rebuilt 2026-12-23. Solid
  `#0F0F0F` charcoal, no wallpaper/glass/radio chrome. One clean
  "Messenger" title centred in a `#1C1C1E` inverted-trapezoid header
  (full-width top, 50% bottom tail, 1px `#333333` diagonal edges) over
  an 8px charcoal bar, title in `#0A84FF` 24px; below it the list is a
  floating panel (round 10): `#1A1A1A`, 16px side gutters, 24px rounded
  corners, and a plain 1px `#333333` border on all sides — nothing
  else: no red, no glow, no shadow; the margin and the border alone
  define the panel (round 12, superseding round 11's red glow); no tabs — DMs and the group live in one list sorted
  by recency (story-clock). Rows (76px): 3px trust rule on the panel's
  inner left edge
  (green `#34C759` >= 7, yellow `#FFCC00` 4-6, red `#FF3B30` <= 3, from
  `trust_<character>`; the group averages the island cast), 50px circular
  avatar (30% black overlay when offline), Inter 17 bold white name, with a
  1px `#2C2C2E` separator inset 76px from the left
  (group = "Island Group"), 14px grey one-line preview from the last
  message, 12px stamp (`now`/`2m`/`1h`/`Yesterday`) + 10px lock
  (`#8E8E93`; green `#34C759` with a 2s opacity pulse when
  `secret_team_unlocked`). Unread: `#1C1C1E` fill + 6px `#0A84FF` dot
  right of the avatar. No thumbnails, badges or exclamation marks.
- **Signal Tuner (§5):** inside the unchanged `HackingToolScreen` contract
  (`HackingRequest`, manual mode, abandon = back, 10-coin bypass,
  `resolvePuzzle`). `difficulty="easy"` keeps the Episode 1 carrier grid
  byte-for-byte — shipped saves interpret its success/fail branches.
  Medium/hard and any `ep2_*` puzzle route to the tuner. Maths lives in
  `signal_tuner_math.dart` (pure, tested): phase advances at the player's
  own frequency, so frequency nudges walk the phase — timing is steerable
  with the two sticks you have. Feedback: static loop down, generated
  880Hz tone up, wave jagged→smooth, red→yellow→green. The spec's "faint
  voice" has no voice asset in the Ep2 bundle; the tone carries that role.
  Win: error ≤ tolerance held 3 continuous seconds. Fail: 3 bad TRANSMITs
  → harsh buzz + 10s lock. Run clock 75s hard / 90s otherwise.
- **Notes (§6):** two-column grid, `#2C2C2E` cards, left tag Grey/Red Urgent/
  Blue Science/Yellow Caution, long-press sheet (Pin / Change Color /
  Delete). Editor stores plain text with `**bold**`, `*italic*`,
  `~~strike~~`, `- [ ]` checklist lines — therefore `.txt` export is
  byte-for-byte and old notes survive any future editor. Key clicks are
  throttled to ~14/s so fast typing does not drain the SFX pool. Auto-save
  on every keystroke (serialised writes in the provider). Export: native
  share sheet via the `…/share` MethodChannel (`MainActivity` +
  `FileProvider`, files under app-documents `exports/`); `.png` is a
  rendered card (`DeviceShare.captureBoundary`). Exports accumulate in
  `exports/` deliberately — that is what Saved to Device (§4) thumbnails.
- **Evidence:** unchanged vault, restyled entry only (Home badge = count).
  Its Episode 1 composition (`RELAY`-free case board) is untouched.
- **Blue (§8):** Maya's private screen — no instructions, no labels beyond
  bottle glyphs and the mono state word, no score. Bottles: Azure (thin),
  Amber (mid), Verdant (gel), Crimson (thick). Drag or tap to pour;
  durations 0.7s→2.2s by viscosity; gel stretches (ease-out volume, neck
  stream widens mid-pour). Colour is a volume-weighted blend — no formula
  table. Judging: Crimson+Azure or Amber+Crimson dominance = UNSTABLE
  (buzz + error haptic); Verdant+Amber without instability = harmonious
  (soft chime + heavy settle thud). Hidden (§8's "subtly wrong"): Crimson≥25%
  with Verdant≥25% flickers the beaker outline red, scrambles the state
  word's vowels to digits and plays a half-second of static — never named,
  never buzzed. After 10 pours, one silent `Reaction Complete.` plate for
  4 seconds, once per device, ever. Ambient bed is a generated 55Hz hum
  loop on the shared loop player. Beaker mix, pour count and the plate flag
  persist locally only. The one visible control is a mono `rinse` word
  under the status bar.

## Appearance (§1/§4)

- **Wallpaper:** long-press Home. Free stills are bundled photographs
  (cliff/boat/window). Paid defaults are *painted* (moving fog, breathing
  neon sign on canvas, 24s loop) — no video asset, no decoder battery cost —
  25 coins via the existing `unlockPremiumAction` (multimedia pack owners
  get them free, consistent with every other premium action). Custom
  gallery photos sit under a mandatory 40%-black overlay. Selecting a
  catalogue wallpaper clears the custom one.
- **Accent:** full HSV on the player profile — wheel (hue around,
  saturation out), brightness rule. One value (`HsvAccent`) drives player
  bubbles, the dock Home button, FABs and active states. Device-local
  only, never synced: a colour is this phone's, like the portrait photo.
- **Portrait framing:** inner ring colour / outer glow colour / corner
  radius on the profile, persisted in the local-only profile JSON (the
  cloud shape deliberately excludes photo and framing). The same framing
  renders on the Home profile disc.
- **Player profile:** the Notes section is deleted (§4) — legacy `notes`
  field is cleared on next save so it stops syncing. Saved to Device shows
  thumbnails of every image under `exports/`, newest first.
- **Dossier (§4):** trust is a red→yellow→green gradient bar (the word
  stays; the number never shows). LAST SEEN prefers live presence
  (`@location`, or the offline-under-`@environment` stamp) over the static
  cast file. While that character is hallucinating: name RGB-splits,
  portrait shakes, red vignette closes in.

## Hallucination & floating thoughts (§7/§9) — script surface

`@hallucination character="…" duration="5"` (default 5, fire-and-forget),
`@location character=… location=|place=… time=…`,
`@thought floating="true"` (overlay envelope 1.5s in / 3s hold / 1.5s out;
the interpreter waits 2s so the next beat does not instantly overwrite).
Audio: generated 14kHz loop at low volume; notification chimes duck to 0.3
— `audioplayers` has no low-pass filter, so ducking is the honest
substitute, documented where it happens. Group→DM crossings mid-effect
fire the 0.3s tear. All Episode 1 commands are untouched; the new runtime
methods are concrete no-ops so existing test fakes keep compiling.

## Waiting (§9)

Home arms a 10s idle timer when no thread is open. On expiry: 10% dim +
heartbeat every 2s. Any touch wakes (and re-arms). A floating thought
during waiting renders over the dimmed Home through the same overlay host —
no special case.

## Performance (§10.2)

No shaders, no packages for core apps: CanvasPainter work (waves, beaker,
wallpapers, noise) and opacity/transform animations only. The tuner's
60fps rebuild is one screen; the noise painter is static per seed (it does
not repaint speckles every frame — alpha 0.15 static is the spec's own
words). If a device drops under ~55fps, the first things to shed are the
tuner wave rebuild rate and the animated wallpaper ticker, in that order.

## Spec audit (master prompt re-check)

The implementation was re-audited line-by-line against the master spec.
Verified as specified, among others: status-bar battery/signal rules and
the muted-red drop (§1); 40% black over custom wallpapers, exact
(`0x66000000`) (§1); dock blur σ20 (§1); 48px rows, 2px trust rule,
`#2C2C2E` unread + pulsing blue dot (§2); bubble fills `#1E1E1E`/`#E5E5E5`
and accent player bubbles (§3); ±3px chromatic split, 2px shake, 0.15
static, 0.3s tear (§7); trust gradient bar with no numbers (§4); tuner
3s hold / 3-strike 10s lock (§5); Blue `#1A1A1A`, volume blending, hidden
anomaly, one silent `Reaction Complete.` (§8); floating-thought envelope
1.5s/3s/1.5s and the 10s waiting dim + 2s heartbeat (§9).

Designed and built where the spec was missing in the code:

- **Leave-and-resume (§10.3).** A `NavigatorObserver` (`phone_navigator.dart`)
  mirrors the tracked OS stack as descriptors (`home|inbox|chat:dm_kai|…`)
  into `PhoneOsState.navStack`; Home replays it on entry. Sheets/modals and
  the story puzzle overlay are untracked by name. The observer stays silent
  on its first push of a process so the relaunch Home cannot overwrite the
  persisted stack before reading it, and Home only restores while it is
  still the current route.
- **Edge-swipe back (§1)** is now a shared `EdgeSwipeBack` listener (28px
  edge, 90px travel, close thud) on Home, Messages, Notes and Evidence.
  Blue and the Tuner are deliberately excluded: bottle drags and the left
  stick both live at the left edge, and those screens keep their
  status-bar/dock backs.
- **Close thuds (§1)** added to every bare status-bar pop (inbox, notes,
  vault, blue, chat, dossiers, profile).
- **Notes masonry (§6A).** The uniform grid became a true two-column
  masonry (alternating deal, intrinsic card heights) and previews clipped
  to the specified 2 lines.
- **Relative row stamps (§2, revised).** The inbox formats its own
  `now`/`2m`/`1h`/`Yesterday` stamps from story-clock deltas
  (midnight-wrapping, raw stamp as fallback); `StoryClock.relativeAgo`
  itself is unchanged.
- **Pulsing lock (§2, revised).** The unlocked row mark is a 10px green
  (`#34C759`) lock pulsing opacity 0.5 -> 1.0 over 2s; locked rows keep
  the plain `#8E8E93` outline lock.
- **Blue pour sound (§8).** A generated loopable liquid-noise bed
  (`pour.wav`) plays under pours on the second loop player.
- **Decrypt pixelation (§3).** `DecryptingImage` now resolves by shrinking
  nearest-neighbour cells (20px → 1px over 0.5s) instead of blur.

Still substituted, unchanged from the first pass: the tuner's "faint
voice" is the generated tone (no voice asset exists in the bundle), and
hallucination muffling is chime ducking to 0.3 because `audioplayers`
has no low-pass filter.

- **Notification banner tap + Ep2 glass.** The banner's tap awaited
  `openThread` before pushing the chat; `openThread`'s tail persists every
  thread/message/evidence through a mirror whose getter *throws* before the
  mirror opens (early-session pings), so the tap dismissed the card and
  opened nothing. Navigation is now fire-and-forget on the synchronous
  state change — same fix in the inbox row and choice-follow paths — and
  the card wears the Ep2 glass family: σ20 frost over `#0B1116`, divider
  hairline, 20px corners, section-title sender name, pulsing unread dot.


## §1 as built (master-prompt pass)

- Status bar (`ntb_status_bar.dart`) is pure OS chrome per §1: fixed 44px
  incl. safe-area inset, transparent, 12px mono story clock from
  `@environment`, four signal bars (4/6/8/10; top two `#4A4A4A` when
  `signalLost`), hollow 16x8 battery (1px stroke + nub, fill drains
  1%/4min, red `#FF3B30` below 20%). No coins, no back, no episode text —
  the Ep2 HUD bar is gone from all 12 screens; exits moved in-screen
  (masthead × on dossiers/profile via `trailing`, chat chevron, hacking ×
  beside the countdown, tuner ABANDON, episode-end RETURN, waiting HUB
  chip, dock Back, edge-swipe).
- Dock (`phone_dock.dart`) is the spec's floating frosted bar: 70px tall,
  90% wide, r24, blur 20 over `Color(0x33FFFFFF)`, two 1px-stroke glyphs
  (house outline / left chevron), medium impact on tap. `FrostedBar`
  deleted — the dock was its only user.
- Dock self-watches `accentColor` (`select`), so Profile colour picks
  repaint every dock next frame; current place reads full accent, the
  other glyph 45%. `frameColor` of the spec = `frameInnerColor` on the
  player profile (already persisted + reactive through `DossierHeader`).
- Home: episode/location readout removed (profile disc stays top-right);
  icons 64px (56 compact for Blue, which still sits apart per §8), r16,
  no shadow, press scales to 0.95 easeOut. Wallpaper defaults unchanged:
  `cliff` still (the foggy island) free, `fog`/`neon` painted animations
  25 coins — the spec's still + two animated, no GIF assets needed.
  Custom uploads keep the mandatory `0x66000000` overlay.

### §1 revision (home-screen foundation pass)

At the player's direction after seeing the first build: the dock is now
80px, r30, floating with 20px side/bottom margins over a
`BackdropFilter` (sigma 20) + ~10%-white gradient container (hairline
border + soft float shadow so it reads as glass over dark wallpapers),
solid-white 1px glyphs centered (the accent tint is gone from the dock); the status clock is Inter
bold 14 (bundled native sans, not mono — Roboto was tried first
but isn't bundled, so renders drew placeholder boxes) with a solid-white battery fill; the
home grid is a uniform 2x3 — Blue folded in, Settings gear added — and
press-shrink is 0.90. The wallpaper picker is a full-screen `#121212`
page (`wallpaper_picker_screen.dart`): My Photos (gallery via
`ImagePicker`, copied into app storage) + a horizontal Default
Wallpapers strip (Fog/Cliff/Ocean stills; Moving fog + Tide neon
animated with the 25 Coins tag). Selections persist via
`phoneOsProvider` and repaint Home instantly. Custom photos now sit
under `Color(0x40000000)` (25% black), replacing the earlier 40%.
Review captures: `docs/store-graphics/review-home.png` and
`review-picker.png` (picker open), rendered by the store-graphics test
with the `review-` prefix so they bypass Play's 8-screenshot cap.

### §1 revision 2 (gesture bar, app dock, drawer)

Player correction after the foundation pass: the floating Home/Back
frosted bar is deleted — a phone has no such buttons. Navigation is
the native gesture bar (`gesture_bar.dart`): a 134x5 accent pill
centred 8px from the bottom edge (tap = Home) and an invisible 20px
full-height strip on the far-left edge (tap, or swipe right, = back);
no text or icons. The pill and the dock tint both read
`phoneOsProvider.accentColor` via `select`. Blue takes the strip
itself (tap + drag — the bench owns its left edge); Home answers taps
only because `EdgeSwipeBack` owns the swipe there; Notes and Messages
keep `EdgeSwipeBack` and take the pill only (`edgeBack: false`).

- The dock (`phone_dock.dart`) is now an *app* dock: floating frosted
  glass (20px side/bottom margins, r28, real `BackdropFilter` blur 20)
  holding the four working apps — Messages, Notes, Files, Terminal —
  glyphs, labels and unread/evidence badges.
- The home grid is Blue / Profile / Settings only. Swipe up from the
  grid (or tap the faint chevron) opens the app drawer: the wallpaper
  blurred (sigma 18) and darkened 45% behind the full alphabetical
  catalogue — Blue, Files, Messages, Notes, Profile, Settings, Store,
  Terminal (Store added round 13). Nothing else exists: no dummy apps,
  every tile opens a working screen.
- Renames: "Signal Tuner" -> Terminal, "Evidence" -> Files
  (player-facing titles; internal class/route names unchanged).

### §2 revision (secure inbox rebuild)

Player correction: the inbox read as a radio interface, not a phone.
Deleted: the `RELAY TRAFFIC` header, the all/island/home tabs (phones
sort by recency, not location), the wallpaper/glass backdrop, media
thumbnails on rows, the crimson awaiting-choice `!` badge and border,
the `RELAY LOST` row label, presence dots and the red-accent chrome.
The list is one unified recency-sorted column on solid `#0F0F0F` under a
plain "Messages" title. Trust thresholds on the row rule follow the TDD
(green >= 7 / yellow 4-6 / red <= 3, exact iOS hexes) rather than the
older `TrustBand` bands (<= 2 red), which remain for their other
consumers/tests. The group thread's display name is now "Island Group"
(seed rename; the row also normalises it so persisted saves repaint).
The choice-follow behaviour (auto-opening the conversation a pending
choice belongs to when the board has no row for it) is unchanged.

### Round 13 revision (profile modal, Settings app, Store app)

The Player Profile screen was rebuilt from scratch as a full-screen
modal on `#0F0F0F` (thin white 24px X top-right, swipe-down dismiss, one
curved 1px `#262626` divider under the identity band): 84px framed
avatar with camera-glyph badge, the name in Caveat (the only handwriting
on the screen; everything else Inter sans), pronouns, and the real
account line — `Account ID · XXXX-XXXX` from the first 8 chars of the
signed-in uid, long-press copies the full uid. Identity fields
(name/pronouns/bio), Your colour (HSV wheel + brightness slider + hex;
writes `phoneOsProvider.setAccent` and prefs `accent_hex`, repainting
bubbles, the gesture pill and every active state live), Portrait frame
(`frameInner`/`frameGlow`/`frameCorners` on `PhoneOsState`, applied to
the modal avatar and the Home disc) and Saved to Device (64px export
thumbnails, dashed empty box, full-screen preview + native share) stay
in the modal. Deleted outright: teal fill, dotted/striped band, lock
icon (the chosen name renders as a read-only boxed field), the coins
line and the version line.

Device behaviour moved to a new Settings app (gear tile): grouped cards
(`#1C1C1E`, r14, 1px `#2C2C2E`, 54px rows) — Sound (key/text, music
toggles), Playback (master mute; message pace 1x/2x/4x/6x via selector
sheet, writing the chat's `paceMultiplier`), Wallpaper (the existing
picker, unchanged) and Account (sign out / delete account, native
confirm dialogs). Coins and the Multimedia Package moved to a new Store
app in the drawer (balance, package buy/owned, coin packs; purchases
through `economyProvider.purchase` with Play prices). The status bar
gained the WiFi glyph left of the signal bars (three 1px white arcs;
30% + slash on the dropped-relay rule).

## Round 14 revision — Customize sub-screen, designer frame

The Profile modal (approved in round 13) is unchanged except one thing:
the inline colour/frame sections moved out into a new `Customize`
sub-screen behind a Customize button (back chevron / edge swipe returns).
Customize holds Section A (160px colour wheel + brightness + mock-bubble
live preview; writes `phoneOsProvider.setAccent` so Messenger bubbles,
the home button and the gesture bar repaint instantly), Section B
(Avatar Frame designer: 120px live preview, Shape 0–100% / Thickness
0–4px / Glow 0–15px sliders — white ring, accent glow — persisted as
`phoneos.frameShape` / `frameThickness` / `frameGlowBlur`, migrated from
the discrete round-13 keys), and Section C (Your Interests: favourite
movies / music / one thing you love, saved to plain prefs). The Home
disc, the modal avatar and the designer preview all render through one
shared `avatarFrameDecoration` helper, so a slider move repaints every
surface identically. Settings was verified already system-only
(sound/playback/wallpaper/account) — no customization ever lived there;
its toggles keep the accent tint from round 13. Captures:
`review-customize` + `review-customize-frame` replace the old profile
colour/frame shots; `review-profile-top` now shows the Customize button.

## Round 15 revision — Character dossiers as Intel Files

`CharacterProfileScreen` was rewritten from the old handwritten case
sheet (teal `OceanBackdrop`, Caveat script faces, the shared
`DossierHeader` masthead, tagline + opening line, wristband margin note,
sent-photo gallery, "what you know" clue list, hallucination vignette)
into a dark, read-only Intel File in the round 13–14 native style: solid
`#0F0F0F`, Inter throughout with JetBrainsMono only for the Data Points
labels, white headers on `#8E8E93` body grey, no cursive anywhere. The
header is now local to this screen (the shared `DossierHeader` used by
episode-end/vault/hacking/setup is untouched): an 84px circular avatar
whose ring is the character's trust band colour (red ≤ 3, yellow 4–6 or
untracked, green ≥ 7 — the inbox bands, never the player's designer
frame), 24px bold name, 14px grey pronouns and a close X top-right.
Below it, the hero trust bar: a full red → yellow → green gradient with a
white marker at `CharacterDossier.trustFractionFor`, `Trust` left and the
capitalised trust word right; absent only when the run tracks no trust
for that person (Mom/Chloe in a fresh run). The stacked cards
(`#1C1C1E`, r12, 1px `#333333`) are A Summary (the bio's first paragraph,
15px grey — the one place the bio is printed again, by spec), B Data
Points (STATUS Reachable/Offline from live presence, CONNECTION as the
relation line's first phrase, LAST SEEN location + time), C Timeline
(THEN/NOW where the cast file carries them), D Locked Intel (`#121212`,
red-orange warning border, lock icon; locked reads "Still locked. The
story has not reached this yet." in italic grey, opened by its script flag to
the secret text, tap is a no-op) and E Voice (16px white quote behind a
2px character-accent rule). Dropped from this screen per spec: tagline,
opening line, wristband note, gallery strip, clue list and the
hallucination overlay — `CharacterGallery`, `CharacterDossier` and the
glitch widgets are untouched. Captures: `phone-7` (Maya, seeded steady)
plus repo-only `review-dossier-beatrice` (seeded trust 1, red ring) and
`review-dossier-chloe` (seeded trust_sister 5, yellow ring), each with a
scrolled `-lower` variant so Locked Intel and Voice are judged too.

Correction (same round, on review): the first Intel Files pass stacked
the five sections as titled bordered cards and read as a diary, not a
profile. Rebuilt exactly on the Player Profile's form: thin white X on
its own row plus swipe-down dismiss, the centred identity band (84px
trust-ring avatar, Caveat name only, pronouns, role as the monospace
third line in the account-reference slot), the sagging curved divider,
then 13px grey field labels over simple `#1C1C1E` boxed fields (profile
section headers 18px + italic subtitles for Data Points / Timeline /
Locked Intel / Voice). Same data, same gating, same trust bar — now
sitting as the first field under the divider. Captures regenerated:
`phone-7`, `review-dossier-beatrice(+lower)`, `review-dossier-chloe(+lower)`.
Follow-up: all em dashes removed from every profile string (bios,
Timeline fields, relations, wristbands, LAST SEEN, the locked line),
pinned by a smoke assert over the whole cast file's profile text.

