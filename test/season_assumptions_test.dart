import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/ui/widgets/episode_stinger.dart';

/// The assumptions that only hold while one episode exists.
///
/// Episode 2 is written by copying Episode 1's shape, and every one of these
/// breaks silently — no crash, no warning, just an episode that cannot open, a
/// jump that lands in the wrong chapter, or a save labelled with the wrong part.
/// Each test here fails the day the first Episode 2 file is appended in a way
/// that violates it, which is the only warning anyone will get.
void main() {
  group('the installed season', () {
    test('every declared script is on disk, and nothing on disk is undeclared',
        () {
      // Both directions. An undeclared file is dead content; a declared file that
      // is missing breaks the parse for the entire season, not just one part.
      final List<String> onDisk = <String>[
        for (final FileSystemEntity entity
            in Directory('assets/scripts').listSync())
          if (entity is File && entity.path.endsWith('.ntb')) entity.path,
      ]..sort();
      // Locale files are declared in localizedEpisodeScripts and are
      // structural twins of the EN canonicals (parity-gated in CI), so they
      // belong to the declared set, not to "undeclared dead content".
      final List<String> declared = <String>[
        ...AppConfig.allScripts,
        for (final Map<int, List<String>> byEpisode
            in AppConfig.localizedEpisodeScripts.values)
          for (final List<String> files in byEpisode.values) ...files,
      ]..sort();
      expect(declared, equals(onDisk),
          reason: 'AppConfig.episodeScripts and assets/scripts disagree');
      // A locale set must cover exactly the EN parts of its episode: a part
      // missing from the declaration would silently fall back to EN.
      for (final MapEntry<String, Map<int, List<String>>> entry
          in AppConfig.localizedEpisodeScripts.entries) {
        for (final MapEntry<int, List<String>> episode
            in entry.value.entries) {
          expect(AppConfig.episodeScripts[episode.key],
              hasLength(episode.value.length),
              reason:
                  '${entry.key} episode ${episode.key} must localize the same parts as EN');
        }
      }
    });

    test('part numbers are global and contiguous from 1', () {
      // The save pointer, the script's own `@set current_part` and the "Ep 1 •
      // Part 3" label all assume this numbering. A gap would make a save point at
      // the wrong part.
      final int total = AppConfig.allScripts.length;
      expect(AppConfig.episodeStartPart(1), 1);
      for (int part = 1; part <= total; part++) {
        final int episode = AppConfig.episodeForPart(part);
        expect(AppConfig.episodeScripts.containsKey(episode), isTrue,
            reason: 'part $part resolves to an uninstalled episode $episode');
      }
      // The file at each global part number is the one the episode declares.
      for (final MapEntry<int, List<String>> entry
          in AppConfig.episodeScripts.entries) {
        final int start = AppConfig.episodeStartPart(entry.key);
        expect(AppConfig.allScripts[start - 1], entry.value.first);
        expect(AppConfig.episodeForPart(start), entry.key);
        expect(AppConfig.episodeForPart(start + entry.value.length - 1),
            entry.key);
      }
    });

    test('the first part of the next episode follows the last part', () {
      // This is the number `_handOffPart` resumes at. If it overlapped Episode 1,
      // a finished player would be handed to a part they already played.
      final int next = AppConfig.currentEpisode + 1;
      final int end = AppConfig.episodeStartPart(AppConfig.currentEpisode) +
          AppConfig.episodeScripts[AppConfig.currentEpisode]!.length -
          1;
      expect(AppConfig.episodeStartPart(next), end + 1,
          reason: 'episode $next must start after part $end');
    });

    test('the newest installed episode is derived, not declared separately', () {
      // Installing an episode is one edit. When this was a constant beside the file
      // list, a build could ship the scripts while every screen still said Episode
      // 1 was the newest thing that exists.
      expect(AppConfig.currentEpisode, AppConfig.episodeScripts.keys.last);
      expect(AppConfig.isInstalled(AppConfig.currentEpisode), isTrue);
      expect(AppConfig.isInstalled(AppConfig.currentEpisode + 1), isFalse,
          reason: 'a chapter with no scripts must not count as installed');
      expect(AppConfig.hasNextEpisode,
          AppConfig.episodeScripts.containsKey(AppConfig.currentEpisode + 1));
    });

    test('every installed episode has a title and a clear achievement', () {
      // The waiting screen and the end stinger both name the cleared episode from
      // this table; an installed episode with no achievement id would show an
      // "Episode Complete" toast for something the save does not contain.
      for (final int episode in AppConfig.episodeScripts.keys) {
        final EpisodeInfo info = AppConfig.episode(episode);
        expect(info.number, episode);
        expect(info.title, isNotEmpty);
        expect(info.achievementId, isNotNull,
            reason: 'episode $episode has no achievement id');
      }
    });

    test('every installed episode has waiting-screen content', () {
      // Screen 9 prints the time and the character cards of the episode that just
      // ended. Both were Episode 1 constants, so the screen after Episode 2 would
      // have said 01:03 AM and locked three people in Suite A-2 again.
      for (final int episode in AppConfig.episodeScripts.keys) {
        expect(EpisodeWaitConfig.lastKnownTimeByEpisode, contains(episode),
            reason: 'episode $episode has no last known time');
        expect(EpisodeWaitConfig.statusByEpisode, contains(episode),
            reason: 'episode $episode has no character cards');
        expect(EpisodeWaitConfig.statusFor(episode), isNotEmpty,
            reason: 'episode $episode shows an empty card list');
        expect(EpisodeWaitConfig.lastKnownTimeFor(episode), isNotEmpty);
      }
    });
  });

  group('where CONTINUE sends the player', () {
    test('an ending with a chapter installed is not the end of the season', () {
      // This decision used to be "the save's episode is the newest one and the
      // achievement is unlocked", which is true for a player who has just been
      // handed to Episode 2 by the hand-off — so they were sent to the waiting
      // screen and told to wait for the chapter they were standing in. REPLAY was
      // the only way back into it.
      expect(
        AppConfig.isEndOfInstalledSeason(
          episodeNumber: AppConfig.currentEpisode,
          episodeComplete: true,
        ),
        !AppConfig.hasNextEpisode,
      );
    });

    test('an earlier episode is never the end of the season', () {
      expect(
        AppConfig.isEndOfInstalledSeason(episodeNumber: 1, episodeComplete: true),
        AppConfig.currentEpisode == 1 && !AppConfig.hasNextEpisode,
      );
      // A save with no episode recorded cannot be the finale either.
      expect(
        AppConfig.isEndOfInstalledSeason(
            episodeNumber: null, episodeComplete: true),
        isFalse,
      );
      // And an unfinished run is never the end, whatever the flags say.
      expect(
        AppConfig.isEndOfInstalledSeason(
          episodeNumber: AppConfig.currentEpisode,
          episodeComplete: false,
        ),
        isFalse,
      );
    });
  });

  group('the copy that points forward', () {
    test('the stinger names the chapter that comes after the installed one', () {
      // Hardcoded, this said "EPISODE 2: SIDE EFFECTS" forever, so the stinger for
      // Episode 2 would have promised the player Episode 2 — the chapter they had
      // just finished.
      final List<String> cards =
          defaultStingerCards.map((StingerCard c) => c.text).toList();
      final EpisodeInfo? next = AppConfig.nextEpisode;
      expect(cards.join(' '), contains(next == null
          ? 'end of the season'
          : 'EPISODE ${next.number}'.toUpperCase()));
      expect(cards.join(' '), isNot(contains('EPISODE 1')));
    });

    test('the forward copy never offers an episode twice', () {
      // The next-episode helpers all read the same table; disagreement between them
      // is how a screen ends up naming one chapter and the card another.
      final EpisodeInfo? next = AppConfig.nextEpisode;
      if (next == null) {
        expect(AppConfig.nextEpisodeTitle, 'SEASON FINALE');
        return;
      }
      expect(AppConfig.nextEpisodeTitle, contains('Episode ${next.number}'));
      expect(next.number, greaterThan(AppConfig.currentEpisode));
      expect(AppConfig.isInstalled(next.number), isFalse,
          reason: 'the next episode is the one not yet installed');
    });
  });

  group('scene labels', () {
    test('no label is declared twice across the whole season', () {
      // `parseEpisode` keys one map for every file. A repeat is silently dropped,
      // so `:: ep1_start` copied into Episode 2 would send every `@goto` there
      // back into Episode 1 — and nothing else in the pipeline would notice.
      final RegExp label = RegExp(r'^::\s*(\S+)', multiLine: true);
      final Map<String, String> seen = <String, String>{};
      final List<String> duplicates = <String>[];
      for (final String script in AppConfig.allScripts) {
        for (final RegExpMatch match
            in label.allMatches(File(script).readAsStringSync())) {
          final String name = match.group(1)!;
          if (seen.containsKey(name)) {
            duplicates.add('$name in ${seen[name]} and $script');
          } else {
            seen[name] = script;
          }
        }
      }
      expect(duplicates, isEmpty,
          reason: 'a repeated scene label silently wins the first declaration:\n'
              '${duplicates.join('\n')}');
    });

    test('every episode 2 label is prefixed, so it cannot collide', () {
      // The convention, enforced rather than described: prefixing is the only
      // thing that keeps two episodes' labels from overlapping.
      for (final MapEntry<int, List<String>> entry
          in AppConfig.episodeScripts.entries) {
        if (entry.key == 1) continue;
        final RegExp label = RegExp(r'^::\s*(\S+)', multiLine: true);
        for (final String script in entry.value) {
          for (final RegExpMatch match
              in label.allMatches(File(script).readAsStringSync())) {
            expect(match.group(1), startsWith('ep${entry.key}_'),
                reason: 'a scene in $script is not namespaced');
          }
        }
      }
    });
  });

  group('the player episode is not the newest installed one', () {
    test('the season table resolves the episode that owns a part', () {
      // `AppConfig.currentEpisode` answers "what is the newest chapter", which is
      // the wrong question for filing an exhibit. This is the right one.
      expect(AppConfig.episodeForPart(1), 1);
      expect(AppConfig.episodeForPart(AppConfig.allScripts.length), isPositive);
    });

    test('content from a later episode cannot be filed as episode 1', () {
      final int lastPart = AppConfig.allScripts.length;
      final int owner = AppConfig.episodeForPart(lastPart);
      expect(owner, AppConfig.episodeScripts.keys.last,
          reason: 'the last installed part belongs to the last episode');
    });
  });

  group('the program knows which episode a part belongs to', () {
    test('partForIndex and the episode table agree', () {
      // `_handOffPart` asks the program which episode just ended. Both sides read
      // the same table, so this is a guard against the wiring, not the numbers.
      final NtbProgram program = NtbProgram(
        instructions: <NtbNode>[
          NtbNode(
            name: 'message',
            params: const <String, String>{},
            freeArgs: '',
            children: const <NtbNode>[],
            lineNumber: 1,
            partNumber: 1,
          ),
          NtbNode(
            name: 'end_scene',
            params: const <String, String>{},
            freeArgs: '',
            children: const <NtbNode>[],
            lineNumber: 2,
            partNumber: 4,
          ),
        ],
        sceneIndex: <String, int>{},
        partStartIndex: <int, int>{1: 0, 4: 1},
      );
      expect(program.partForIndex(1), 4);
      expect(program.episodeOfPart(4), AppConfig.episodeForPart(4));
    });
  });
}
