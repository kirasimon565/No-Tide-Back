# Adding an episode

Episode 1 is the only installed chapter. Everything below is what stood between the code
and a second one; the work is done, so this is the procedure rather than the to-do list.
Written down because the failure mode of every item here is **silent**: no crash, no
warning, just an episode that cannot open, a jump into the previous chapter, or a save
labelled with the wrong part.

Do not write Episode 2 before reading the last section.

## 1. Declare the files — one edit

`lib/core/constants/app_config.dart`, `episodeScripts`:

```dart
static const Map<int, List<String>> episodeScripts = <int, List<String>>{
  1: <String>[ ... four files ... ],
  2: <String>[
    'assets/scripts/episode_02_part_1.ntb',
    'assets/scripts/episode_02_part_2.ntb',
    'assets/scripts/episode_02_part_3.ntb',
    'assets/scripts/episode_02_part_4.ntb',
  ],
};
```

That is the whole installation. Everything else reads this table:

| what | how it reads the table |
| --- | --- |
| the parser's file list | `NtbParser.defaultEpisodeFiles` → `allScripts` |
| "the newest installed episode" | `AppConfig.currentEpisode` (derived) |
| part numbers | `episodeStartPart(2)` → **5** (global across the season) |
| which episode owns a part | `episodeForPart(5)` → `2` |
| "is anything after this?" | `hasInstalledAfter`, `hasNextEpisode` |
| the stinger's forward cards | `nextEpisode` |
| "finished the last installed episode" | `episode(currentEpisode).achievementId` |

`pubspec.yaml` lists `assets/scripts/` as a folder and `assets/media/…` likewise, so new
media needs no manifest edit.

**Do not** add a `currentEpisode` constant. It used to be one, and a build that shipped
the scripts while that number still said 1 announced Episode 1 as the newest chapter and
refused to call Episode 2 finished.

## 2. Name every scene `ep2_…`

One `sceneIndex` map is keyed for the whole season. A repeated label is **kept silently**
by the first declaration, so a copied `:: ep1_start` sends every `@goto` into Episode 1
from inside Episode 2. The parser now warns instead of dropping quietly,
`test/season_assumptions_test.dart` enumerates every label in every installed file, and a
second test requires the `ep2_` prefix on every label in a later episode. Prefixing is
the rule; the tests are just how it is enforced.

## 3. End Episode 1 with `@end_scene`

The last file of an episode must end on `@end_scene`. `resume()` treats a save whose
pointer sits on an `@end_scene` of an installed episode as *finished*, and hands it to
`episodeStartPart(next)`:

- the variables are carried — trust, flags, who knows what;
- `episode_complete` is reset, `current_part` is set to the new first part;
- the conversation is cleared (it belonged to the run that just ended);
- the save is rewritten with the new episode and part, then driven.

`next_episode="episode_02_part_1.ntb"` on that directive is only a label for the stinger;
it is not what starts Episode 2. The table is. A finished episode with **nothing**
installed leaves the pointer exactly on the ending so the next build picks the player up
— do not "helpfully" rewrite it.

## 4. Give the episode an achievement id

`AppConfig.season` already holds `EpisodeInfo(number: 2, title: 'Side Effects')` with no
`achievementId`. Add one and have the script unlock it at the end:

```dart
EpisodeInfo(
  number: 2,
  title: 'Side Effects',
  achievementId: 'ach_ep2_clear',
),
```

`ach_ep1_clear` stays in the table and stays honoured: saves written before the season
carried an achievement per episode must still count as having cleared Episode 1. The
waiting screen and the splash read the achievement of the **newest installed** episode,
so leaving this out means an Episode 2 player is never considered finished — which is the
same bug in the other direction.

## 5. Keep the numbering global

Episode 1 is parts 1–4, Episode 2 is parts 5–8. The save pointer, the script's own
`@set current_part`, the "Ep 1 • Part 3" label and the hand-off all assume it. Part
numbers are **not** derived from file position any more, precisely so that inserting a
file in front does not renumber every existing save.

## 5b. Give every scene a start time, and the episode a later one

Timestamps on bubbles are **measured from the script**, so the anchors are load-bearing.
Between two `@environment time=` lines the interpreter counts the messages that scene will
deliver and spreads the gap across them, clamped to between five seconds and four minutes
per message, and it never stamps a bubble at or past the next anchor. The next anchor may be
in the next file — a part's last scene is bounded by the following part's opening.

What that asks of the writer:

- **Every scene opens with a time.** A scene without one inherits the previous window and its
  timestamps drift towards the ceiling.
- **Anchors move forward**, always. `story_clock_test.dart` checks the whole installed
  episode: anchors in order, each within half a day of the last, and no scene's bubbles ever
  reaching the following anchor's time. Episode 2's first anchor must be later than Episode
  1's last.
- **A gap wider than its messages can carry is not an error**, it just means the scene closes
  early and the rest of the gap happens between scenes — which is what a scripted jump of
  three hours already says.
- **Do not expect two minutes a message.** A 107-message scene inside eighteen minutes reads
  as a minute apart and several bubbles share a stamped minute; that is deliberate.

Neither the anchors nor the bubble counts need a fixed number anywhere: change the scene and
the timestamps follow.

## 6. What the player sees

Installing a chapter changes nothing about how a *new* player meets it, and everything
about how an existing one does. Both paths are already wired, and both depend on the
season table rather than on numbers in the UI:

- **Finished the previous chapter before this one existed.** They have been sitting on
  the waiting screen. On the next launch they are told the chapter is here
  (`EpisodeArrivalScreen`), watch it assemble, and play. The "here" check compares the
  newest installed chapter with a device flag (`EpisodeArrival`), so it fires once and
  only for someone who was actually waiting.
- **Finished the previous chapter in this build.** The `@end_scene` hands off, the chapter
  assembles behind `EpisodeAssembleScreen`, and the run is parked until that screen hands
  it back — so the opening exchange is never delivered behind a screen the player is
  reading.
- **Installed today, both chapters present.** Told nothing. For them there is no news.
- **Part-way through an earlier chapter.** Told nothing. Dropping a new-chapter card over
  a run in progress would interrupt the story to advertise the sequel; they meet it by
  finishing.

The assembly screen is a real check, not a download. `EpisodeReadiness` walks the
chapter's scripts and verifies every asset they name is in the bundle, and reports what is
missing instead of opening a chapter that will break mid-scene. There is no asset server:
an episode arrives inside a Play update, which Play has already installed.

## 7. Run the tests

```bash
flutter test test/season_assumptions_test.dart   # the six silent failures
flutter test test/episode_handoff_test.dart      # the hand-off, on a two-episode fixture
flutter test test/episode_gate_test.dart         # the arrival path, same fixture
flutter test                                     # everything
```

`season_assumptions_test.dart` is written to fail the day the first Episode 2 file lands
in a way that violates any of the above: a declared file that is absent, a file on disk
that nothing declares, a duplicate scene label, an unprefixed Episode 2 label, a gap in
the part numbering, a missing achievement id, or forward-facing copy that names the wrong
chapter. `episode_gate_test.dart` covers the arrival path with a two-chapter fixture season,
including the soft-lock the chapter screen invites. Treat a failure in either as the bug
it is, not as a test to update.

## Writing Episode 2

Write it in plain prose; `docs/writing-the-story.md` is the handoff format, and
formatting it into `.ntb` is the engine side's job.

Nothing in this document is about the writing. The rules for the script itself — text-only
dialogue, choices that carry only the message they send, no character voicing suspicion of
someone present in that chat, grey centred lines for going offline, journal content gated
on the branch taken — are in `docs/script-style.md`. The point of doing this first was
that those rules assume an episode that can actually open.
