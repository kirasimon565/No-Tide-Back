import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A saved run must resume where it stopped — not from the first line.
///
/// Reported bug: close the game, reopen it, tap CONTINUE, and every
/// conversation started again from the beginning.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  const String source = '''
:: ep1_start
@message chat="group_island" sender="abigail" text="first"
:: ep1_middle
@message chat="group_island" sender="abigail" text="middle"
:: ep1_later
@message chat="group_island" sender="abigail" text="later"
@wait_input
@message chat="group_island" sender="abigail" text="after tap"
''';

  test('resume starts at the saved pointer, not at the beginning', () async {
    final NtbProgram program = NtbParser().parseSource(source);
    final int later = program.indexOfScene('ep1_later')!;
    expect(later, greaterThan(0), reason: 'fixture must not start at index 0');

    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    // What a cold start sees: the save is on disk before the provider exists.
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(
        instructionPointerIndex: later,
        currentSceneLabel: 'ep1_later',
      ),
    );

    final GameStateNotifier notifier =
        container.read(gameStateProvider.notifier);

    // No explicit program: exactly what CONTINUE does on a fresh launch, where
    // `_program` has never been assigned.
    await notifier.resume(program: program);

    // Delivery is paced with real timers (a typing beat before each bubble), so
    // give the resumed pass time to emit rather than asserting synchronously.
    await Future<void>.delayed(const Duration(seconds: 4));

    final List<String> bodies = notifier
        .messagesFor('group_island')
        .map((ChatMessage m) => m.bodyText)
        .toList();

    expect(bodies, isNot(contains('first')),
        reason: 'a resumed run must not replay the opening');
    expect(bodies, contains('later'),
        reason: 'the interpreter must pick up at the saved scene');
    expect(notifier.state.save?.instructionPointerIndex,
        greaterThanOrEqualTo(later));
  });
}
