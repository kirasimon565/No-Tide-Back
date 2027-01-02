import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The hidden developer jumps (Settings version footer, seven taps) must land
/// exactly where they promise: a part jump starts driving at that part with
/// no arrival gate in the way, and an episode opening parks behind the gate
/// like a real hand-off. A jump that silently started the season over — or
/// ate the opening exchange behind a screen — would be worse than no jump,
/// because the whole point is trusting it during verification.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  setUp(() async {
    // History carries across runs in the shared store (see the gate tests),
    // so seed the empty conversation each test asserts on.
    await IsarService.instance.saveMessages('group_island', <ChatMessage>[]);
  });

  const Map<int, List<String>> fixtureSeason = <int, List<String>>{
    1: <String>['jump_e1_1.ntb', 'jump_e1_2.ntb'],
    2: <String>['jump_e2_1.ntb', 'jump_e2_2.ntb'],
  };

  Future<NtbProgram> programFor() {
    final Map<String, String> raw = <String, String>{
      'jump_e1_1.ntb': '''
:: j1
@message chat="group_island" sender="abigail" text="ep1 part1 here"
''',
      'jump_e1_2.ntb': '''
:: j2
@message chat="group_island" sender="abigail" text="ep1 part2 here"
''',
      'jump_e2_1.ntb': '''
:: j3
@message chat="group_island" sender="beatrice" text="ep2 part1 here"
''',
      'jump_e2_2.ntb': '''
:: j4
@message chat="group_island" sender="beatrice" text="ep2 part2 here"
@end_scene
''',
    };
    return NtbParser(assetLoader: (String path) async => raw[path] ?? '')
        .parseEpisode(files: <String>[
      for (final List<String> scripts in fixtureSeason.values) ...scripts,
    ]);
  }

  GameStateNotifier harness() {
    final ProviderContainer container = ProviderContainer();
    // Subscribe before reading: the provider is autoDispose, and a read with
    // nothing watching can be torn down and rebuilt mid-test.
    final ProviderSubscription<GameScreenState> keep =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keep.close();
      container.dispose();
    });
    final GameStateNotifier notifier =
        container.read(gameStateProvider.notifier);
    notifier.seasonScripts = fixtureSeason;
    return notifier;
  }

  List<String> bodies(GameStateNotifier notifier) => notifier
      .messagesFor('group_island')
      .map((ChatMessage m) => m.bodyText)
      .toList();

  /// Delivery is paced, so assert on arrival within a deadline rather than
  /// after one fixed sleep that flakes on a slow runner.
  Future<bool> until(bool Function() condition) async {
    for (int i = 0; i < 40; i++) {
      if (condition()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return condition();
  }

  test('a part jump drives straight in at that part, no gate', () async {
    final NtbProgram program = await programFor();
    final GameStateNotifier notifier = harness();

    await notifier.debugJumpToPart(2, program: program);

    // The fresh save already says where the run opened, and no arrival
    // screen is up: part jumps go straight in.
    expect(notifier.state.openingEpisode, isNull);
    expect(notifier.state.save?.partNumber, 2);
    expect(notifier.state.save?.episodeNumber, 1);
    expect(
      notifier.state.save?.instructionPointerIndex,
      program.partStartIndex[2],
    );

    expect(
      await until(() => bodies(notifier).contains('ep1 part2 here')),
      isTrue,
      reason: 'the jumped-to part should start playing',
    );
    expect(bodies(notifier), isNot(contains('ep1 part1 here')));
  });

  test('a jump to an episode opening part also drives straight in', () async {
    final NtbProgram program = await programFor();
    final GameStateNotifier notifier = harness();

    await notifier.debugJumpToPart(3, program: program);

    expect(notifier.state.openingEpisode, isNull);
    expect(notifier.state.save?.partNumber, 3);
    expect(notifier.state.save?.episodeNumber, 2);
    expect(
      await until(() => bodies(notifier).contains('ep2 part1 here')),
      isTrue,
    );
  });

  test('an episode jump parks behind the gate until beginEpisode', () async {
    final NtbProgram program = await programFor();
    final GameStateNotifier notifier = harness();

    await notifier.startEpisode(episodeNumber: 2, program: program);

    // Parked: the gate is up, the save already points at the episode's
    // opening part, and nothing has been delivered behind the screen.
    expect(notifier.state.openingEpisode, 2);
    expect(notifier.state.openingIsNew, isFalse);
    expect(notifier.state.save?.partNumber, 3);
    expect(bodies(notifier), isNot(contains('ep2 part1 here')));

    notifier.beginEpisode();
    expect(
      await until(() => bodies(notifier).contains('ep2 part1 here')),
      isTrue,
      reason: 'handing the gate back should start the episode',
    );
  });
}
