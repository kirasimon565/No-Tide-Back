import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/core/constants/episode_arrival.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/episode_readiness.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The chapter screen must not become the thing that stops the chapter.
///
/// Every hand-off now parks the run behind a screen (`openingEpisode`) until the
/// player has watched the chapter assemble. A gate that is shown and never handed
/// back is a soft-lock that looks exactly like a finished game, and it is the
/// failure mode this whole feature invites — so it is pinned here rather than
/// trusted.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  setUp(() async {
    // **History carries across episodes now — so it carries across tests too.**
    // A line delivered by one test ('two, first' in 'handing the gate back...')
    // is checkpointed into the shared store, and the next test's provider
    // hydrates from it. The hand-off used to wipe the store, which hid the
    // leak; the wipe is gone because Episode 2 continues Episode 1's chats by
    // design, so each test here seeds the empty conversation it means to
    // assert on. ('a hand-off keeps the previous episode conversation' writes
    // its own history into the store after this runs.)
    await IsarService.instance.saveMessages('group_island', <ChatMessage>[]);
  });

  const Map<int, List<String>> twoEpisodeSeason = <int, List<String>>{
    1: <String>['gate_e1_1.ntb', 'gate_e1_2.ntb'],
    2: <String>['gate_e2_1.ntb', 'gate_e2_2.ntb'],
  };

  Map<String, String> files() => <String, String>{
        'gate_e1_1.ntb': '''
:: ep1_open
@message chat="group_island" sender="abigail" text="one, first"
''',
        'gate_e1_2.ntb': '''
:: ep1_finish
@message chat="group_island" sender="abigail" text="one, last"
@end_scene next_episode="gate_e2_1.ntb"
''',
        'gate_e2_1.ntb': '''
:: ep2_open
@message chat="group_island" sender="beatrice" text="two, first"
@wait_input
''',
        'gate_e2_2.ntb': '''
:: ep2_finish
@message chat="group_island" sender="beatrice" text="two, last"
@end_scene
''',
      };

  Future<NtbProgram> programFor(Map<int, List<String>> season) {
    final Map<String, String> raw = files();
    final List<String> paths = <String>[
      for (final List<String> scripts in season.values) ...scripts,
    ];
    return NtbParser(assetLoader: (String path) async => raw[path] ?? '')
        .parseEpisode(files: paths);
  }

  test('a hand-off parks the run instead of driving behind the screen',
      () async {
    final NtbProgram program = await programFor(twoEpisodeSeason);
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    // **The save goes to disk before the provider exists.** The notifier hydrates
    // from the mirror when it is built, so a test that writes afterwards is testing
    // against whatever the *previous* test left behind — which is how a passing gate
    // can look like a missing one. This ordering is also what a cold start is.
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 2,
        episodeNumber: 1,
        variables: <String, dynamic>{
          'episode_complete': true,
          'kept': 'yes',
        },
      ),
    );

    final ProviderContainer container = ProviderContainer();
    // `autoDispose` frees the notifier as soon as nothing watches it, and
    // `_disposed` then makes every state write a no-op — a test that reads the
    // state after an `await` would be reading a torn-down notifier and blaming the
    // gate. Subscribe **before** reading, or the read itself is the only thing
    // holding it and the gate fires into a provider that is about to be rebuilt.
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = twoEpisodeSeason;

    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    // The gate is up, and the new chapter has NOT started talking yet. A chapter
    // that opens its first exchange behind the assembly screen is a chapter the
    // player walks into with the conversation already over.
    expect(notifier.state.openingEpisode, 2);
    expect(notifier.state.openingIsNew, isTrue);
    expect(
      notifier.messagesFor('group_island').map((ChatMessage m) => m.bodyText),
      isNot(contains('two, first')),
      reason: 'nothing may be delivered while the chapter screen is up',
    );
    // The save already says where they are, so a background kill during the screen
    // loses nothing.
    expect(notifier.state.save?.partNumber, 3);
    expect(notifier.state.save?.variables['kept'], 'yes');
  });

  test('handing the gate back starts the chapter, once', () async {
    final NtbProgram program = await programFor(twoEpisodeSeason);
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    // Before the provider, as a cold start is: see the first test.
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 2,
        episodeNumber: 1,
        variables: <String, dynamic>{'episode_complete': true},
      ),
    );

    final ProviderContainer container = ProviderContainer();
    // Listen **before** reading the notifier. `gameStateProvider` is `autoDispose`,
    // so a read with nothing watching it can be disposed and rebuilt, and the
    // assertions would then be looking at a second instance that never saw the
    // hand-off.
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = twoEpisodeSeason;

    await notifier.resume(program: program);

    notifier.beginEpisode();
    expect(notifier.state.openingEpisode, isNull);
    await Future<void>.delayed(const Duration(seconds: 2));

    final List<String> bodies = notifier
        .messagesFor('group_island')
        .map((ChatMessage m) => m.bodyText)
        .toList();
    expect(bodies, contains('two, first'));
    expect(bodies.where((String b) => b == 'two, first').length, 1,
        reason: 'a second dismissal must not replay the opening line');

    // Calling it again is harmless — the screen can be dismissed twice.
    notifier.beginEpisode();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      notifier
          .messagesFor('group_island')
          .where((ChatMessage m) => m.bodyText == 'two, first')
          .length,
      1,
    );
  });

  test('the gate stays up if nobody hands it back', () async {
    // The failure the gate invites, asserted rather than hoped about: if the screen
    // is never dismissed, the state still says a chapter is opening, so the UI can
    // be reasoned about instead of a run that silently stalled.
    final NtbProgram program = await programFor(twoEpisodeSeason);
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    // Before the provider, as a cold start is: see the first test.
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 2,
        episodeNumber: 1,
        variables: <String, dynamic>{'episode_complete': true},
      ),
    );

    final ProviderContainer container = ProviderContainer();
    // Listen **before** reading the notifier. `gameStateProvider` is `autoDispose`,
    // so a read with nothing watching it can be disposed and rebuilt, and the
    // assertions would then be looking at a second instance that never saw the
    // hand-off.
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = twoEpisodeSeason;

    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(notifier.state.openingEpisode, 2);

    // **A second resume must not hand off again.** The hand-off advances the save
    // while it parks the chapter, so a cold start during the screen sees a save
    // pointing into Episode 2 with `episode_complete` already reset - and, without
    // the handled mark, at the end of the program, so it would hand off to the
    // chapter after the next one. That is a player skipping an entire episode by
    // closing the app.
    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(notifier.state.save?.episodeNumber, 2,
        reason: 'a resume during the gate must not advance another chapter');
    expect(notifier.state.openingEpisode, 2,
        reason: 'and must not re-park a different chapter');
  });

  test('the hand-off parks behind both gates, assemble then arrival', () async {
    final NtbProgram program = await programFor(twoEpisodeSeason);
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 2,
        episodeNumber: 1,
        variables: <String, dynamic>{'episode_complete': true},
      ),
    );

    final ProviderContainer container = ProviderContainer();
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = twoEpisodeSeason;

    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(notifier.state.openingEpisode, 2);
    expect(notifier.state.arrivedEpisode, 2,
        reason: 'the arrival announcement is parked behind the assemble gate');

    // Assemble first: lifting it reveals the announcement, and the chapter
    // still must not talk.
    notifier.finishAssemble();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(notifier.state.openingEpisode, isNull);
    expect(notifier.state.arrivedEpisode, 2);
    expect(
      notifier.messagesFor('group_island').map((ChatMessage m) => m.bodyText),
      isNot(contains('two, first')),
      reason: 'the chapter talks only after BOTH gates',
    );

    // Dismissing the announcement is the player's "begin".
    notifier.beginArrival();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(notifier.state.arrivedEpisode, isNull);
    final List<String> bodies = notifier
        .messagesFor('group_island')
        .map((ChatMessage m) => m.bodyText)
        .toList();
    expect(bodies.where((String b) => b == 'two, first').length, 1);
  });

  test('a hand-off keeps the previous episode conversation', () async {
    final NtbProgram program = await programFor(twoEpisodeSeason);
    final int ending =
        program.instructions.indexWhere((NtbNode n) => n.name == 'end_scene');

    // Episode 1 history on disk, as a finished run left it.
    await IsarService.instance.saveMessages('group_island', <ChatMessage>[
      ChatMessage(
        scriptMessageId: 'gate_ep1_line',
        threadId: 'group_island',
        senderId: 'abigail',
        messageType: MessageType.text,
        bodyText: 'one, still here',
        sequenceOrder: 42,
        inGameTimestamp: '1:00 AM',
      ),
    ]);
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: ending,
        partNumber: 2,
        episodeNumber: 1,
        variables: <String, dynamic>{'episode_complete': true},
      ),
    );

    final ProviderContainer container = ProviderContainer();
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
    notifier.seasonScripts = twoEpisodeSeason;

    await notifier.resume(program: program);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(
      notifier.messagesFor('group_island').map((ChatMessage m) => m.bodyText),
      contains('one, still here'),
      reason: 'Episode 2 continues the conversation; it does not wipe it',
    );

    notifier.beginEpisode();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(
      notifier.messagesFor('group_island').map((ChatMessage m) => m.bodyText),
      containsAll(<String>['one, still here', 'two, first']),
    );
  });

  group('the announcement', () {
    test('is not news on a device that has never been told anything', () {
      expect(
        EpisodeArrival(installed: 1, introduced: null).hasNews,
        isFalse,
        reason: 'a fresh install has no chapter to announce',
      );
    });

    test('is news when the installed chapter is newer than the last seen one', () {
      final EpisodeArrival arrival =
          EpisodeArrival(installed: 2, introduced: 1);
      expect(arrival.hasNews, isTrue);
      expect(arrival.newsIsNext, isTrue);
      expect(arrival.newsEpisode, 2);
      // Upper-cased for the card, so the season's own spelling is compared
      // case-insensitively rather than the screen's styling being asserted.
      expect(arrival.heading.toLowerCase(), contains('episode 2'));
    });

    test('is not news when the device already knows the chapter', () {
      expect(EpisodeArrival(installed: 2, introduced: 2).hasNews, isFalse);
    });

    test('reads back what it wrote', () {
      const EpisodeArrival arrival = EpisodeArrival(installed: 3, introduced: 1);
      final Map<String, dynamic> flags = <String, dynamic>{
        EpisodeArrival.flagKey: 3,
      };
      expect(EpisodeArrival.readIntroduced(flags), 3);
      expect(arrival.hasNews, isTrue);
      expect(EpisodeArrival.readIntroduced(<String, dynamic>{}), isNull);
      // A value written by hand or by an older build must not crash the boot.
      expect(
        EpisodeArrival.readIntroduced(<String, dynamic>{
          EpisodeArrival.flagKey: 'not a number',
        }),
        isNull,
      );
    });
  });

  group('readiness reads the bundle, not the developer machine', () {
    test('episode 1 assembles from the real bundle it ships in', () async {
      // The regression that would have shipped: presence was asked of `dart:io`, and an
      // asset inside the APK is not a file with a path. Every file came back missing on
      // a phone and every file came back present in CI, because CI runs in the repo where
      // `assets/` is a folder. This is the same call the assemble screen makes, with no
      // injected `load` and no injected probe — so it fails the way a device would.
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(1);

      // These four scripts name 47 unique resolver paths, including their
      // media, character portraits, video and sound cues. Missing assets stay
      // a separate hard failure below. (48 -> 47: the Part 1 window photo now
      // sends photo_window_abigail_back.jpg, which Part 3 already counted,
      // retiring img_abigail_red_flowers.jpg from the inventory.)
      expect(readiness.total, 47,
          reason: 'the Episode 1 script media inventory changed; review it explicitly');
      expect(readiness.unreadable, isEmpty,
          reason: 'the scripts the app ships must parse');
      expect(readiness.missing, isEmpty,
          reason: 'missing from the real bundle (${readiness.missing.length}): '
              '${readiness.missing.join(', ')}');
      expect(readiness.isWhole, isTrue,
          reason: 'a chapter that cannot assemble cannot be opened: ${readiness.label}');
      expect(readiness.bytes, greaterThan(1024 * 1024),
          reason: 'the size comes from the loaded bytes, not a filesystem stat');
    });

    test('episode 2 assembles from the real bundle it ships in', () async {
      // Episode 2's inventory, pinned the same way Episode 1's is above: its
      // four scripts name 29 unique resolver paths. A change here means the
      // media inventory moved \u2014 review it explicitly. (28 -> 29: the Part 1 c14 premium photo
      // choice now delivers img_beatrice_dresser_door.jpg instead of
      // promising a photo that never arrived.)
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(2);
      expect(readiness.total, 29,
          reason: 'the Episode 2 script media inventory changed; review it explicitly');
      expect(readiness.unreadable, isEmpty,
          reason: 'the scripts the app ships must parse');
      expect(readiness.missing, isEmpty,
          reason: 'missing from the real bundle (${readiness.missing.length}): '
              '${readiness.missing.join(', ')}');
      expect(readiness.isWhole, isTrue,
          reason: 'a chapter that cannot assemble cannot be opened: ${readiness.label}');
      expect(readiness.bytes, greaterThan(1024 * 1024),
          reason: 'the size comes from the loaded bytes, not a filesystem stat');
    });
  });

  group('readiness', () {
    test('counts every media file an episode names', () {
      final Set<String> refs = EpisodeReadiness.referencesIn(<String>[
        '''
@image file="img_ep1_case_board.png"
@audio file="aud_voicemail_01.ogg"
@music file="bgm_low_tide.mp3"
@message chat="group_island" text="this is prose, not a file"
@set flag = "true"
''',
      ]);
      expect(refs, contains('assets/images/evidence/img_ep1_case_board.png'));
      expect(refs, contains('assets/audio/voice/aud_voicemail_01.ogg'));
      expect(refs, contains('assets/audio/bgm/bgm_low_tide.mp3'));
      expect(refs, isNot(contains('group_island')));
      // Prose and booleans are not files.
      expect(refs.length, 3);
    });

    test('a missing file makes the episode incomplete', () async {
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async {
          if (path.endsWith('part_1.ntb')) {
            return '@image file="img_definitely_not_here_12345.png"';
          }
          return '@comment nothing to see';
        },
      );
      expect(readiness.isWhole, isFalse);
      expect(readiness.missing, hasLength(1));
      expect(readiness.percent, 0);
      expect(readiness.label, contains('missing'));
    });

    test('a file that is on disk counts as present, and its size is counted',
        () async {
      // `<schema>:` is on disk, so `inspect` cannot use `File`'s lookup, and the
      // counting is what is under test. Prose that merely looks like a path is not
      // a media reference: `AssetCatalog` would route it to images, and counting it
      // would put a file in the bar that the episode never asked for.
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async => '@comment see "just_some_words_here"',
      );
      expect(readiness.total, 0);
    });

    test('an episode with no media is not openable, and says so', () async {
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async => '@comment nothing here',
      );
      expect(readiness.isEmpty, isTrue);
      expect(readiness.isWhole, isFalse,
          reason: '100% of nothing is not an assembled chapter');
      expect(readiness.label, 'nothing to assemble');
      expect(readiness.percent, 0);
    });

    test('an unreadable script is not counted as a present file', () async {
      // The first version added the failing script to the file list, which made the
      // report read "1 file, present, 0 missing" - a whole chapter, on a chapter
      // that cannot be opened.
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async => throw StateError('not in the bundle'),
      );
      expect(readiness.isWhole, isFalse);
      expect(readiness.missing, isEmpty,
          reason: 'a script is not an asset to check for');
      expect(readiness.unreadable, isNotEmpty);
    });

    test('an absent asset is missing, and a bundle that will not answer is not',
        () async {
      // Two reports that look the same on screen and must not behave the same. A missing
      // file is the player's installation; a bundle that will not answer is this app's
      // problem, and the screen has to be able to let them through — otherwise the only
      // button is "check again", forever.
      Future<EpisodeReadiness> inspect({
        required Future<List<int>?> Function(String) probe,
      }) =>
          EpisodeReadiness.inspect(
            1,
            load: (String path) async => '@image file="img_probe_check.png"',
            readAsset: probe,
          );

      final EpisodeReadiness absent = await inspect(
        probe: (String path) async => throw StateError('not in the bundle'),
      );
      expect(absent.missing, hasLength(1));
      expect(absent.probeBroken, isFalse,
          reason: 'a throw is the bundle saying the file is not there');
      expect(absent.label, contains('missing'));

      final EpisodeReadiness mute = await inspect(probe: (String path) async => null);
      expect(mute.missing, isEmpty,
          reason: 'an unreadable bundle must not accuse the installation of being broken');
      expect(mute.probeBroken, isTrue);
      expect(mute.isWhole, isFalse);
      expect(mute.label, contains('could not read'));
    });

    test('a present asset is counted by the bytes the bundle gave back', () async {
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async => '@image file="img_probe_check.png"',
        readAsset: (String path) async => List<int>.filled(4096, 0),
      );
      expect(readiness.missing, isEmpty);
      expect(readiness.bytes, 4096);
      expect(readiness.isWhole, isTrue);
      expect(readiness.label, contains('0 MB'));
    });

    test('an unreadable script says so on the screen', () async {
      final EpisodeReadiness readiness = await EpisodeReadiness.inspect(
        1,
        load: (String path) async => throw StateError('not in the bundle'),
      );
      expect(readiness.isWhole, isFalse);
      expect(readiness.label, contains('will not load'));
    });
  });
}
