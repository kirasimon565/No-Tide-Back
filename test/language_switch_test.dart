import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/app_providers.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/providers/language_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The live-switch regression: changing EN → DE in Settings mid-run used
/// to freeze the stream — the UI chrome switched, the typing indicator
/// fired in the new language, but no new line ever landed, and the
/// delivered history stayed English forever.
///
/// The fix swaps the running interpreter onto the new locale's program
/// (persist → stop → re-map history by node identity → resume at the
/// same pointer). These twins have identical ids and order, exactly
/// like the shipped locale scripts the parity gate enforces.
const String _en = '''
:: ep1_start
@environment time="08:00 AM"
@message id="m1" chat="group_island" sender="abigail" text="first line"
@message id="m2" chat="group_island" sender="maya" text="second line"
@delay seconds="5"
@message id="m3" chat="group_island" sender="abigail" text="third line"
@message id="m4" chat="group_island" sender="maya" text="fourth line"
''';

const String _de = '''
:: ep1_start
@environment time="08:00 AM"
@message id="m1" chat="group_island" sender="abigail" text="erste Zeile"
@message id="m2" chat="group_island" sender="maya" text="zweite Zeile"
@delay seconds="5"
@message id="m3" chat="group_island" sender="abigail" text="dritte Zeile"
@message id="m4" chat="group_island" sender="maya" text="vierte Zeile"
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LanguageNotifier.prefKey: 'en',
    });
    await LocalStore.open();
    await IsarService.open();
  });

  Future<List<String>> _bodies(GameStateNotifier notifier) async {
    return <String>[
      for (final ChatMessage m in notifier.messagesFor('group_island'))
        m.bodyText,
    ];
  }

  Future<List<String>> _waitFor(
    GameStateNotifier notifier,
    bool Function(List<String>) predicate, {
    int seconds = 40,
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    List<String> bodies = await _bodies(notifier);
    while (!predicate(bodies) &&
        watch.elapsed < Duration(seconds: seconds)) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      bodies = await _bodies(notifier);
    }
    return bodies;
  }

  // Real-time pacing end to end (typing beats, the mid-scene delay, its
  // re-execution after the swap): this needs minutes-scale headroom, like
  // the playthrough tests, not the 30-second default.
  test('switching language mid-run keeps the stream alive and re-maps history',
      timeout: const Timeout(Duration(minutes: 2)), () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        ntbProgramProvider.overrideWith(
          (Ref ref) async {
            final String code = ref.watch(languageProvider).languageCode;
            return NtbParserResult(
              program: NtbParser().parseSource(code == 'de' ? _de : _en),
              warnings: const <String>[],
              metadata: const <String, String>{},
            );
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    final GameStateNotifier notifier =
        container.read(gameStateProvider.notifier);
    await notifier.startNewGame();
    // The player is standing in the group thread: delivery never parks
    // behind the unread gate.
    notifier.onUiOpen('group_island');

    // Two English lines land, then the run is inside the long delay —
    // the mid-scene moment a Settings switch actually happens at.
    List<String> bodies = await _waitFor(
      notifier,
      (List<String> b) => b.contains('second line'),
      seconds: 20,
    );
    expect(bodies, contains('first line'));
    // (No isRunning assertion: the flag mirrors interpreter.status ==
    // running, so it reads false at every park — delivery gate, choice,
    // delay boundaries — and says nothing about whether a run is live.)

    // The switch itself.
    await container
        .read(languageProvider.notifier)
        .setLanguage(const Locale('de'));

    // The stream must NOT freeze: the post-delay lines arrive, in German.
    // (The resumed interpreter re-executes the delay it was parked in,
    // so this legitimately takes the delay's length again.)
    bodies = await _waitFor(
      notifier,
      (List<String> b) => b.contains('dritte Zeile'),
    );
    expect(bodies, contains('dritte Zeile'),
        reason: 'the line after the switch never arrived — the stream froze');
    bodies = await _waitFor(
      notifier,
      (List<String> b) => b.contains('vierte Zeile'),
      seconds: 20,
    );
    expect(bodies, contains('vierte Zeile'));
    // (No isRunning assertion here: the fixture ends at m4, so the run
    // legitimately stands down.)

    // History was re-mapped by node identity: nothing English remains,
    // and the lines the player already read now read in German too.
    expect(bodies, contains('erste Zeile'));
    expect(bodies, contains('zweite Zeile'));
    expect(bodies, isNot(contains('first line')));
    expect(bodies, isNot(contains('second line')));
    expect(bodies, isNot(contains('third line')));
    expect(bodies, isNot(contains('fourth line')));
  });
}
