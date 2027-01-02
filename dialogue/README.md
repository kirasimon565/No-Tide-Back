# Plain dialogue files — Episodes 1 & 2

These 8 `.txt` files are a readable view of the game's scripts
(`assets/scripts/episode_*.ntb`), stripped of everything except the words.
Edit the words here; I merge your edits back into the real scripts and
handle all the plumbing (ids, DE/FR mirroring, parity checks).

## How to edit

- Change the words **after `Speaker:`** on normal lines.
- Change the words **after `>`** on choice reply lines.
- One line = one message. Don't join two lines together or split one line
  into two.
- You do **not** need to touch anything in `[brackets]` — those are
  plumbing ids. Leave them exactly as they are.
- `:: scene_name` lines are section markers — leave them alone.
- `(set ...; goto ...)` notes after a choice reply are plumbing — leave
  them alone. Same for `[if ...]` and `[locked ...]` tags on choice lines.
- `System: ...` lines are editable too, same as normal lines.

## Lines you can read but shouldn't edit

- Lines starting with `!` — scene context (what's happening on screen).
- Lines starting with `~` — reactions, evidence pickups, audio files.
  Pure context for reading along.

If you want a caption or a reaction changed, tell me in chat which line
and what it should say — I'll do it.

## Adding, deleting, or moving lines

Don't do it inside these files — just tell me in chat, e.g.:

- "after Maya's third line in Ep1 Part 1, add Abigail saying: ___"
- "delete the line where Beatrice says ___"
- "move the exchange about ___ before the ___ choice"

I'll assign any new ids, wire up the choices, and mirror DE/FR.

## After you finish a part

Tell me "Ep1 Part 1 is done" (or however far you got) and I'll:

1. Merge your wording into the EN `.ntb` files by id (nothing else changes).
2. Mirror the same edits into DE and FR.
3. Run the parity checker so all three languages stay in lockstep.
4. Show you a short diff summary so you can spot anything unexpected.

You never need to look at the `.ntb` files or the ids. That's my job.

## Notes

- These `.txt` files are generated from the EN scripts. If the scripts
  change, regenerate them rather than editing both places.
- One source line (`ep2_p1_m164_r1` in Ep2 Part 1) has no `sender=` in
  the `.ntb` and uses `chat="maya"` instead — it shows as Maya here.
  Harmless, nothing to do.
