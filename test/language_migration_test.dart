import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/game_save_state.dart';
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

const String _gateEn = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="g1" chat="group_island" sender="maya" text="group line"
@message id="x1" chat="dm_kathy" sender="kathy" text="dm one"
@message id="x2" chat="dm_kathy" sender="kathy" text="dm two"
@message id="x3" chat="dm_kathy" sender="kathy" text="dm three"
@message id="g2" chat="group_island" sender="maya" text="group after"
''';

const String _gateDe = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="g1" chat="group_island" sender="maya" text="Gruppenzeile"
@message id="x1" chat="dm_kathy" sender="kathy" text="dm eins"
@message id="x2" chat="dm_kathy" sender="kathy" text="dm zwei"
@message id="x3" chat="dm_kathy" sender="kathy" text="dm drei"
@message id="g2" chat="group_island" sender="maya" text="Gruppe danach"
''';

const String _waitEn = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="maya" text="before the gate"
@wait_input prompt="tap"
@message id="m2" chat="group_island" sender="maya" text="after the gate"
''';

const String _waitDe = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@message id="m1" chat="group_island" sender="maya" text="vor dem Tor"
@wait_input prompt="tap"
@message id="m2" chat="group_island" sender="maya" text="nach dem Tor"
''';

const String _evidenceEn = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@add_evidence id="ev1" title="Old chart" description="A faded chart." source="kai" learned="Kai sent it."
@message id="m1" chat="group_island" sender="kai" text="chart attached"
''';

const String _evidenceDe = '''
:: ep1_start
@environment time="08:00 AM"
@ui open="group_island"
@add_evidence id="ev1" title="Alte Karte" description="Eine verblichene Karte." source="kai" learned="Kai hat sie geschickt."
@message id="m1" chat="group_island" sender="kai" text="Karte angehängt"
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

  test(
    'live swap during a delivery hold: entering the held thread continues in DE',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(<String, String>{
        'en': _gateEn,
        'de': _gateDe,
      });
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');

      // One line into the unread DM, then the run holds for the player.
      await _poll(() => notifier.state.waitingOnThreadId == 'dm_kathy');
      expect(notifier.state.waitingOnThreadId, 'dm_kathy',
          reason: 'fixture never parked at the delivery hold');
      expect(_bodies(notifier, 'dm_kathy'), <String>['dm one']);

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      // The held line lands in German; walking in lifts the rest of the hold.
      await _poll(() => _bodies(notifier, 'dm_kathy').contains('dm zwei'));
      await notifier.openThread('dm_kathy');
      await _poll(
        () => _bodies(notifier, 'group_island').contains('Gruppe danach'),
      );
      expect(_bodies(notifier, 'dm_kathy'),
          <String>['dm eins', 'dm zwei', 'dm drei']);
      expect(_bodies(notifier, 'group_island'),
          <String>['Gruppenzeile', 'Gruppe danach']);
    },
  );

  test(
    'live swap while parked at @wait_input: one tap continues (no stale completer)',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(<String, String>{
        'en': _waitEn,
        'de': _waitDe,
      });
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(
        () =>
            notifier.state.interpreterStatus ==
                InterpreterStatus.awaitingInput &&
            _bodies(notifier).contains('before the gate'),
      );

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      // The status alone is stale during the swap (the outgoing run is
      // also parked at its gate), so wait for the remapped German history
      // too: that pair means the NEW run is the one parked at the gate,
      // with its own input completer armed for the tap.
      await _poll(
        () =>
            notifier.state.interpreterStatus ==
                InterpreterStatus.awaitingInput &&
            _bodies(notifier).contains('vor dem Tor'),
      );

      // Pre-fix the new interpreter awaited the previous run's input
      // completer, woke on this tap, then parked on a second completer
      // nobody completed — the story froze at the gate.
      notifier.tapToContinue();
      await _poll(
        () => _bodies(notifier).contains('nach dem Tor'),
        seconds: 10,
      );
      expect(_bodies(notifier),
          <String>['vor dem Tor', 'nach dem Tor'],
          reason: 'the tap gate never lifted after the swap');
    },
  );

  test('validatedPointer: twins pass, drift relocates or refuses', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LanguageNotifier.prefKey: 'en',
    });
    final ProviderContainer container = _container(choiceSources);
    addTearDown(container.dispose);
    final GameStateNotifier notifier =
        container.read(gameStateProvider.notifier);

    final NtbProgram program = NtbParser().parseSource('''
@set home_safe = true
:: s1
@message id="a1" chat="group_island" sender="maya" text="one"
@message id="a2" chat="group_island" sender="maya" text="two"
:: s2
@message id="dup" chat="group_island" sender="maya" text="first dup"
@choice id="c1"
  @reply text="pick"
@message id="dup" chat="group_island" sender="maya" text="second dup"
@message id="a3" chat="group_island" sender="maya" text="three"
''');
    int idxOf(String id) => program.instructions
        .indexWhere((NtbNode n) => n.param('id') == id);
    GameSaveState saveAt(int pointer, String scene, String anchor) =>
        GameSaveState(
          instructionPointerIndex: pointer,
          currentSceneLabel: scene,
          variables: <String, dynamic>{'pointer_node_id': anchor},
        );

    final int choice = idxOf('c1');
    // Clean twin: pointer, anchor and scene all agree.
    expect(notifier.validatedPointer(program, saveAt(choice, 's2', 'c1')),
        choice);
    // Legacy save (no anchor key value): scene agreement is enough.
    expect(notifier.validatedPointer(program, saveAt(choice, 's2', '')), choice);
    // Preamble pointer: scene reads 'start' before the first label; a
    // recorded label must not read as drift there.
    expect(notifier.validatedPointer(program, saveAt(0, 's1', '')), 0);
    // One past the end is a finished run: resumes on the last node.
    expect(
      notifier.validatedPointer(
        program,
        saveAt(program.length, 's2', idxOf('a3') >= 0 ? 'a3' : ''),
      ),
      program.length - 1,
    );
    // Out of bounds / negative: unmappable.
    expect(
        notifier.validatedPointer(
            program, saveAt(program.length + 5, 's2', 'c1')),
        isNull);
    expect(notifier.validatedPointer(program, saveAt(-1, 's2', 'c1')),
        isNull);
    // Drifted within the scene: anchor identifies the choice uniquely.
    final int dup2 = program.instructions.lastIndexWhere(
        (NtbNode n) => n.param('id') == 'dup');
    expect(notifier.validatedPointer(program, saveAt(dup2, 's2', 'c1')),
        choice);
    // Drifted across scenes: unique anchor relocates anywhere.
    expect(
        notifier.validatedPointer(
            program, saveAt(idxOf('a3'), 's1', 'a1')),
        idxOf('a1'));
    // Ambiguous anchor (the id is reused inside the recorded scene):
    // refuse rather than guess.
    expect(
        notifier.validatedPointer(
            program, saveAt(idxOf('a1'), 's2', 'dup')),
        isNull);
    // Legacy save (no anchor): bounds are the hard evidence, the scene
    // label is advisory — a fresh-default label must not brick the save.
    expect(
        notifier.validatedPointer(
            program, saveAt(idxOf('a1'), 's2', '')),
        idxOf('a1'));
    // Anchor matches under the pointer but the scene disagrees (a label
    // moved): identity wins, the pointer stands.
    expect(notifier.validatedPointer(program, saveAt(choice, 's1', 'c1')),
        choice);
  });

  test(
    'unmappable save: resume holds with saveIncompatible, reset starts clean',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final NtbProgram program = NtbParser().parseSource(_choiceEn);
      final int m1Index = program.instructions
          .indexWhere((NtbNode n) => n.param('id') == 'm1');
      final IsarService db = IsarService.available!;

      // A save written against a different structure: its pointer names
      // nothing in the installed program.
      await db.saveActive(GameSaveState(
        slotId: 'active',
        episodeNumber: 1,
        partNumber: 1,
        currentSceneLabel: 'ep1_start',
        instructionPointerIndex: program.length + 500,
        variables: <String, dynamic>{
          ...GameSaveStateDefaults.variables,
          'pointer_node_id': 'c1',
        },
        runId: 'run_crafted',
      ));
      await db.saveThreads(ChatThreads.seed);
      await db.saveMessages('group_island', <ChatMessage>[
        ChatMessage(
          scriptMessageId: 'm1',
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'first line',
          sequenceOrder: m1Index,
          runId: 'run_crafted',
        ),
      ]);

      final ProviderContainer container = _container(choiceSources);
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.resume();

      expect(notifier.state.saveIncompatible, isTrue,
          reason: 'an unmappable pointer must hold for reset, not resume');
      expect(notifier.state.isRunning, isFalse);
      // The history is untouched and still readable.
      expect(_bodies(notifier), contains('first line'));

      // The offered reset starts a clean run in the current language.
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(() => _bodies(notifier).contains('first line'));
      expect(notifier.state.saveIncompatible, isFalse);
    },
  );

  test(
    'drifted save with an anchor: cold DE resume relocates onto the choice',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'de',
      });
      final NtbProgram en = NtbParser().parseSource(_choiceEn);
      int idxOf(NtbProgram p, String id) =>
          p.instructions.indexWhere((NtbNode n) => n.param('id') == id);
      final IsarService db = IsarService.available!;

      // The script grew two lines above the choice after this save was
      // written: the stored pointer now sits on m1, but the anchor still
      // names the choice it was parked on.
      await db.saveActive(GameSaveState(
        slotId: 'active',
        episodeNumber: 1,
        partNumber: 1,
        currentSceneLabel: 'ep1_start',
        instructionPointerIndex: idxOf(en, 'm1'),
        variables: <String, dynamic>{
          ...GameSaveStateDefaults.variables,
          'pointer_node_id': 'c1',
        },
        runId: 'run_crafted',
      ));
      await db.saveThreads(ChatThreads.seed);
      await db.saveMessages('group_island', <ChatMessage>[
        ChatMessage(
          scriptMessageId: 'm1',
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'first line',
          sequenceOrder: idxOf(en, 'm1'),
          runId: 'run_crafted',
        ),
        ChatMessage(
          scriptMessageId: 'm2',
          threadId: 'group_island',
          senderId: 'maya',
          messageType: MessageType.text,
          bodyText: 'second line',
          sequenceOrder: idxOf(en, 'm2'),
          runId: 'run_crafted',
        ),
      ]);

      final ProviderContainer container = _container(choiceSources);
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await _poll(
        () => container.read(languageProvider).languageCode == 'de',
        seconds: 5,
      );
      await notifier.resume();

      await _poll(() => notifier.state.activeChoice != null);
      expect(notifier.state.saveIncompatible, isFalse);
      expect(_optionTexts(notifier),
          containsAll(<String>['bin unterwegs', 'gib mir eine Minute']),
          reason: 'drifted pointer did not relocate onto the choice');
      expect(_bodies(notifier),
          <String>['erste Zeile', 'zweite Zeile']);

      await notifier.chooseOption(notifier.state.activeChoice!.first);
      await _poll(() => _bodies(notifier).contains('dritte Zeile'));
      expect(_bodies(notifier).sublist(0, 3),
          <String>['erste Zeile', 'zweite Zeile', 'bin unterwegs']);
    },
  );

  test(
    'evidence wording re-reads in the new language on swap',
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _container(<String, String>{
        'en': _evidenceEn,
        'de': _evidenceDe,
      });
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.startNewGame();
      notifier.onUiOpen('group_island');
      await _poll(() => notifier.state.evidence.isNotEmpty);
      expect(notifier.state.evidence.single.title, 'Old chart');
      final int caseNumber = notifier.state.evidence.single.caseNumber;

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));
      await _poll(
        () => notifier.state.evidence.single.title == 'Alte Karte',
      );
      final item = notifier.state.evidence.single;
      expect(item.description, 'Eine verblichene Karte.');
      expect(item.howItWasLearned, 'Kai hat sie geschickt.');
      expect(item.caseNumber, caseNumber,
          reason: 'the exhibit keeps its number across the switch');
    },
  );
}
