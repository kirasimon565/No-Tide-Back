"""Build the Play preview assets that Play will not accept by hand.

Inputs
  store_assets/generated/*.png            phone captures rendered from widgets
  assets/images/branding/app_icon.png     512x512 RGBA icon
  assets/images/title/logo_no_tide_back.png
  assets/images/title/bg_title_screen.png

Outputs, all in store_assets/play/
  phone-1..7.png       1080x1920, 24-bit PNG, no alpha   (Play: 2-8, 9:16)
  de/phone-1..7.png    the same seven frames, German listing
  fr/phone-1..7.png    the same seven frames, French listing
  icon-512.png         512x512, 32-bit PNG, alpha, <1MB  (Play: exact)
  feature-graphic.png  1024x500, 24-bit PNG, no alpha    (Play: exact)

Every screenshot and the feature graphic are flattened onto an opaque canvas,
because Play rejects any that still carry an alpha channel. That is the most
common upload rejection and it is invisible if you export carelessly. The icon
is the opposite: Play wants real alpha there and applies its own corner mask.
"""
import re
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "store_assets" / "generated"
OUT = ROOT / "store_assets" / "play"
BRAND = ROOT / "assets" / "images" / "branding"
TITLE = ROOT / "assets" / "images" / "title"

CANVAS = (30, 37, 43)          # #1E252B, the app's own slate canvas
PHONE = (1080, 1920)
FEATURE = (1024, 500)
ICON = (512, 512)
ICON_MAX_KB = 1024


def flatten(img: Image.Image, size=None, bg=CANVAS) -> Image.Image:
    """Opaque RGB image of an exact size - what Play requires for screenshots."""
    if img.mode != "RGB":
        img = img.convert("RGBA")
        base = Image.new("RGBA", img.size, bg + (255,))
        base.alpha_composite(img)
        img = base
    img = img.convert("RGB")
    if size is not None and img.size != size:
        img = img.resize(size, Image.LANCZOS)
    return img


def horizontal_gradient(width: int, height: int, start: int, end: int,
                        gamma: float) -> Image.Image:
    """One-pixel column ramp, stretched - avoids a per-pixel Python loop."""
    ramp = Image.new("L", (width, 1))
    ramp.putdata([int(start + (end - start) * (x / max(1, width - 1)) ** gamma)
                  for x in range(width)])
    return ramp.resize((width, height), Image.NEAREST)


def compose_screenshots() -> list:
    # phone-N.png captures are the Play listing set (renumbered in capture
    # order); review-*.png captures are for looking at screens in the repo
    # (docs/store-graphics) and bypass the Play 2-8 screenshot cap, so they
    # are flattened under their own names and never renumbered into the set.
    reviews = sorted(p for p in GEN.glob("review-*.png"))
    written = []
    # Three listing sets, one sequence each: the default (English) set at
    # the top level, de/fr in subfolders for their localized listings. The
    # locale infix in the capture names (phone-de-1.png) keeps the sets
    # from interleaving in one glob, and numbering follows the captured N.
    for pattern, outdir in (
        (re.compile(r"^phone-(\d+)\.png$"), OUT),
        (re.compile(r"^phone-de-(\d+)\.png$"), OUT / "de"),
        (re.compile(r"^phone-fr-(\d+)\.png$"), OUT / "fr"),
    ):
        numbered = []
        for src in GEN.glob("phone*.png"):
            match = pattern.match(src.name)
            if match:
                numbered.append((int(match.group(1)), src))
        if not numbered:
            if outdir == OUT:
                raise SystemExit(
                    "no captures in store_assets/generated - render them first:\n"
                    "  flutter test tool/store_assets/store_capture_test.dart --update-goldens"
                )
            continue
        outdir.mkdir(parents=True, exist_ok=True)
        for index, src in sorted(numbered):
            out = outdir / f"phone-{index}.png"
            flatten(Image.open(src), PHONE).save(out, "PNG", optimize=True)
            written.append(out)
    for src in reviews:
        out = OUT / src.name
        # Reviews keep their native size/aspect (the header crop is a
        # 1080x645 strip; forcing PHONE size would stretch it).
        flatten(Image.open(src)).save(out, "PNG", optimize=True)
        written.append(out)
    return written


def compose_icon() -> Path:
    """512x512 with alpha, under 1024 KB.

    Uploaded as a full square: Play rounds the corners itself, so a pre-rounded
    icon would come out double-cropped.
    """
    icon = Image.open(BRAND / "app_icon.png").convert("RGBA")
    if icon.size != ICON:
        icon = icon.resize(ICON, Image.LANCZOS)
    out = OUT / "icon-512.png"
    icon.save(out, "PNG", optimize=True)
    if out.stat().st_size / 1024 > ICON_MAX_KB:
        icon.save(out, "PNG", compress_level=9)
    kb = out.stat().st_size / 1024
    if kb > ICON_MAX_KB:
        raise SystemExit(f"icon is {kb:.0f} KB, Play caps it at {ICON_MAX_KB} KB")
    return out


def compose_feature() -> Path:
    """1024x500, no alpha, focal point centred.

    The episode art bleeds in from the right and fades into the canvas colour so
    the wordmark on the left still reads; everything that matters sits inside
    the middle 80%, because Play crops this differently per placement.
    """
    feature = Image.new("RGB", FEATURE, CANVAS)

    backdrop = TITLE / "bg_title_screen.png"
    if backdrop.exists():
        # Cover-fit the episode art to the whole banner, then fade it in from
        # the left with one gradient. Pasting it at an offset instead leaves a
        # hard vertical seam where the image starts.
        art = flatten(Image.open(backdrop))
        scale = max(FEATURE[0] / art.width, FEATURE[1] / art.height)
        art = art.resize((max(1, int(art.width * scale)),
                          max(1, int(art.height * scale))), Image.LANCZOS)
        left = (art.width - FEATURE[0]) // 2
        art = art.crop((left, 0, left + FEATURE[0], FEATURE[1]))
        # 0 fully transparent on the left, solid on the right.
        mask = horizontal_gradient(FEATURE[0], FEATURE[1], 0, 255, 1.15)
        feature = Image.composite(art, feature, mask)

    logo = TITLE / "logo_no_tide_back.png"
    if logo.exists():
        mark = Image.open(logo).convert("RGBA")
        target_w = int(FEATURE[0] * 0.46)
        mark = mark.resize((target_w, int(mark.height * target_w / mark.width)),
                           Image.LANCZOS)
        base = feature.convert("RGBA")
        base.alpha_composite(mark, (int(FEATURE[0] * 0.09),
                                    (FEATURE[1] - mark.height) // 2))
        feature = base.convert("RGB")

    out = OUT / "feature-graphic.png"
    feature.save(out, "PNG", optimize=True)
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for stale in OUT.glob("*"):
        stale.unlink()
    shots = compose_screenshots()
    icon = compose_icon()
    feature = compose_feature()
    print(f"{len(shots)} phone screenshots -> {OUT}")
    print(f"icon:    {icon.name} {icon.stat().st_size / 1024:.0f} KB")
    print(f"feature: {feature.name} {feature.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
