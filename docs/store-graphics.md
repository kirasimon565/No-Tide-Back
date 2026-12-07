# Play Store graphics

The screenshots, the icon and the feature graphic for the Play listing are
**generated**, not captured by hand, and the copies in
[`docs/store-graphics/`](store-graphics/) are the current set.

## Why not screenshot a phone

A screenshot taken on a modern Android phone is 1080x2400 — 2.22:1 — and Play
rejects anything longer than **2:1** at upload. Every store listing that fails
has usually failed on that, or on a PNG that still has an alpha channel.

So the frames are composed instead: laid out at the app's real 360x640 logical
size, the way it renders on a 1080p phone, and rasterised at 3x to exactly
**1080x1920** (9:16). Play's own rules, as they stand:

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

- `phone-1.png` … `phone-6.png`
- `icon-512.png` under **App icon**
- `feature-graphic.png` under **Feature graphic**

Alt text (140 characters max each, and worth writing — it is read aloud):

| File | Suggested alt text |
| --- | --- |
| phone-1 | The group chat, where Abigail describes two men in hazmat gear wheeling a gurney toward Sub-Level B |
| phone-2 | A private message thread with Abigail, who has photographed something behind the fence |
| phone-3 | Captain Kai, watching from the boat, reports the island's lights going out and the pier gate being chained |
| phone-4 | Beatrice, alone, describes the biohazard labels she found in the lab |
| phone-5 | A late-night thread with the player's sister, watching a company registry page delete itself |
| phone-6 | The group chat during a site lockdown, as the doors lock from the outside |

## Editing the frames

The cast of screenshots is at the bottom of
`tool/store_assets/store_capture_test.dart`: six `_Shot` entries, each a list of
bubbles declared **oldest first**. Use real episode lines — the listing must show
what the episode actually delivers.

Three Flutter test-host traps are already handled there, and are worth knowing
before changing it:

- **Fonts do not exist in the test host.** Every family resolves to a
  placeholder that draws a box. `_loadFonts()` loads the bundled TTFs, and fails
  the build if one is missing. The same applies to `Icons.*`, which is why the
  read receipt is painted rather than set in MaterialIcons.
- **Async work never completes** inside `testWidgets`, so `toImage`,
  `FontLoader` and image decoding all run through `tester.runAsync`. Without it
  they hang until the 10-minute timeout and report nothing.
- **No `Directionality` ancestor** without a `MaterialApp`, so one is supplied
  explicitly or every `Text` throws.

Also: emoji have no font in this repo, so avoid them in store copy.
