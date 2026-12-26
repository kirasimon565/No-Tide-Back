# Dev tooling for script transcreation worksheets.
# apply:  python3 tools.py apply EN.ntb worksheet.py OUT.ntb
# parity: python3 tools.py parity EN.ntb OUT.ntb
# lengths: python3 tools.py lengths EN.ntb OUT.ntb   (prints ratio>1.2 rows)
import importlib.util
import re
import sys

TEXT_ATTRS = ("text", "caption", "title", "description", "learned", "location")
NUMERIC_TIME = re.compile(r"^\d{1,2}:\d{2}")


def load_ws(path):
    spec = importlib.util.spec_from_file_location("ws", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def get_attr(line, name):
    m = re.search(rf'{name}="([^"]*)"', line)
    return m.group(1) if m else None


def set_attr(line, name, value):
    if '"' in value:
        raise ValueError(f"ASCII double quote in translation for {name}: {value!r}")
    new, n = re.subn(rf'({name}=")[^"]*(")', rf"\g<1>{value}\g<2>", line, count=1)
    if n != 1:
        raise ValueError(f"attr {name} not found in line: {line!r}")
    return new


def apply(en_path, ws_path, out_path):
    ws = load_ws(ws_path)
    lines = open(en_path, encoding="utf-8").read().split("\n")
    out, missing, used = [], [], set()
    choice_id, reply_idx = None, 0
    occ = {}
    c = {"notif": 0, "sys": 0, "thought": 0, "show": 0, "env": 0}

    def take(store, key, what):
        if isinstance(store, list):
            if isinstance(key, int) and 0 <= key < len(store):
                used.add(key)
                return store[key]
            missing.append(f"{what} key={key!r}")
            return None
        if key in store:
            used.add(key)
            return store[key]
        missing.append(f"{what} key={key!r}")
        return None

    for raw in lines:
        s = raw.strip()
        line = raw
        if s.startswith("@choice ") or s.startswith("@choice_locked") and False:
            pass
        if re.match(r"@choice\s", s):
            choice_id, reply_idx = get_attr(s, "id"), 0
        elif s.startswith("@choice_if"):
            choice_id = "IF:" + s[len("@choice_if"):].strip()
            reply_idx = 0
        elif s.startswith("@choice_locked"):
            key = get_attr(s, "id")
            val = take(ws.LOCKED, key, "LOCKED")
            if val is not None:
                line = set_attr(line, "text", val)
        elif s.startswith("@reply"):
            key = f"{choice_id}#{reply_idx}"
            val = take(ws.REP, key, "REP")
            if val is not None:
                line = set_attr(line, "text", val)
            reply_idx += 1
        elif s.startswith("@message"):
            mid = get_attr(s, "id")
            o = occ.get(mid, 0)
            occ[mid] = o + 1
            val = ws.MSG.get(f"{mid}#{o}", ws.MSG.get(mid))
            if val is None:
                missing.append(f"MSG id={mid} occ={o}")
            else:
                used.add(f"MSG:{mid}#{o}" if f"{mid}#{o}" in ws.MSG else f"MSG:{mid}")
                line = set_attr(line, "text", val)
        elif s.startswith("@image") or s.startswith("@video") or s.startswith("@audio"):
            mid = get_attr(s, "id")
            # Bare media refs (@audio file=... with no id/caption) carry no text.
            val = take(ws.CAP, mid, "CAP") if mid is not None and get_attr(s, "caption") is not None else None
            if val is not None:
                line = set_attr(line, "caption", val)
        elif s.startswith("@notification"):
            val = take(ws.NOTIF, c["notif"], "NOTIF")
            if val is not None:
                line = set_attr(line, "text", val)
            c["notif"] += 1
        elif s.startswith("@system_message"):
            val = take(ws.SYS, c["sys"], "SYS")
            if val is not None:
                line = set_attr(line, "text", val)
            c["sys"] += 1
        elif s.startswith("@thought"):
            val = take(ws.THOUGHT, c["thought"], "THOUGHT")
            if val is not None:
                line = set_attr(line, "text", val)
            c["thought"] += 1
        elif s.startswith("@show_text"):
            val = take(ws.SHOW, c["show"], "SHOW")
            if val is not None:
                line = set_attr(line, "text", val)
            c["show"] += 1
        elif s.startswith("@environment"):
            idx = c["env"]
            if idx in getattr(ws, "ENVLOC", {}):
                line = set_attr(line, "location", ws.ENVLOC[idx])
            t = get_attr(s, "time") or ""
            if idx in getattr(ws, "ENVTIME", {}):
                if NUMERIC_TIME.match(t):
                    missing.append(f"ENVTIME on numeric time env[{idx}]")
                else:
                    line = set_attr(line, "time", ws.ENVTIME[idx])
            c["env"] += 1
        elif s.startswith("@add_evidence"):
            eid = get_attr(s, "id")
            # Bare refs (@add_evidence ev2_x) carry no text to localize.
            vals = take(ws.EV, eid, "EV") if eid is not None else None
            if vals:
                line = set_attr(line, "title", vals[0])
                line = set_attr(line, "description", vals[1])
                line = set_attr(line, "learned", vals[2])
        elif s.startswith("@unlock_achievement"):
            aid = get_attr(s, "id")
            vals = take(ws.ACH, aid, "ACH") if aid is not None else None
            if vals:
                line = set_attr(line, "title", vals[0])
                line = set_attr(line, "description", vals[1])
        elif s.startswith("@end_scene"):
            if getattr(ws, "ENDTITLE", None):
                line = set_attr(line, "title", ws.ENDTITLE)
        out.append(line)

    # Unused worksheet entries (typos in keys show up here).
    unused = []
    for mid in ws.MSG:
        if not any(isinstance(u, str) and (u == f"MSG:{mid}" or u.startswith(f"MSG:{mid.split('#')[0]}#")) for u in used):
            unused.append(f"MSG:{mid}")
    for name, store in (("REP", ws.REP), ("CAP", ws.CAP), ("LOCKED", ws.LOCKED)):
        for k in store:
            if k not in used and (name, k) not in used:
                unused.append(f"{name}:{k}")

    if missing:
        print(f"MISSING {len(missing)}:")
        for m in missing:
            print("  " + m)
    if unused:
        print(f"UNUSED {len(unused)}:")
        for u in unused:
            print("  " + u)
    if missing:
        sys.exit(1)
    open(out_path, "w", encoding="utf-8").write("\n".join(out))
    print(f"wrote {out_path} ({len(out)} lines)")


def blank(line, en_line=None):
    for a in TEXT_ATTRS:
        line = re.sub(rf'{a}="[^"]*"', f'{a}="§"', line)
    # time: blank only when the EN original is a word label
    ref = en_line if en_line is not None else line
    m = re.search(r'time="([^"]*)"', ref)
    if m and not NUMERIC_TIME.match(m.group(1)):
        line = re.sub(r'time="[^"]*"', 'time="§"', line)
    return line


def parity(en_path, out_path):
    en = open(en_path, encoding="utf-8").read().split("\n")
    tg = open(out_path, encoding="utf-8").read().split("\n")
    if len(en) != len(tg):
        print(f"LINE COUNT DIFFERS en={len(en)} target={len(tg)}")
        return 1
    bad = 0
    for i, (a, b) in enumerate(zip(en, tg), 1):
        if blank(a, a) != blank(b, a):
            bad += 1
            if bad <= 20:
                print(f"line {i}:\n  EN: {a.strip()[:130]}\n  TG: {b.strip()[:130]}")
    print(f"parity: {len(en) - bad}/{len(en)} structural lines identical, {bad} differ")
    return 1 if bad else 0


def text_of(line):
    return get_attr(line, "text") or get_attr(line, "caption") or ""


def lengths(en_path, out_path):
    en = open(en_path, encoding="utf-8").read().split("\n")
    tg = open(out_path, encoding="utf-8").read().split("\n")
    rows = []
    for a, b in zip(en, tg):
        ea, tb = text_of(a), text_of(b)
        if ea and tb and len(ea) >= 12:
            rows.append((len(tb) / len(ea), a.strip()[:70], ea[:50], tb[:50]))
    rows.sort(reverse=True)
    over = [r for r in rows if r[0] > 1.20]
    print(f"{len(over)} lines >1.20x (of {len(rows)} measured):")
    for r in over[:25]:
        print(f"  {r[0]:.2f}x  EN {r[2]!r}\n        TG {r[3]!r}")
    return 0


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "apply":
        apply(sys.argv[2], sys.argv[3], sys.argv[4])
    elif cmd == "parity":
        sys.exit(parity(sys.argv[2], sys.argv[3]))
    elif cmd == "lengths":
        sys.exit(lengths(sys.argv[2], sys.argv[3]))
