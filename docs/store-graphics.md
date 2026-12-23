# Play Store graphics

The screenshots, the icon and the feature graphic for the Play listing are
**generated**, not captured by hand, and the copies in
[`docs/store-graphics/`](store-graphics/) are the current set.

## Why not screenshot a phone

A screenshot taken on a modern Android phone is 1080x2400 — 2.22:1 — and Play
rejects anything longer than **2:1** at upload. Every store listing that fails
has usually failed on that, or on a PNG that still has an alpha channel.

So the screens themselves are rendered: `screen_capture_test.dart` mounts the
real `ChatRoomScreen`, `PhoneInboxScreen`, `EvidenceVaultScreen`,
`HackingToolScreen` and the `ChoiceDrawer` against a seeded local mirror, lays
them out at the app's real 360x640 logical size the way a 1080p phone renders
them, and rasterises at 3x to exactly **1080x1920** (9:16).

Nothing is mocked up. The bubbles are `MessageBubble`, the drawer is the real
notched sheet with the player's portrait, and the case board is the real one.
Pushing a change to a screen updates the store listing's imagery with it.

Play's own rules, as they stand:

| Asset | Requirement |
| --- | --- |
| Phone screenshot | JPEG or 24-bit PNG, **no alpha**, each side 320–3840 px, long side ≤ 2x short side, 2–8 of them |
| Recommendation eligibility | at least 4 at 1080x1920 or larger |
| Feature graphic | exactly **1024x500**, no alpha — required to publish at all |
| App icon | **512x512** 32-bit PNG **with** alpha, ≤ 1024 KB — the one asset that wants transparency |

## Regenerate

Push a change to `tool/store_assets/` (or run the workflow by hand:
**Actions → Store graphics → Run workflow**). It renders the frames, composes
the Play-spec files, checks them against the table above, and publishes the
result to `docs/store-graphics/`, committing them back to the branch.

Locally, for the two assets that do not need Flutter:

```bash
pip install Pillow
python3 tool/store_assets/compose_play_assets.py   # needs store_assets/generated/*.png
python3 tool/store_assets/verify_play_assets.py
```

## Upload

Play Console → **Grow users → Store presence → Main store listing → Graphics**,
then the phone section. Drag in:

- `phone-1.png` … `phone-7.png`
- `icon-512.png` under **App icon**
- `feature-graphic.png` under **Feature graphic**

Alt text (140 characters max each, and worth writing — it is read aloud):

| File | What it shows | Suggested alt text |
| --- | --- | --- |
| phone-1 | The choice drawer (opener) | A conversation with Captain Kai, with the player's three replies offered in their own handwriting |
| phone-2 | The group relay | The island group chat, where Abigail describes a woman standing by the keypad, just watching |
| phone-3 | The evidence board | The evidence vault: four exhibits, led by the damaged frame from Sub-Level B |
| phone-4 | The decryption tool | The relay tool, aligning a carrier wave against a lit band to repair a corrupted frame |
| phone-5 | A private relay | Captain Kai, anchored offshore, describing the pier gate being chained |
| phone-6 | The inbox | The relay board: the island at night, with the team's conversations pinned over it as cards, two of them carrying a photograph |
| phone-7 | A character dossier | Maya's file: three facts on record, the photographs she has sent, and the way she talks |

## Editing the frames

The seven captures are listed at the bottom of `main()` in
`tool/store_assets/screen_capture_test.dart`. The conversation content comes from
`_groupThread()`, `_kaiThread()`, `_sisterThread()` and `_thread()`, declared
**oldest first**; the case board is `_evidence()`; the inbox previews are the
`ChatThread` rows seeded just before `saveEvidence`.

Two things to keep in mind when changing the content:

- Seed the **thread row** as well as the messages. The inbox reads its preview
  from the row, so messages alone leave every conversation saying "Open the
  relay". The row also carries the in-game time the card shows: without it a
  card full of traffic reads "no signal yet".
- Seed **`saveInboxLastMedia`** for any conversation whose last line is a
  photograph. That record is what the card's thumbnail is drawn from on a
  launch where the conversation itself is not in memory; skip it and the card
  shows its text with no picture beside it.
- Keep each row's preview and that record in agreement: the card puts the two
  next to each other, and a photograph that does not match the sentence reads
  as a broken screen in a store listing.
- Player lines must be `MessageType.playerReply`. As `MessageType.text` they
  render as an incoming bubble labelled "player" rather than the right-aligned
  outgoing one.

Four Flutter test-host traps are already handled there, and are worth knowing
before changing it:

- **Fonts do not exist in the test host.** Every family resolves to a
  placeholder that draws a box. `_loadFonts()` loads the bundled TTFs, and fails
  the build if one is missing. The same applies to `Icons.*`, which is why the
  read receipt is painted rather than set in MaterialIcons.
- **Async work never completes** inside `testWidgets`, so `toImage`,
  `FontLoader` and image decoding all run through `tester.runAsync`. Without it
  they hang until the 10-minute timeout and report nothing.
- **The icon font is a placeholder too.** Every bit of real chrome is an
  `Icons.*` glyph, and without the real `MaterialIcons-Regular.otf` copied out of
  the Flutter SDK, the navigator, the back arrow and the coin badge all render
  as empty squares. The workflow copies it; the renderer fails loudly without it.
- **Awaiting a Future that only completes on player input hangs the run.** The
  choice drawer capture calls `requestChoice`, which resolves when someone taps
  an option — it must be fire-and-forget, hence `unawaited`.

Also: emoji have no font in this repo, so avoid them in store copy.
