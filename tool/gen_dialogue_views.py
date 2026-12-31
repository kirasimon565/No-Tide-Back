#!/usr/bin/env python3
"""Regenerate dialogue/*.txt plain views from .ntb scripts.
Usage: gen2.py <scripts_dir> <out_dir>"""
import os, re, sys

PARAM_RE = re.compile(r'(\w+)="((?:[^"\\]|\\.)*)"')

def params(line):
    return dict(PARAM_RE.findall(line))

NAMES = {'sister': 'Sister', 'mom': 'Mom', 'kathy': 'Kathy', 'maya': 'Maya',
         'abigail': 'Abigail', 'beatrice': 'Beatrice', 'jessica': 'Jessica',
         'kai': 'Kai', 'chloe': 'Chloe', 'player': 'Player'}

def disp(sender, chat):
    key = sender
    if not key and chat:
        key = chat[3:] if chat.startswith('dm_') else chat
        if key not in NAMES and key != 'group_island':
            key = None
        elif key == 'group_island':
            key = None
    if key:
        return NAMES.get(key, key.capitalize())
    return 'System'

def char_names(lines):
    m = {}
    for raw in lines:
        nd = re.match(r'^\s*@character\b(.*)$', raw)
        if nd:
            prm = params(raw)
            if prm.get('id') and prm.get('name'):
                m[prm['id']] = prm['name']
    return m

def render(path, ep, part):
    lines = open(path, encoding='utf-8').read().splitlines()
    cnames = char_names(lines)
    def full_name(key, chat=None):
        if key == 'player':
            return 'You'
        if key and key in cnames:
            return cnames[key]
        if key and not re.fullmatch(r'[a-z0-9_]+', key):
            return key
        return disp(key, chat)
    out = [f"# Episode {ep:02d} Part {part} — plain dialogue editing view",
           '# Edit only the words after "Speaker:" (and after ">" for choices).',
           "# The [bracketed ids] at line ends are plumbing — ignore them, never edit them.",
           '# Lines starting with "!" or "~" are context only. Full rules: dialogue/README.md',
           ""]
    i = 0
    n = len(lines)

    def node(line):
        m = re.match(r'^(\s*)@([A-Za-z_][A-Za-z0-9_]*)(.*)$', line)
        if not m:
            return None
        return len(m.group(1)), m.group(2), params(line)

    def render_choice(i):
        line = lines[i]
        base, _, prm = node(line)
        cid = prm.get('id', '')
        out.append(f"[choice {cid}]")
        i += 1
        while i < n:
            raw = lines[i]
            if raw.strip() == '':
                i += 1
                continue
            nd = node(raw)
            if nd is None or nd[0] <= base:
                break
            indent, name, prm2 = nd
            if indent == base + 2 and name == 'choice_if':
                cond = prm2.get('condition', prm2.get('cond', prm2.get('if', '')))
                if not cond:
                    cond = raw.strip()[len('@choice_if'):].strip()
                # nested option at base+4
                i += 1
                while i < n:
                    raw2 = lines[i]
                    if raw2.strip() == '':
                        i += 1
                        continue
                    nd2 = node(raw2)
                    if nd2 is None or nd2[0] <= base + 2:
                        break
                    if nd2[0] == base + 4 and nd2[1] in ('reply', 'choice_locked'):
                        i = render_option(i, base + 4, prefix=f"[if {cond}] ")
                        break
                    i += 1
                continue
            if indent == base + 2 and name in ('reply', 'choice_locked'):
                locked_prefix = ""
                if name == 'choice_locked':
                    locked_prefix = f"[locked · {prm2.get('cost', '?')}] "
                i = render_option(i, base + 2, prefix=locked_prefix)
                continue
            i += 1
        return i

    def collect_annotations(i, opt_indent):
        """Children of an option node (indent > opt_indent). Returns (annots, next_i)."""
        annots = []
        while i < n:
            raw = lines[i]
            if raw.strip() == '':
                i += 1
                continue
            nd = node(raw)
            if nd is None or nd[0] <= opt_indent:
                break
            name, prm3 = nd[1], nd[2]
            if name == 'goto':
                target = prm3.get('target', re.search(r'@goto\s+(\S+)', raw).group(1) if re.search(r'@goto\s+(\S+)', raw) else '')
                annots.append(f"goto {target}")
            elif name == 'set':
                annots.append(raw.strip()[1:])  # @set ... -> set ...
            else:
                annots.append(raw.strip())
            # skip deeper children of this child
            i += 1
            child_indent = nd[0]
            while i < n:
                nd2 = node(lines[i]) if lines[i].strip() else None
                if lines[i].strip() == '':
                    i += 1
                    continue
                if nd2 is not None and nd2[0] > child_indent:
                    i += 1
                    continue
                break
        return annots, i

    def render_option(i, opt_indent, prefix=""):
        _, _, prm2 = node(lines[i])
        text = prm2.get('text', '')
        annots, j = collect_annotations(i + 1, opt_indent)
        suffix = ""
        goto_annots = [a for a in annots]
        if goto_annots:
            suffix = "  (" + "; ".join(goto_annots) + ")"
        out.append(f"  > {prefix}{text}{suffix}")
        return j

    while i < n:
        raw = lines[i]
        s = raw.strip()
        if not s:
            i += 1
            continue
        if s.startswith('::'):
            if out and out[-1] != "":
                out.append("")
            out.append(s)
            out.append("")
            i += 1
            continue
        nd = node(raw)
        if nd is None:
            i += 1
            continue
        indent, name, prm = nd
        if name == 'choice':
            i = render_choice(i)
            continue
        if name == 'message':
            who = disp(prm.get('sender'), prm.get('chat'))
            txt = prm.get('text', '')
            mid = prm.get('id')
            out.append(f"{who}: {txt}" + (f" [{mid}]" if mid else ""))
            i += 1
            continue
        if name == 'thought':
            txt = prm.get('text', '')
            mid = prm.get('id')
            out.append(f"(thought): {txt}" + (f" [{mid}]" if mid else ""))
            i += 1
            continue
        if name in ('image', 'video', 'audio'):
            who = disp(prm.get('sender'), prm.get('chat'))
            kind = prm.get('kind', name)
            f = prm.get('file', '')
            cap = prm.get('caption', prm.get('text', ''))
            mid = prm.get('id')
            if prm.get('sender') or who != 'System':
                out.append(f"{who}: [{kind} {f}] {cap}" + (f" [{mid}]" if mid else ""))
            elif mid:
                out.append(f"System: [{kind} {f}] {cap} [{mid}]")
            else:
                line = f"~ Unknown: [{kind} {f}]"
                if cap:
                    line += f" {cap}"
                out.append(line)
            i += 1
            continue
        if name == 'system_message':
            txt = prm.get('text', '')
            mid = prm.get('id')
            out.append(f"System: {txt}" + (f" [{mid}]" if mid else ""))
            i += 1
            continue
        if name == 'notification':
            who = full_name(prm.get('sender'), prm.get('chat'))
            out.append(f"! {who}: {prm.get('text', '')}")
            i += 1
            continue
        if name == 'react_message':
            who = full_name(prm.get('sender'), prm.get('chat'))
            out.append(f"~ {who} reacts {prm.get('emoji', '')}")
            i += 1
            continue
        if name == 'add_evidence':
            out.append(f"~ [evidence {prm.get('id', '')}]")
            i += 1
            continue
        if name == 'package_notice':
            out.append(f"System: MULTIMEDIA PACKAGE: rest of Part {prm.get('part', '')} open now.")
            i += 1
            continue
        # everything else: not rendered
        i += 1

    while out and out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n"

if __name__ == '__main__':
    scripts_dir, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    for ep in (1, 2):
        for part in range(1, 5):
            src = os.path.join(scripts_dir, f"episode_{ep:02d}_part_{part}.ntb")
            if not os.path.exists(src):
                print("skip", src)
                continue
            text = render(src, ep, part)
            dst = os.path.join(out_dir, f"episode_{ep:02d}_part_{part}.txt")
            open(dst, 'w', encoding='utf-8').write(text)
            print("wrote", dst)
