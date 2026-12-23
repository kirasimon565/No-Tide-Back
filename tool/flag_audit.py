#!/usr/bin/env python3
"""Flag audit — which remembered choices are actually remembered.

An acknowledgement in a script is `@set some_flag +1`. That is a promise: the game
will do something with it later. If nothing ever reads the flag, the promise is not
kept and the line is decoration — the player was told their answer mattered and the
game forgot.

For every flag this reports where it is read:

  script   `@if` / `@elseif` in any `.ntb` — it changes the story
  app      named in `lib/` — it reaches a screen (dossier, journal, gating)
  dead     written at least once, read nowhere

Exits non-zero with `--strict` when a dead flag is found, so CI can hold the line
once the existing ones are cleaned up.
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def collect() -> dict[str, dict]:
    flags: dict[str, dict] = {}

    def entry(name: str) -> dict:
        return flags.setdefault(name, {'writes': 0, 'script_reads': 0, 'app_reads': 0,
                                       'sources': set(), 'hook': False})

    for path in sorted(glob.glob(os.path.join(ROOT, 'assets/scripts/*.ntb'))):
        base = os.path.basename(path)
        for line in open(path, encoding='utf-8'):
            stripped = line.strip()
            if stripped.startswith('@set'):
                for m in re.finditer(r'@set\s+([a-z_][a-z0-9_]*)', stripped):
                    e = entry(m.group(1))
                    e['writes'] += 1
                    e['sources'].add(base)
            elif stripped.startswith('@comment') and 'HOOK' in stripped.upper() \
                    and ':' in stripped:
                # `@comment HOOK: kathy_warned_ep1 -> episode_02` marks a flag that is
                # deliberately written now and read later. Without this, a hook and a
                # forgotten choice look identical to the tool.
                for m in re.finditer(r'HOOK:\s*([a-z_][a-z0-9_]*)', stripped, re.I):
                    flags.setdefault(m.group(1), {'writes': 0, 'script_reads': 0,
                                                  'app_reads': 0, 'sources': set()}
                                     )['hook'] = True
            elif stripped.startswith(('@if', '@elseif')):
                for m in re.finditer(r'\b([a-z_][a-z0-9_]*)\b', stripped):
                    name = m.group(1)
                    if name in ('if', 'elseif', 'and', 'or', 'not', 'true', 'false'):
                        continue
                    # Only count names the expression actually compares.
                    if re.search(rf'\b{re.escape(name)}\s*(>=|<=|==|!=|>|<)', stripped):
                        entry(name)['script_reads'] += 1

    # App side: the flag quoted in `lib/`. A declaration in a defaults map
    # (`'suspicion': 0`) is not a read — it is the flag's birth certificate. Counting
    # it would report every flag as surfaced, which is the opposite of the point.
    default_decl = re.compile(r"'([a-z_][a-z0-9_]*)'\s*:\s*(0|false|true|null)\s*[,}]")
    for path in glob.glob(os.path.join(ROOT, 'lib/**/*.dart'), recursive=True):
        for line in open(path, encoding='utf-8'):
            if re.match(r'\s*///', line):
                continue                      # doc comment, not code
            for name in flags:
                if not re.search(rf"'{re.escape(name)}'", line):
                    continue
                stripped = line.strip()
                # skip a bare entry in an initializer map / list of defaults
                if default_decl.search(stripped) and stripped.count(name) == 1:
                    continue
                flags[name]['app_reads'] += 1

    return flags


def cmd_report(args: argparse.Namespace) -> int:
    flags = collect()
    dead = {n: e for n, e in flags.items()
            if e['script_reads'] == 0 and e['app_reads'] == 0 and not e.get('hook')}
    hooks = {n: e for n, e in flags.items()
             if e['script_reads'] == 0 and e['app_reads'] == 0 and e.get('hook')}
    story = {n: e for n, e in flags.items() if e['script_reads'] and not e['app_reads']}
    shown = {n: e for n, e in flags.items() if e['app_reads']}

    print(f'{len(flags)} flags written by the scripts\n')

    def block(title: str, group: dict[str, dict], note: str) -> None:
        if not group:
            return
        print(f'== {title} ({len(group)}) ==')
        for name, e in sorted(group.items(), key=lambda kv: (-kv[1]['writes'], kv[0])):
            print(f'  {name:<24} written {e["writes"]:>2}  script reads {e["script_reads"]:>2}'
                  f'  app reads {e["app_reads"]:>2}')
        print(f'  {note}\n')

    block('READ BY THE STORY', story, 'changes a scene, but no screen ever shows it')
    block('SURFACED IN THE APP', shown, 'reaches a dossier, the journal or a gate')
    # Dead flags are the finding: the player was told this mattered and it did not.
    if hooks:
        print(f'== HOOKS ({len(hooks)}) — written now, read in a later episode ==')
        for name in sorted(hooks):
            print(f'  {name}')
        print('  Deliberate. If the next episode does not read one, it becomes dead.\n')

    if dead:
        print(f'== DEAD ({len(dead)}) — written, never read ==')
        for name, e in sorted(dead.items(), key=lambda kv: -kv[1]['writes']):
            where = ', '.join(sorted(e['sources']))
            print(f'  {name:<24} written {e["writes"]:>2}  in {where}')
        print('\n  The player made a choice and nothing consumed it. Either read the flag\n'
              '  somewhere, or stop pretending it was a choice.')
        if args.strict:
            return 1
    else:
        print('No dead flags: every remembered choice is read somewhere.')

    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--strict', action='store_true',
                    help='exit 1 if any flag is written and never read')
    return cmd_report(ap.parse_args())


if __name__ == '__main__':
    raise SystemExit(main())
