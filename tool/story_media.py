#!/usr/bin/env python3
"""Story media helper — the file names, and a check on what the artwork is.

The story is written in prose. Photos, voice notes and clips are the three things
prose cannot carry, so they are named here instead: a script may say `file="X"` and
the app resolves X by its prefix. That makes the name a contract, and this tool is
the contract written down.

  request <episode>   every media file that episode's scripts name, what it should
                      show (the caption is the brief), and whether it is in the build
  check               verify the files on disk are what their extensions claim

`check` exists because three exhibits shipped as `.jpg` files that were really WebP.
They displayed in a browser and failed in `Image.asset` with no useful message.
The bytes are the only trustworthy answer, and CI already refuses them — this tells
you before you commit rather than after.
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

IMAGE_EXT = ('.jpg', '.jpeg', '.png')
AUDIO_EXT = ('.mp3', '.wav', '.ogg', '.opus', '.m4a')
VIDEO_EXT = ('.mp4', '.webm', '.mov', '.mkv')


def resolve(name: str) -> str:
    """Mirror of `AssetCatalog.resolve` — where a bare name lands in the bundle."""
    if name.startswith('assets/'):
        return name
    base = os.path.basename(name)
    lower = base.lower()
    if lower.startswith('avatar_'):
        return f'assets/images/characters/{base}'
    if lower.startswith('doc_'):
        return f'assets/images/documents/{base}'
    if lower.startswith('casefile_'):
        return f'assets/images/casefile/{base}'
    if lower.startswith('img_'):
        return f'assets/images/evidence/{base}'
    if lower.startswith('bgm_'):
        return f'assets/audio/bgm/{base}'
    if lower.endswith(VIDEO_EXT):
        return f'assets/video/{base}'
    if lower.startswith('aud_') or lower.endswith(('.ogg', '.m4a')):
        return f'assets/audio/voice/{base}'
    if lower.endswith(('.mp3', '.wav')):
        return f'assets/audio/sfx/{base}'
    return f'assets/images/{base}'


def kind_of(path: str) -> str:
    lower = path.lower()
    if lower.endswith(IMAGE_EXT):
        return 'photo'
    if lower.endswith(AUDIO_EXT):
        return 'sound'
    if lower.endswith(VIDEO_EXT):
        return 'clip'
    return 'other'


def referenced(patterns: list[str]) -> dict[str, dict]:
    """Media a set of scripts names, with the caption that describes it."""
    found: dict[str, dict] = {}
    for pattern in patterns:
        for path in sorted(glob.glob(os.path.join(ROOT, pattern))):
            for lineno, line in enumerate(open(path, encoding='utf-8'), 1):
                for match in re.finditer(r'(?:file|image|photo)="([^"]+)"', line):
                    name = match.group(1).strip()
                    if not name or '{' in name or '}' in name:
                        continue
                    caption = re.search(r'caption="([^"]*)"', line)
                    dur = re.search(r'duration="([^"]*)"', line)
                    tag = line.strip().split()[0].lstrip('@')
                    found.setdefault(name, {
                        'caption': caption.group(1) if caption else '',
                        'duration': dur.group(1) if dur else '',
                        'tag': tag,
                        'script': os.path.basename(path),
                        'line': lineno,
                    })
    return found


# ------------------------------------------------------------------------ request
def cmd_request(args: argparse.Namespace) -> int:
    patterns = args.scripts or [f'assets/scripts/{args.episode}*.ntb']
    items = referenced(patterns)
    if not items:
        print(f'No media referenced by {patterns[0]} — nothing to draw or record.')
        return 0

    missing_by_kind: dict[str, list] = {'photo': [], 'sound': [], 'clip': [], 'other': []}
    present = 0
    for name, meta in items.items():
        path = resolve(name)
        if os.path.isfile(os.path.join(ROOT, path)):
            present += 1
        else:
            missing_by_kind[kind_of(path)].append((name, path, meta))

    total_missing = sum(len(v) for v in missing_by_kind.values())
    print(f'{len(items)} media files named, {present} in the build, '
          f'{total_missing} still to make\n')

    headings = {
        'photo': 'PHOTOS — one still image, as the character describes it',
        'sound': 'VOICE NOTES and sound — recorded, not scored',
        'clip': 'CLIPS',
        'other': 'OTHER',
    }
    for kind in ('photo', 'sound', 'clip', 'other'):
        group = missing_by_kind[kind]
        if not group:
            continue
        print(f'== {headings[kind]} ({len(group)}) ==')
        for name, path, meta in sorted(group):
            print(f'  {name}')
            print(f'      drop in:  {path}')
            if meta['duration']:
                print(f'      length:   {meta["duration"]}')
            if meta['caption']:
                print(f'      the brief: {meta["caption"][:110]}')
        print()

    if total_missing == 0:
        print('Nothing to make — every file this episode names is in the build.')
    return 0


# -------------------------------------------------------------------------- check
def cmd_check(args: argparse.Namespace) -> int:
    """Are the files what their extensions say they are?"""
    bad: list[str] = []
    checked = 0
    for path in sorted(glob.glob(os.path.join(ROOT, 'assets/**/*'), recursive=True)):
        if not os.path.isfile(path):
            continue
        lower = path.lower()
        rel = os.path.relpath(path, ROOT)
        if lower.endswith(IMAGE_EXT):
            checked += 1
            head = open(path, 'rb').read(16)
            jpeg = head[:2] == b'\xff\xd8'
            png = head[:8] == b'\x89PNG\r\n\x1a\n'
            webp = head[:4] == b'RIFF' and head[8:12] == b'WEBP'
            if lower.endswith('.png') and not png:
                bad.append(f'{rel}: named .png, is {"WebP" if webp else "not PNG"}')
            elif lower.endswith(('.jpg', '.jpeg')) and not jpeg:
                bad.append(f'{rel}: named .jpg, is {"WebP" if webp else "not JPEG"}')
        elif lower.endswith(('.mp3', '.ogg', '.wav', '.m4a', '.opus')):
            checked += 1
            head = open(path, 'rb').read(16)
            mp3 = head[:3] == b'ID3' or (head[0] == 0xFF and (head[1] & 0xE0) == 0xE0)
            ogg = head[:4] == b'OggS'
            riff = head[:4] == b'RIFF'
            ftyp = head[4:8] == b'ftyp'
            if lower.endswith(('.ogg', '.opus')) and not ogg:
                bad.append(f'{rel}: named .ogg/.opus, is actually '
                           f'{"MP3" if mp3 else "WAV" if riff else "an MP4 container" if ftyp else "unknown"}')
            elif lower.endswith('.mp3') and not mp3:
                bad.append(f'{rel}: named .mp3, is actually '
                           f'{"Ogg" if ogg else "WAV" if riff else "unknown"}')

    print(f'{checked} image and audio files inspected')
    if bad:
        print(f'\n{len(bad)} file(s) do not match their extension:')
        for row in bad:
            print(f'  {row}')
        print('\nA wrong extension still opens in a browser and fails in the app. '
              'Re-save in the format the name claims.')
        return 1
    print('Every file is the format its extension says.')
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)

    p_req = sub.add_parser('request', help='list media an episode needs')
    p_req.add_argument('episode', nargs='?', default='episode_02',
                       help='script prefix, e.g. episode_02 (default)')
    p_req.add_argument('--scripts', nargs='*', help='explicit script globs instead')

    sub.add_parser('check', help="verify files match their extensions")

    args = ap.parse_args()
    return cmd_request(args) if args.cmd == 'request' else cmd_check(args)


if __name__ == '__main__':
    raise SystemExit(main())
