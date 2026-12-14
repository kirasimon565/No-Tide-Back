# Writing the story — the plain-text handoff

The story is written in plain prose. Turning it into a `.ntb` script is a
formatting job, and formatting is what the engine side is for.

You do not need to write `@message`, ids, `@environment`, timestamps, file
names, flags or scene labels. None of that is storytelling, and all of it can be
derived from the prose. Write the story; the tags are added around it.

## The format

Loose prose works. This shape costs fewer round trips, because it answers the
questions the formatter would otherwise have to stop and ask.

```
EPISODE 2 — PART 1

SCENE 1 · 11:40 PM · the north courtyard, Kai's boat still anchored
group: kai, abigail, maya, beatrice

[the gate, padlock cut and hanging]
kai: "Gate's open. I didn't do it."
abigail: "don't touch it. please."
maya: "why would someone cut a padlock on their own island"
kai: "that's what I'm asking."

CHOICE
1. "then who did?"
   → kai: "no idea. but somebody wanted us out here."
2. "get back to the boat. now."
   → kai: "you're not my captain."

SCENE 2 · 11:52 PM · DM with Beatrice
beatrice: "I can't hear Maya anymore."
```

## The five things to include

1. **A time per scene.** `11:40 PM`, not "late". The clock is measured between
   these now (see `docs/adding-an-episode.md` §5b), so a missing time is a scene
   whose bubbles drift.
2. **Where it happens, and who is in it.** `group:` for the island chat, `DM with
   Kai` for a private one. This decides which thread the bubbles land in, and a
   choice asked in the wrong thread is the bug we spent an afternoon on.
3. **Speaker names spelled as the app spells them** — `kai`, `abigail`,
   `beatrice`, `maya`, `kathy`, `jessica`. Lowercase is fine, a typo is not: an
   unknown name is a character the inbox cannot show.
4. **Quoted lines are dialogue, exactly as typed.** Not "she says she's scared" —
   what she types. Everything else is a stage direction in `[square brackets]`
   and becomes a photo, an audio file or a beat, not a bubble.
5. **Choices as a numbered list with their branches under them.** A branch that
   rejoins gets noted; a branch that changes a later scene says so.

Every instruction, with a real example from this build: **`docs/script-reference.md`**.
The one to know before anything else is `@thought` — the player's own mind, in the
thread they are reading. Nobody replies to it and nobody sees it.

## Media: you mark the moment, the name follows

You do not name files. Files are named by prefix, and the prefix decides the
folder the app loads them from, so a name is a contract rather than a choice.
Writing one by hand is how three exhibits ended up as WebP files called `.jpg`.

In the prose, mark the moment and describe the thing:

```
[photo: the padlock on the north gate, cut through, still hanging]
[voice note from abigail, 6s: the man outside her door, muffled]
[clip, 4s: the corridor camera, empty]
[multimedia pack: the tides sheet from Kai's chart table]
```

Each of those becomes one line in a script, named to the table below. The
bracketed description becomes the `caption=`, which is what the player sees
before opening the file — so write it as the character would send it.

| Prefix / extension | Ends up in | Use for |
| --- | --- | --- |
| `img_*` | `assets/images/evidence/` | a photo sent in a chat, or an exhibit |
| `casefile_*` | `assets/images/casefile/` | an exhibit that carries its own photograph |
| `doc_*` | `assets/images/documents/` | a document, page or form |
| `avatar_*` | `assets/images/characters/` | a character portrait |
| `aud_*` | `assets/audio/voice/` | a voice note, sent in the chat |
| `bgm_*` | `assets/audio/bgm/` | background music |
| `*.mp3` / `*.wav` without `aud_` | `assets/audio/sfx/` | a door, a scream, a phone buzz |
| `vid_*.mp4` | `assets/video/` | a clip |

Names are lowercase, ASCII, underscored, and unique across the whole build. Two
files may not share a name even in different folders, because the scripts name
files without a path.

`[multimedia pack: ...]` means the find sits behind the paid pack: the script
gets its `@package_notice` and the free sample path stays separate. Mark it in
the prose and it is handled; leave it out and the find is simply free.

### Before you commit artwork

```sh
python3 tool/story_media.py request episode_02   # what this episode still needs
python3 tool/story_media.py check                # are the files what they claim
```

`request` prints each file's name, where it belongs and the caption that
describes it — that is the brief to generate or record from. `check` reads the
bytes: a `.jpg` that is really WebP renders in a browser and fails silently on a
phone, and it caught a shipped audio file that was an MP3 wearing an `.ogg` name.

## What I add, and what I will ask about

Added without asking: ids, timestamps, `@ui open`, typing indicators, presence,
the room for a spoken line that has to become a voice note, and the file name for
anything in brackets, chosen from the table above.

Asked about, never invented: **a branch that changes the ending**, a character
knowing something they were not told on screen, and a new place or person who has
not been established.

## What I check before handing it back

Everything in `docs/script-style.md`, run over the result rather than the intent:

- no line that asks the reader to see something across a chat (*look at me*)
- choice text is only the message sent, never a description of the action
- a converged branch never delivers the other branch's answer
- nobody voices suspicion of someone present in that chat
- an exhibit says how the player got it
- every scene has a time, and every time is later than the one before it
- the timestamps of a scene stay inside that scene's own hours

Then `flutter analyze` and the full suite, which will not go green if the script
references a file that does not exist or a scene label twice.

## Acknowledgements: the answer is a receipt

An acknowledgement is a character noticing what the player did. Two rules keep
them from becoming decoration.

**1. The reply has to prove the game heard the choice, not just that someone
disagrees.** Compare:

```
1. "I told you she was lying."
   → beatrice: "you did. I didn't want to hear it."        <- heard the choice
   → beatrice: "that's not helpful right now."             <- heard nothing
```

The second reply would be identical if the player had said the opposite. Write
the reply so that swapping the choice breaks the line.

**2. A choice that changes nothing is still a choice, if it is answered.** Some
answers do not move the plot: reassurance that is refused, a joke that lands
wrong, a kindness nobody mentions again. That is a beat, not a promise — it pays
off inside the scene, in how the next line is phrased. What it must *not* do is
carry a `@set` that nothing reads; that is the version of the same beat that lies
to the player.

So the marker in prose is not "this matters". It is one of:

```
[kindness: she does not take it]        <- answered in the scene, no flag
[she remembers this: trust_kai +1]      <- a number the dossier will show
[later: she went down warned]           <- a hook, read in a later episode
```

### If you do want a flag

- **`trust_<character>`** is the only per-character number that surfaces: the cast
  dossier shows it. Use it when the acknowledgement is about someone's opinion of
  the player.
- **[later: ...]** becomes `@comment HOOK: <flag> -> episode_02` next to the
  `@set`. That comment is what tells the audit a hook from a forgotten choice.
- **Anything else** must be read by an `@if` in a script, or it does not exist.

```sh
python3 tool/flag_audit.py            # what each flag was written for and who reads it
python3 tool/flag_audit.py --strict    # exit 1 on a flag nobody reads
```

CI runs it in strict mode. Two flags are currently dead — `suspicion` and
`stress`, written by nine choices across episode 1 and read by nothing — and they
are listed in the build notes rather than quietly removed, because removing them
means deciding what those nine choices were *for*.

## The part that stays yours

Two of the six fixes in 1.0.10 came from someone *reading* the story, not from a
tool: Abigail promising to stay on the path before Kathy had told her why, and a
character being handed a phone that belonged to her friend. Formatting cannot
find those; a reader can. Whoever reads it last is doing the most valuable pass
in the process, and that is not a step to delegate to the formatter.
