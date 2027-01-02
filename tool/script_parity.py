#!/usr/bin/env python3
"""Structural parity gate for localized NTB scripts.

Localized files (`episode_NN_part_M.<lang>.ntb`) are transcreations of the EN
canonicals (`episode_NN_part_M.ntb`): they must be structurally identical —
same directives, node ids, order, speakers, delays, choice graph, costs,
trust deltas, flags and media refs — with only display text allowed to
differ. Display text is the `text`/`caption`/`title`/`description`/
`learned`/`location` attributes, plus `@environment time=` when the EN
original is a word label (numeric times are parsed clock anchors and must
stay byte-identical).

Run: python3 tool/script_parity.py [--scripts-dir DIR]
Exits non-zero on any structural difference or orphan locale file.
"""

import argparse
import re
import sys
from pathlib import Path

TEXT_ATTRS = ("text", "caption", "title", "description", "learned", "location")
NUMERIC_TIME = re.compile(r"^\d{1,2}:\d{2}")
EN_RE = re.compile(r"^episode_(\d+)_part_(\d+)\.ntb$")
LOCALE_RE = re.compile(r"^episode_(\d+)_part_(\d+)\.([a-z]{2})\.ntb$")


def blank(line, ref_line):
    """Replace display-text attribute values with a placeholder."""
    for a in TEXT_ATTRS:
        line = re.sub(rf'{a}="[^"]*"', f'{a}="§"', line)
    m = re.search(r'time="([^"]*)"', ref_line)
    if m and not NUMERIC_TIME.match(m.group(1)):
        line = re.sub(r'time="[^"]*"', 'time="§"', line)
    return line


def compare(en_path, locale_path):
    """Return a list of structural-difference descriptions (empty = parity)."""
    en = en_path.read_text(encoding="utf-8").split("\n")
    tg = locale_path.read_text(encoding="utf-8").split("\n")
    problems = []
    if len(en) != len(tg):
        problems.append(f"line count differs: EN {len(en)} vs locale {len(tg)}")
        return problems
    bad = 0
    for i, (a, b) in enumerate(zip(en, tg), 1):
        if blank(a, a) != blank(b, a):
            bad += 1
            if bad <= 10:
                problems.append(
                    f"line {i}:\n  EN: {a.strip()[:130]}\n  {locale_path.name}: {b.strip()[:130]}"
                )
    if bad > 10:
        problems.append(f"... and {bad - 10} more differing lines")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--scripts-dir",
        default=str(Path(__file__).resolve().parent.parent / "assets" / "scripts"),
        help="directory holding the .ntb files (default: assets/scripts)",
    )
    args = parser.parse_args()
    scripts_dir = Path(args.scripts_dir)

    en_files = {}  # (episode, part) -> Path
    locale_files = {}  # (episode, part, lang) -> Path
    for path in sorted(scripts_dir.glob("*.ntb")):
        m = EN_RE.match(path.name)
        if m:
            en_files[(m.group(1), m.group(2))] = path
            continue
        m = LOCALE_RE.match(path.name)
        if m:
            locale_files[(m.group(1), m.group(2), m.group(3))] = path

    failures = []
    languages = sorted({lang for _, _, lang in locale_files})
    checked = 0
    for (episode, part, lang), locale_path in sorted(locale_files.items()):
        en_path = en_files.get((episode, part))
        if en_path is None:
            failures.append(
                f"{locale_path.name}: orphan locale file — no EN canonical "
                f"episode_{episode}_part_{part}.ntb"
            )
            continue
        problems = compare(en_path, locale_path)
        checked += 1
        if problems:
            failures.append(
                f"{en_path.name} vs {locale_path.name}:\n  "
                + "\n  ".join(problems)
            )

    # Coverage report (informational; missing locales fall back to EN).
    episodes = sorted({ep for ep, _ in en_files})
    for ep in episodes:
        parts = sorted({p for e, p in en_files if e == ep})
        line = f"episode {ep}: EN parts {len(parts)}"
        for lang in languages:
            have = sum(1 for (e, _, l) in locale_files if e == ep and l == lang)
            line += f", {lang} {have}/{len(parts)}"
        print(line)
    print(f"parity checked: {checked} locale file(s)")

    if failures:
        print(f"\nPARITY FAILURES ({len(failures)}):", file=sys.stderr)
        for f in failures:
            print(f"- {f}", file=sys.stderr)
        return 1
    print("parity: all locale files structurally identical to EN canonicals")
    return 0


if __name__ == "__main__":
    sys.exit(main())
