# Script reference — every instruction, with an example

The complete list of things a `.ntb` script can say, one worked example each. Written
to be read while writing, not after.

A script is a list of lines. A line starting with `@` is an instruction. A line
starting with `::` starts a labelled scene that `@goto` can jump to. Anything after
`@comment` is ignored by the parser and exists for whoever reads the script next.

**Nothing here is required to write the story.** `docs/writing-the-story.md` is the
prose handoff; this file is what the prose turns into.

---

## Player thoughts — the thing to use most

`@thought` is the player's own mind, in the thread they are currently reading. It is
not a message: nobody replies to it, nobody sees it, no typing indicator, and it
lands instantly. It is the only voice the player has that is not a choice.

```ntb
@thought text="Breathe. I can fix four seconds."
@thought text="If I screw this up, Abi will think she imagined it. I can't let that happen."
```

### What it is for

| Use it for | Example |
| --- | --- |
| What the player noticed but cannot ask yet | *"Maya's turned away from the group in this one. Not looking at her phone. At something else."* |
| The arithmetic they are doing | *"Four seconds. That's all she got, and their jammer scrambled every one of them."* |
| Fear, before it becomes a line to someone | *"Come on. Come on. Just give me one clear frame."* |
| Confirming what a picture showed | *"She wasn't exaggerating. That's a person strapped to a gurney."* |

### What it is not for

- **Do not let it decide for the player.** *"I should go outside"* steals the choice.
  Say what they noticed, then offer the options as `@reply`.
- **Do not have it know more than the player does.** A thought cannot reveal what
  Jessica said in a chat the player has not opened.
- **Do not use it to explain the plot to the player.** If the player has to be told
  what just happened, the scene did not say it clearly enough.

### Where it goes

It lands in whatever thread is open at that line. Put it after the line it is a
reaction to:

```ntb
@message id="m053_5" chat="group_island" sender="kathy" text="The soil by the runoff ditch is off limits."
@thought text="Off limits to who. She said that like she already knew."
```

To place one in a specific thread, name it — useful when the player is reading the
group but thinking about a DM:

```ntb
@thought chat="dm_kai" text="He's not going to say it in the group."
```

`@thought wait="2"` holds the beat before the next line instead of printing instantly.

### Floating thoughts (Episode 2)

`@thought floating="true"` never enters a thread. It renders centred over
whatever screen the player is on — Home, Notes, the inbox — fading in over
1.5 seconds, holding for 3, fading out over 1.5. Use it for the lines that
belong to no conversation: the island's weather in the player's head, the
thing they notice while staring at the wallpaper.

```ntb
@thought floating="true" text="the tide is coming in and nobody is saying so"
```

`wait="…"` sets the script pause after the line lands (default 2s) before
the next beat writes over it. The full 1.5/3/1.5 envelope belongs to the
overlay, so a second floating thought replaces the first cleanly.

---

## Messages

```ntb
@message id="m038_1" chat="group_island" sender="abigail" text="we made it"
```

- `id` — unique across the whole build. Two scripts may not reuse one.
- `chat` — the thread: `group_island`, `dm_kai`, `dm_abigail`, `dm_beatrice`,
  `dm_maya`, `dm_kathy`, `dm_jessica`, `dm_mom`.
- `sender` — lowercase character id.
- `text` — what they typed. `{player_name}` is replaced with the player's name.

```ntb
@message id="m137_16a" chat="group_island" sender="abigail" text="{player_name}. you were talking to her. when did she stop?"
```

### Typing, presence, time

```ntb
@typing character="abigail" duration="2"        # she is typing, 2 seconds
@online character="kathy"                       # she comes online
@offline character="maya"                       # and drops the banner "maya went offline."
```

`@typing` before every message is what makes the chat breathe. Two or three seconds
for a sentence, `1` for a fragment, `3` for a long alarming one — no more than that.

```ntb
@environment location="Home - Bedroom" time="07:42 AM" weather="Clear"
```

One per scene, at the top. The time matters: the story clock measures the gap
between scenes from it.

```ntb
@system_message chat="group_island" text="Kathy was added to the group"
```

The grey centred banner. Use for joins, adds, and the relay dropping. Put it
immediately before the thing it describes — a join notice at the top of a scene
announces someone who then says nothing for sixty lines.

```ntb
@notification chat="group_island" sender="Abigail" text="tell me you're awake. boat leaves in 20"
```

A phone notification while the player is in another thread.

```ntb
@react_message target="m003" sender="abigail" emoji="🙄"
```

- `target` — the id of an earlier message. Keep it nearby, not ten scenes away.

---

## Choices

```ntb
@choice id="ack_p4_c"
  @reply text="Abigail, put the phone down"
    @goto ep1_group_put_it_down
  @reply text="then who cut the padlock?"
    @set trust_kai +1
    @goto ep1_group_who_cut_it
```

- `@reply text=` is **only the message the player sends.** Never a description of an
  action — *"she just walked in"* is not something a player can say in a chat.
- Profile tokens such as `{player_name}` are expanded in the option and in the sent
  bubble.
- Indented lines under a reply are what that choice does: `@set`, `@goto`, a whole
  nested block of messages.
- Every `@goto` must name a `:: label` that exists.
- A choice with no visible options aborts the scene, by design, rather than guessing.

### A choice that costs coins

```ntb
@choice id="c024"
  @choice_locked id="c024_prem" cost="20" text="Kathy. before you go down there — they are hiding people in Sub-Level B"
    @set kathy_warned_ep1 = true
    @goto ep1_kathy_prem_dm
  @reply text="be careful down there, Kathy. bring Jessica back in one piece"
    @goto ep1_part4_climax
```

The free path is always present and always playable. `cost` is deducted, never
charged on top of a pack the player already owns.

---

## Scenes and jumps

```ntb
:: ep1_group_has_the_dm
```

A jump target. Labels are global across the season — duplicating one is a build error.

```ntb
@goto ep1_group_has_the_dm
@end_scene title="END OF EPISODE 1: THE CONTRACT" next_episode="episode_02_part_1.ntb"
```

```ntb
@if trust_kathy >= 4
  @message id="m090_1" chat="dm_kathy" sender="kathy" text="You've been straight with me. I'll return the favour."
@elseif trust_kathy >= 1
  @message id="m090_2" chat="dm_kathy" sender="kathy" text="I'll look into it."
@else
  @message id="m090_3" chat="dm_kathy" sender="kathy" text="Don't make me regret this."
@endif
```

Operators: `>= <= == != > <`, joined with `and` / `or` / `not`.

```ntb
@set trust_kai +1
@set trust_kai -2
@set kathy_warned_ep1 = true
```

**Every flag must be read by an `@if` somewhere, or be marked as a hook:**

```ntb
@comment HOOK: kathy_warned_ep1 -> episode_02, she went down warned instead of blind
@set kathy_warned_ep1 = true
```

`python3 tool/flag_audit.py` fails the build on a flag nothing reads. `trust_<name>`
is the one family the app itself shows, on the cast dossier.

---

## Media

```ntb
@image id="m054" chat="group_island" sender="abigail" file="img_abigail_red_flowers.jpg" caption="Red flowers tangled around a rusty fence."
@image id="sample_01" chat="dm_abigail" sender="abigail" file="img_abigail_exif_pack.jpg" caption="A free sample photo." sample="true"
@audio id="m166" chat="group_island" sender="abigail" file="aud_hallway_scream_01.mp3" duration="00:06" caption="Muffled audio: heavy pounding on wood, a man screaming."
@video id="vid_01" chat="group_island" sender="abigail" file="vid_abigail_corrupted_01.mp4" caption="The frame is distorted."
```

The `caption` is what the player reads before opening the file — write it in the
sender's voice. File names follow their prefix; the table is in
`docs/writing-the-story.md`. `sample="true"` files the image as a free sample
while still sending it as a normal chat bubble. `document="true"` is reserved for
a vault-only file note; it does not produce a bubble.

### An exhibit — a photo that files into the vault

```ntb
@add_evidence id="ev_bh_shell_history" title="Chloe's Corporate Registry Find" description="B.H. is tied to old defense guys and a hidden lawsuit about unlicensed human trials." image="casefile_chloe_registry_find.jpg" learned="Chloe found it because you told her to look and then told her to stop."
```

`learned` says **how the player came by it**, and it is shown in the vault. Without
it the exhibit has no provenance and reads as a reward for nothing. A sent `doc_`
image is filed automatically as a package note; when an explicit `@add_evidence`
files that same image as a story exhibit, set `evidence="false"` on the `@image`
bubble to avoid a second, separate file-note entry.

### The paid pack

```ntb
@package_notice part="1"
```

Marks where the free sample ends. Buyers never see it. It emits no line of its own —
do not write "package only" into anyone's mouth.

---

## Atmosphere

```ntb
@delay seconds="2"
@wait_input
@camera effect="shake" duration="1"
@vibration pattern="short"
@show_text text="NO TIDE BACK." duration="3"
@fade_in duration="2"
@fade_out duration="3"
@music file="bgm_ambient_dread.mp3" loop="true" volume="0.3"
@stop_music fade_out="1"
@sound file="notification_chime.mp3"
```

Bare `@music` / `@sound` names resolve by extension: `.mp3` and `.wav` land in
`assets/audio/sfx/` unless the name starts `bgm_` or `aud_`. Every example above is a
file that exists in this build today.

`@wait_input` stops until the player taps — for the moment before something they
cannot un-know.

---

## Puzzles

```ntb
@custom action="launch_hacking_tool" puzzle_id="ep1_vid_frame_01" difficulty="easy" target_file="vid_abigail_corrupted_01.mp4"
@network request="ping_sector_four_relay"
@database_lookup query="B.H. holdings"
```

Where the grid and the databases live. A puzzle that resolves must report its result
with `@set`, and something must read it — `@set hack_1_success = true` is read by a
later `@if` in episode 1, and that is the pattern to copy.

---

## The five mistakes this file exists to prevent

1. A `@reply` that describes an action instead of typing a message.
2. A `@system_message` at the top of a scene announcing someone who speaks later.
3. A `@set` nothing reads.
4. An `@image` whose `caption` explains the plot instead of showing it.
5. A `@thought` that decides for the player, or knows something they were not told.

---

## Episode 2 — presence, hallucination, the network dropping

Three new instructions. All additive: Episode 1 scripts do not contain them
and parse exactly as before.

### `@location` — where a person was last seen

Stamps a character's presence. The chat header reads
`Last seen: [location], [time]` when they go offline, and the dossier's
LAST SEEN data point prefers this over the static cast file.

```ntb
@location character="abigail" location="Sub-Level B" time="01:15 AM"
```

`place="…"` is accepted as an alias for `location=`. A character going
offline under an `@environment` gets stamped automatically with the
environment's location and time, so scripts that never say `@location`
still produce a last-seen line.

### `@hallucination` — their name and bubbles stop being trustworthy

For `duration` seconds (default 5): the character's name and bubble text
split red/blue, their avatar and the routed screen shake 2px every 0.1s,
a 15% static wash sits over everything, a faint 14kHz ring plays, and
notification chimes duck to 30% volume. Fire-and-forget — the script keeps
running; the effect clears itself.

```ntb
@hallucination character="abigail" duration="5"
```

Switching from the group thread into that character's DM while the effect
is active tears the screen (0.3s VHS tracking) before the thread loads.
Signal reads as lost for the duration.

### `@network` answers restore the signal

`@environment network="LOCKDOWN"` (and `JAM` / `TIMEOUT` / `NO SERVICE` /
`OFFLINE`) drops the bar to one muted-red "NO SERVICE". It stays there
until something truthful says otherwise: `@environment network="ONLINE"`
(or `RESTORED` / `CLEAR`), or any `@network response`. Writers: if a scene
jams the relay, the *next* scene must say the jam lifted — silence is a
permanent outage by design, not by accident.

### The Signal Tuner (Episode 2 puzzles)

`@custom launch_hacking_tool` with `difficulty="medium"` or `"hard"` opens
the dual-axis tuner: left stick frequency, right stick amplitude, phase
walked by nudging frequency. Hold a perfect match 3 continuous seconds to
win; three failed transmits lock the relay for 10 seconds. `difficulty=
"easy"` still opens the Episode 1 carrier grid, and outcomes reach the
script through the same `puzzle_result` variable as always.
