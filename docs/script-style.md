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

## Choice text is dialogue, not a description of dialogue

A `@reply` (and a `@choice_locked`) is **the message the player sends**. Not a
summary of it, not a direction, not a label. If the player would not type it into
the chat, it does not go in the button.

The failure mode reads like a film script:

| Wrong | Why | Right |
| --- | --- | --- |
| *hold back on the money for now. tell them Kathy is checking Sub-Level B* | third-person instructions to the player | *nothing yet. Kathy's clearing Sub-Level B. everyone stay quiet* |
| *tell them about the $85,000 payment record…* | narrates the act of telling | *Bea. there's an $85,000 B.H. payment to Jess. three days ago* |
| *[PREMIUM - 15 Coins] Ask Abigail to snap sneaky pics…* | store chrome and a third-person verb | *get me pictures of everyone on deck. right now, before they notice* |
| *[Launch Hacking Tool] Fix Video Frame #01.* | names the UI widget | *I can fix this. opening my tools now* |

Three separate rules are being broken by those:

1. **No third-person address.** *tell them*, *ask her*, *warn him* are directions
   to the player. The player *is* the speaker, so write what they say.
2. **No engine or store chrome in the line.** Prices, coin costs and "launch
   tool" belong in the drawer's own decoration — the code already renders a cost
   badge for a locked option. Putting them in the text shows the machinery.
3. **No spoilers.** A choice may only reference what the player has been told. A
   button that names a figure the scene has not revealed yet leaks it in advance.

## Checking choices

```sh
python3 - <<'PY'
import glob, re
verbs = ("tell|ask|say|hold|keep|let|make|warn|remind|convince|explain|skip|avoid|"
         "congratulate|thank|apologize|admit|lie|pretend|mention|drop")
pat = re.compile(rf'@(?:reply|choice_locked)[^\n]*text="(?:{verbs})\b', re.I)
for f in sorted(glob.glob('assets/scripts/*.ntb')):
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        if pat.search(line):
            print(f"{f}:{i}  {line.strip()[:110]}")
PY
```

A hit is not automatically wrong — *"stay behind the crates, spy"* is a verb but
it is also plainly something a person would type. Read every hit and ask: **would
the player send this exact sentence to the group?**

## Branch convergence: the shared scene has to know which branch it got

When two `@reply` options `@goto` the same label, everything after that label runs
for **both** players. If any of it answers the option's question, the other option
is answering a question nobody asked.

Part 1's `c002` did exactly that: "did any of you read the NDA?" and "don't forget
the little people" both jumped to `ep1_nda_talk`, which opened with Beatrice's
"I read every clause" — so the player who made a joke got a reply to a question
they never sent.

Set a flag in each branch, read it in the shared scene:

```
:: c002_r1
@set nda_discussed = false
@goto ep1_nda_talk

:: c002_r2
@set nda_discussed = true
@goto ep1_nda_talk

:: ep1_nda_talk
@if nda_discussed == true
  @message ... text="I read every clause, {player_name}."
@else
  @message ... text="For the record, I read every clause of that NDA."
@endif
```

Two rules that keep this safe:

* **Gate the line, not the choice.** Leave `@choice` outside the `@if`. A choice
  inside a conditional body is only *reached* on one branch, and the interpreter's
  ask-once guard counts a node it reached — a loop back through the other branch
  then faults with "reached twice without advancing".
* **Write a different line, not just a deleted one.** "For the record, I read every
  clause" does the same world-building as the answer and costs nothing; a hole in
  the conversation is more noticeable than a slightly different sentence.

`test/choice_branch_consistency_test.dart` walks both branches of `c002` and fails
if either one gets the other's dialogue.

## Who can hear what

A group chat contains everyone in it. A character may not say something about a
member *in that member's presence* that they would only say behind their back.

Maya's "she's hiding something. I've known her too long" was sent to Sector Four /
Island Group — with Jessica in it. Nobody does that to a friend of fifteen years,
and it made her look two-faced rather than frightened.

The fix is the split that real people make:

* **the group gets a question**, addressed to the person: *"Jess? are you hiding
  something? I've known you too long for this"*
* **the suspicion goes to a DM**, later, once the person is offline and the fear has
  somewhere to go — and with a request not to repeat it.

Before writing a line about someone, ask **who is in the room**.

## An exhibit has to say how the player got it

The vault is a record of what the player *learned*, and a second playthrough down
a different branch must not read as though it were told everything the first
branch was told.

Two rules:

1. **Gate it.** `@add_evidence` goes inside the `@if` for the branch that actually
   earns it, never at scene level for everyone. A clue filed unconditionally is a
   clue the player may never have heard of.
2. **Name the route.** `learned="..."` prints under the description in the vault
   as a line in the player's own voice — *"Chloe found it because you told her to
   look and then told her to stop."* Without it, a path that learned something
   second-hand looks identical to a path that was told outright, and the notebook
   reads as though it knows more than the player does.

```sh
python3 - <<'PY'
import glob
for f in sorted(glob.glob('assets/scripts/*.ntb')):
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        if line.strip().startswith('@add_evidence'):
            gated = line.startswith(' ')
            print(f"{f}:{i} {'gated' if gated else 'SCENE-LEVEL'}  {line.strip()[:70]}")
PY
```

A `SCENE-LEVEL` hit is only acceptable when the whole scene is one path, and the
line should still carry `learned=`.

## Presence: going offline is a beat, not a status dot

`@offline character="jessica"` now also drops *"Jessica went offline."* into the
group thread as a grey centred system line. The avatar's presence dot was the only
signal before, and nobody reading a conversation looks at a dot.

* **`@online` announces nothing.** It clears the dark flag so the *next* departure
  can speak, and that is all. Scripts pair it with every `@offline` (61 against
  23), so announcing returns would double the banners — and "Jessica is back
  online." spoils the reveal before she types a word.
* One banner per departure, so a replayed beat cannot stack two.
* The banner is a `system` message and nothing else — no unread badge, no inbox
  preview rewrite. It is a footnote.
