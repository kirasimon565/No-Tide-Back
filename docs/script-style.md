# Script style — writing for a phone screen

The story is told entirely in chat. Nobody sees anybody. Every line is typed by
someone holding a phone, and the player reads it later. That constraint is not
decoration: it decides what a character can possibly know and say.

## The rule

A character may describe their own body, their own surroundings and their own
actions. A character may not direct attention with the senses their reader does
not share with them.

| Do not write | Write instead | Why |
| --- | --- | --- |
| *Abi. look at me* | *Abi. listen to me* | there is no eye line across a chat |
| *don't look at me like that* | *don't give me that look* | the look is inferred from tone, not seen |
| *she nodded at me* | *she said yes* / *she sent a thumbs up* | a nod is not transmitted |
| *wave at me* | *wave, so I know you saw this* | the instruction needs a channel |
| *look me in the eye* | *say it plainly* | no eyes, no contact |

## What stays

Physical description is fine when a character describes **what they saw**,
because they are reporting an event rather than asking the reader to witness it:

> *it looked at me. I swear it looked straight into my lens*

Abigail narrating the creature through her camera, from a distance, over text.
That is exactly the kind of line this format does well — the reader is told about
a look, not asked to return one.

Kai's *"They didn't even look at me."* likewise describes other people in the
room with him. Real glances at real people, reported. Not the bug.

The distinction is **direction of address**:

* addressing the reader with a visual demand → *look at me* ✗
* reporting a visual event to the reader → *it looked at me* ✓

## Checking a script

```sh
python3 - <<'PY'
import glob, re
pat = re.compile(r"(look at me|look at you|in the eye|eye contact|"
                 r"wave(s|d)? at me|nod(s|ded)? at me|glanc(e|ed) at me)", re.I)
for f in sorted(glob.glob('assets/scripts/*.ntb')):
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        if pat.search(line):
            print(f"{f}:{i}  {line.strip()[:120]}")
PY
```

Read every hit against the table above. A line is wrong only when it asks the
reader to see something.

## Choices matter most

A `@reply text=` is the player's own voice, so a physical demand there is doubly
wrong: the player never chose to say something impossible. `Abi. look at me` was
a `@reply`; it is now `Abi. listen to me`.
