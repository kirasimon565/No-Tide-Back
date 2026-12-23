import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A player who finished an episode must open the next one, not the end card.
///
/// Reported gap: `@end_scene` had a `next_episode` attribute that only keyed the
/// stinger. The save pointer sat *on* the `@end_scene`, so CONTINUE resumed onto
/// the ending it had already read, forever, and REPLAY was the only way out of a
/// finished episode. This drives the real `resume()` against a season that has a
/// second episode installed, which is the only way to exercise the branch while
/// Episode 1 is the only file on disk.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  /// Four parts in Episode 1, two in Episode 2 — the real shape of the season, so
  /// Episode 2 starts at part 5 for the same reason the shipped one will.
  const Map<int, List<String>> fixtureSeason = <int, List<String>>{
    1: <String>[
      'fixture_e1_1.ntb',
      'fixture_e1_2.ntb',
      'fixture_e1_3.ntb',
      'fixture_e1_4.ntb',
    ],
    2: <String>['fixture_e2_1.ntb', 'fixture_e2_2.ntb'],
  };

  Map<String, String> fixtureFiles() => <String, String>{
        // Parks in part one. Without the pause the fixture runs straight through
        // into part two's scene label and the "resumed in place" case would be
        // asserting on a part the player had already walked out of.
        'fixture_e1_1.ntb': '''
:: ep1_open
@message chat="group_island" sender="abigail" text="episode one, part one"
@set sister_trust = 7
@set home_safe = true
@wait_input
''',
        'fixture_e1_2.ntb': '''
:: ep1_mid
@message chat="group_island" sender="abigail" text="episode one, part two"
''',
        'fixture_e1_3.ntb': '''
:: ep1_mid_late
@message chat="group_island" sender="abigail" text="episode one, part three"
''',
        // The last part of Episode 1 ends on the @end_scene the save parks on.
        'fixture_e1_4.ntb': '''
:: ep1_finish
@message chat="group_island" sender="abigail" text="episode one, part four"
@end_scene next_episode="fixture_e2_1.ntb"
''',
        'fixture_e2_1.ntb': '''
:: ep2_open
@message chat="group_island" sender="beatrice" text="episode two, part one"
@wait_input
''',
        'fixture_e2_2.ntb': '''
:: ep2_finish
@message chat="group_island" sender="beatrice" text="episode two, part two"
@end_scene
''',
      };

  Future<NtbProgram> parseFixture() {
    final Map<String, String> files = fixtureFiles();
    return NtbParser(assetLoader: (String path) async => files[path]!).parseEpisode(
      files: <String>[
        for (final List<String> scripts in fixtureSeason.values) ...scripts,
      ],
      episodeStartPart: AppConfig.startPartIn(fixtureSeason, 1),
    );
  }

  /// A notifier configured for [season], with any run it starts torn down when the
  /// test ends.
  ///
  /// The notifier drives its interpreter in the background, and the interpreter
  /// keeps delivering after a test's last expectation — the teardown in
  /// `resume_position_test` parks mid-run. That leaked interpreter goes on
  /// checkpointing into the shared store, so it would overwrite the save the next
  /// test in this file is about to assert on.
  GameStateNotifier bootNotifier(
    ProviderContainer container,
    Map<int, List<String>> season,
  ) {
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = season;
    // Hold a listener open: `gameStateProvider` is `autoDispose`, so an unwatched
    // notifier is freed and every later write is a no-op.
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() async {
      notifier.dismissChoice();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      keep.close();
      container.dispose();
    });
    return notifier;
  }

  test('a save parked on the final @end_scene opens the next episode', () async {
    final NtbProgram program = await parseFixture();
    final int ending = program.instructions
        .indexWhere((NtbNode n) => n.name == 'end_scene');
    expect(ending, greaterThan(0));
    expect(program.partForIndex(ending), 4,
        reason: 'the fixture ending must sit in the last part of Episode 1');

    final ProviderContainer container = ProviderContainer();

    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 4,
        episodeNumber: 1,
        currentSceneLabel: 'ep1_finish',
        variables: <String, dynamic>{
          'sister_trust': 7,
          'home_safe': true,
          // A save created in free mode must not keep granting a package that
          // is not owned under the current paid economy.
          'multimedia_package_owned': true,
          'episode_complete': true,
        },
      ),
    );

    final GameStateNotifier notifier =
        bootNotifier(container, fixtureSeason);
    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    // The hand-off now parks behind the chapter screen before it speaks, so the
    // chapter is opened the way the app opens it: the save is already moved, the
    // screen is dismissed, and only then does the new episode talk.
    expect(notifier.state.openingEpisode, 2);
    notifier.beginEpisode();
    await Future<void>.delayed(const Duration(seconds: 2));

    final GameSaveState? save = notifier.state.save;
    expect(save, isNotNull);
    // Part 5, not part 1: the pointer, the label and the exhibit filing all read
    // one global numbering.
    expect(save!.partNumber, 5,
        reason: 'Episode 2 starts at the global part number after Episode 1');
    expect(save.episodeNumber, 2,
        reason: 'the save must say which episode the player is in');
    expect(save.variables['episode_complete'], isFalse,
        reason: 'the old run is over; the new script sets this again');
    expect(save.variables['current_part'], 5);
    // The whole point of a season: Episode 2 remembers Episode 1.
    expect(save.variables['sister_trust'], 7);
    expect(save.variables['home_safe'], isTrue);
    expect(save.variables['multimedia_package_owned'], isFalse,
        reason: 'an unowned package from a legacy free-mode save must not persist');

    final List<String> bodies = notifier
        .messagesFor('group_island')
        .map((ChatMessage m) => m.bodyText)
        .toList();
    expect(bodies, contains('episode two, part one'),
        reason: 'the hand-off must actually start Episode 2');
    expect(bodies, isNot(contains('episode one, part four')),
        reason: 'the episode that just ended must not replay its ending');
  });

  test('a save inside an episode resumes where it stopped', () async {
    // The hand-off must not fire for an ordinary save: that would skip the part
    // the player is standing in.
    final NtbProgram program = await parseFixture();
    final int open = program.indexOfScene('ep1_open')!;

    final ProviderContainer container = ProviderContainer();

    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: open,
        partNumber: 1,
        episodeNumber: 1,
        currentSceneLabel: 'ep1_open',
        // A variable the fixture script never mentions: whatever is here came from
        // the save, so it proves the resume loads it rather than resetting to the
        // script's defaults. (`sister_trust` would not: part one sets it to 7.)
        variables: <String, dynamic>{'kept_from_save': 'yes'},
      ),
    );

    final GameStateNotifier notifier =
        bootNotifier(container, fixtureSeason);
    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(seconds: 2));

    expect(notifier.state.save?.partNumber, 1,
        reason: 'an ordinary save must not be relabelled as the next episode');
    expect(notifier.state.save?.episodeNumber, 1);
    expect(notifier.state.save?.variables['kept_from_save'], 'yes',
        reason: 'a resume must carry the save variables it was given');
    expect(notifier.state.save?.variables['episode_complete'], isNot(true));
  });

  test('a finished episode with nothing installed stays put', () async {
    // Episode 2 does not exist yet in the shipped build. The player belongs on the
    // waiting screen, and the save must stay exactly on the ending so a later
    // build picks them up — rewriting it here would strand them.
    final NtbProgram program = await parseFixture();
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    final ProviderContainer container = ProviderContainer();

    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 4,
        episodeNumber: 1,
        currentSceneLabel: 'ep1_finish',
      ),
    );

    final GameStateNotifier notifier = bootNotifier(
      container,
      <int, List<String>>{1: fixtureSeason[1]!},
    );
    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(seconds: 2));

    expect(notifier.state.save?.partNumber, 4,
        reason: 'an unfinished season must not move the pointer');
    expect(notifier.state.save?.instructionPointerIndex, ending);
  });

  test('the real installed season hands off to Episode 2, then stops', () {
    // Guards the fixture above from becoming a lie: this is the shipped table.
    // Episode 2 has landed, so Episode 1 hands off to it — and the part after
    // the installed season is where the still-uninstalled Episode 3 begins.
    expect(AppConfig.episodeScripts.keys, <int>[1, 2]);
    expect(AppConfig.episodeStartPart(2), 5,
        reason: 'Episode 2 begins at global part 5, after Episode 1\'s four');
    expect(AppConfig.startPartIn(AppConfig.episodeScripts, 3),
        AppConfig.allScripts.length + 1,
        reason: 'the part after the installed season is where Episode 3 begins');
  });
}
