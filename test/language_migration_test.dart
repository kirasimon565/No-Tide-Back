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

/// Existing-save language migration: a save written in one language must
/// load in another with its choice pointers, sender alignment and line
/// order intact (reported breakage: dead choices, flipping bubbles,
/// shuffled lines after an EN save met a DE/FR install).
///
/// Twins share ids and structure exactly, like the shipped scripts.
const String _choiceEn = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="abigail" text="first line"
@message id="m2" chat="group_island" sender="maya" text="second line"
@choice id="c1"
  @reply text="on my way"
    @goto after_choice
  @reply text="give me a minute"
    @goto after_choice
:: after_choice
@message id="m3" chat="group_island" sender="abigail" text="third line"
@message id="m4" chat="group_island" sender="maya" text="fourth line"
''';

const String _choiceDe = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="abigail" text="erste Zeile"
@message id="m2" chat="group_island" sender="maya" text="zweite Zeile"
@choice id="c1"
  @reply text="bin unterwegs"
    @goto after_choice
  @reply text="gib mir eine Minute"
    @goto after_choice
:: after_choice
@message id="m3" chat="group_island" sender="abigail" text="dritte Zeile"
@message id="m4" chat="group_island" sender="maya" text="vierte Zeile"
''';

const String _choiceFr = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="abigail" text="première ligne"
@message id="m2" chat="group_island" sender="maya" text="deuxième ligne"
@choice id="c1"
  @reply text="j'arrive"
    @goto after_choice
  @reply text="une minute"
    @goto after_choice
:: after_choice
@message id="m3" chat="group_island" sender="abigail" text="troisième ligne"
@message id="m4" chat="group_island" sender="maya" text="quatrième ligne"
''';

const String _puzzleEn = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="abigail" text="first line"
@custom action="launch_hacking_tool" puzzle_id="p1" difficulty="easy" target_file="vid_x.mp4"
@message id="m3" chat="group_island" sender="abigail" text="third line"
''';

const String _puzzleDe = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="abigail" text="erste Zeile"
@custom action="launch_hacking_tool" puzzle_id="p1" difficulty="easy" target_file="vid_x.mp4"
@message id="m3" chat="group_island" sender="abigail" text="dritte Zeile"
''';

ProviderContainer _container(Map<String, String> sources) {
  return ProviderContainer(
    overrides: [
      ntbProgramProvider.overrideWith(
        (Ref ref) async {
          final String code = ref.watch(languageProvider).languageCode;
          return NtbParserResult(
            program: NtbParser().parseSource(sources[code] ?? sources['en']!),
            warnings: const <String>[],
            metadata: const <String, String>{},
          );
        },
      ),
    ],
  );
}

Future<void> _poll(bool Function() done, {int seconds = 40}) async {
  final Stopwatch watch = Stopwatch()..start();
  while (!done() && watch.elapsed < Duration(seconds: seconds)) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

List<String> _bodies(GameStateNotifier notifier, [String thread = 'group_island']) {
  return <String>[
    for (final ChatMessage m in notifier.messagesFor(thread)) m.bodyText,
  ];
}

List<String?> _optionTexts(GameStateNotifier notifier) {
  return <String?>[
    for (final NtbNode o in notifier.state.activeChoice ?? const <NtbNode>[])
      o.param('text'),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LanguageNotifier.prefKey: 'en',
    });
    await LocalStore.open();
    await IsarService.open();
  });

  const Map<String, String> choiceSources = <String, String>{
    'en': _choiceEn,
    'de': _choiceDe,
    'fr': _choiceFr,
  };

  test(
    'cold load: EN save parked at a choice resumes in DE with the choice live',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer first = _container(choiceSources);
      final GameStateNotifier n1 = first.read(gameStateProvider.notifier);
      await n1.startNewGame();
      n1.onUiOpen('group_island');
      await _poll(() => n1.state.activeChoice != null);
      expect(_optionTexts(n1), contains('on my way'),
          reason: 'fixture never parked at the EN choice');
      await n1.persistNow();
      first.dispose();

      // Same install, later launch, now German (the picker/store path):
      // the stored preference is the only thing that changed.
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'de',
      });
      final ProviderContainer second = _container(choiceSources);
      addTearDown(second.dispose);
      final GameStateNotifier n2 = second.read(gameStateProvider.notifier);
      // The real app spends seconds on intro+splash before Continue; the
      // stored preference has long landed by then. Mirror that here.
      await _poll(
        () => second.read(languageProvider).languageCode == 'de',
        seconds: 5,
      );
      await n2.resume();

      await _poll(() => n2.state.activeChoice != null);
      expect(
        _optionTexts(n2),
        containsAll(<String>['bin unterwegs', 'gib mir eine Minute']),
        reason: 'the choice did not re-present in German on a cold EN->DE load',
      );
      expect(_bodies(n2), containsAll(<String>['erste Zeile', 'zweite Zeile']));
      expect(_bodies(n2), isNot(contains('first line')));

      await n2.chooseOption(n2.state.activeChoice!.first);
      await _poll(() => _bodies(n2).contains('dritte Zeile'));
      final List<ChatMessage> messages = n2.messagesFor('group_island');
      final List<String> bodies = _bodies(n2);
      expect(bodies.sublist(0, 3),
          <String>['erste Zeile', 'zweite Zeile', 'bin unterwegs'],
          reason: 'order broke across the locale migration');
      expect(messages[2].messageType, MessageType.playerReply,
          reason: 'the player reply lost its outgoing type (alignment)');
      expect(messages[2].isPlayer, isTrue);
      expect(messages[2].senderId, 'player');
      expect(messages[3].isPlayer, isFalse);
    },
  );

  test(
    'live swap while a choice is on screen: options re-present in DE and answer',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(choiceSources);
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(() => notifier.state.activeChoice != null);
      expect(_optionTexts(notifier), contains('on my way'));

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      await _poll(() => _optionTexts(notifier).contains('bin unterwegs'));
      expect(
        _optionTexts(notifier),
        containsAll(<String>['bin unterwegs', 'gib mir eine Minute']),
        reason: 'the on-screen choice never re-presented in German',
      );

      await notifier.chooseOption(notifier.state.activeChoice!.first);
      await _poll(() => _bodies(notifier).contains('dritte Zeile'));
      final List<String> bodies = _bodies(notifier);
      expect(bodies.sublist(0, 3),
          <String>['erste Zeile', 'zweite Zeile', 'bin unterwegs']);
      expect(bodies, isNot(contains('third line')));
    },
  );

  test(
    'chain: EN parked choice -> DE -> FR, each hop re-presents and re-maps',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(choiceSources);
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(() => notifier.state.activeChoice != null);

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      await _poll(() => _optionTexts(notifier).contains('bin unterwegs'));

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('fr'));
      await _poll(() => _optionTexts(notifier).contains("j'arrive"));
      expect(_optionTexts(notifier),
          containsAll(<String>["j'arrive", 'une minute']));
      expect(_bodies(notifier),
          containsAll(<String>['première ligne', 'deuxième ligne']));

      await notifier.chooseOption(notifier.state.activeChoice!.first);
      await _poll(() => _bodies(notifier).contains('troisième ligne'));
      expect(_bodies(notifier).sublist(0, 3),
          <String>['première ligne', 'deuxième ligne', "j'arrive"]);
    },
  );

  test(
    'live swap while a hacking tool is parked: request re-presents, run continues in DE',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(<String, String>{
        'en': _puzzleEn,
        'de': _puzzleDe,
      });
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(() => notifier.state.puzzleRequest != null);
      expect(notifier.state.puzzleRequest!.puzzleId, 'p1');
      final int seqBefore = notifier.state.puzzleRequestSeq;

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      await _poll(
        () => notifier.state.puzzleRequestSeq > seqBefore &&
            notifier.state.puzzleRequest != null,
      );
      expect(notifier.state.puzzleRequest!.targetFile, 'vid_x.mp4');

      notifier.resolvePuzzle('win');
      await _poll(() => _bodies(notifier).contains('dritte Zeile'));
      expect(_bodies(notifier), <String>['erste Zeile', 'dritte Zeile']);
    },
  );
}
