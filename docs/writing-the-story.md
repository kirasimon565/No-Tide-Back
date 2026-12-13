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

## What I add, and what I will ask about

Added without asking: ids, timestamps, `@ui open`, typing indicators, presence,
the room for a spoken line that has to become a voice note, and file references
for anything in brackets (a new asset is created as a named placeholder so the
build fails loudly if it never arrives).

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

## The part that stays yours

Two of the six fixes in 1.0.10 came from someone *reading* the story, not from a
tool: Abigail promising to stay on the path before Kathy had told her why, and a
character being handed a phone that belonged to her friend. Formatting cannot
find those; a reader can. Whoever reads it last is doing the most valuable pass
in the process, and that is not a step to delegate to the formatter.
