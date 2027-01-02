"""Refuse to hand Play an asset that Play would reject.

Every rule here is one Play Console enforces at upload time, and several of them
fail silently in a design tool. Encoded as a check so a future change to the
renderer cannot quietly produce an unusable file:

  screenshots        JPEG or 24-bit PNG, no alpha, each side 320-3840 px,
                     long side <= 2x short side, at least 2 (we ship 6),
                     <= 8 MB each, and >= 4 at 1080px+ for recommendation
                     eligibility (9:16 portrait: 1080x1920)
  feature graphic    exactly 1024x500, no alpha
  icon               exactly 512x512, alpha REQUIRED, <= 1024 KB

Run after compose_play_assets.py.
"""
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PLAY = ROOT / "store_assets" / "play"

MAX_BYTES = 8 * 1024 * 1024
ICON_MAX_BYTES = 1024 * 1024

problems = []
notes = []


def has_alpha(img):
    return img.mode in ("RGBA", "LA") or (
        img.mode == "P" and "transparency" in img.info
    )


def check_screenshots(directory, label=""):
    shots = sorted(directory.glob("phone-*.png"))
    if not 2 <= len(shots) <= 8:
        problems.append(f"{label}Play wants 2-8 phone screenshots, found {len(shots)}")
    promoted = 0
    for path in shots:
        img = Image.open(path)
        width, height = img.size
        if has_alpha(img):
            problems.append(f"{label}{path.name}: has an alpha channel (Play rejects it)")
        if not (320 <= width <= 3840 and 320 <= height <= 3840):
            problems.append(f"{label}{path.name}: {width}x{height} outside 320-3840 px")
        long_side, short_side = max(img.size), min(img.size)
        if long_side > 2 * short_side:
            problems.append(
                f"{label}{path.name}: {long_side}/{short_side} exceeds Play's 2:1 cap "
                "(a raw 1080x2400 capture fails here)"
            )
        size = path.stat().st_size
        if size > MAX_BYTES:
            problems.append(f"{label}{path.name}: {size / 1e6:.1f} MB, over 8 MB")
        if width >= 1080 and height >= 1920 and height > width:
            promoted += 1
    if promoted < 4:
        problems.append(
            f"{label}only {promoted} screenshots are 1080x1920 or larger; Play wants 4+ "
            "for recommendation eligibility"
        )
    notes.append(f"{label}{len(shots)} screenshots, {promoted} at 1080x1920+")


def check_feature():
    path = PLAY / "feature-graphic.png"
    if not path.exists():
        problems.append("feature-graphic.png missing (Play requires one)")
        return
    img = Image.open(path)
    if img.size != (1024, 500):
        problems.append(f"feature graphic is {img.size}, Play wants exactly 1024x500")
    if has_alpha(img):
        problems.append("feature graphic has an alpha channel (Play rejects it)")
    notes.append(f"feature graphic {img.size[0]}x{img.size[1]}")


def check_icon():
    path = PLAY / "icon-512.png"
    if not path.exists():
        problems.append("icon-512.png missing (Play requires one)")
        return
    img = Image.open(path)
    if img.size != (512, 512):
        problems.append(f"icon is {img.size}, Play wants exactly 512x512")
    if not has_alpha(img):
        problems.append(
            "icon must be a 32-bit PNG *with* alpha - this is the one Play asset "
            "that wants transparency"
        )
    size = path.stat().st_size
    if size > ICON_MAX_BYTES:
        problems.append(f"icon is {size / 1024:.0f} KB, Play caps it at 1024 KB")
    notes.append(f"icon {img.size[0]}x{img.size[1]}, {size / 1024:.0f} KB")


check_screenshots(PLAY)
for loc in ("de", "fr"):
    directory = PLAY / loc
    if directory.exists():
        check_screenshots(directory, f"{loc}/")
    else:
        notes.append(
            f"{loc}/: no localized set (Play falls back to the default listing's)"
        )
check_feature()
check_icon()

for note in notes:
    print("ok   " + note)
if problems:
    print("\nPlay would reject this:")
    for problem in problems:
        print("  FAIL " + problem)
    sys.exit(1)
print("\nall Play requirements met")
