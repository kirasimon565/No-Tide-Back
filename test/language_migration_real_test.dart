import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/providers/app_providers.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/providers/language_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Existing-save migration against the SHIPPED scripts: an EN run parked
/// at a real choice must survive a switch to DE — live (swap) and cold
/// (relaunch) — with the choice re-presented in German, the delivered
/// history re-mapped line-for-line, alignment intact, and the story
/// continuing in German. The toy fixtures in language_migration_test
/// prove the logic; this proves it on the shapes the game actually
/// ships (locked premium options, nested @set children, @goto forks).

late NtbProgram _enProgram;
late NtbProgram _deProgram;

Future<NtbProgram> _realProgram(String lang) {
  final NtbParser parser = NtbParser(
    assetLoader: (String path) => File(path).readAsString(),
  );
  return parser.parseEpisode(files: AppConfig.allScriptsForLocale(lang));
}

ProviderContainer _realContainer() {
  return ProviderContainer(
    overrides: [
      ntbProgramProvider.overrideWith(
        (Ref ref) async {
          final String code = ref.watch(languageProvider).languageCode;
          return NtbParserResult(
            program: code == 'de' ? _deProgram : _enProgram,
            warnings: const <String>[],
            metadata: const <String, String>{},
          );
        },
      ),
    ],
  );
}

Future<void> _poll(bool Function() done, {int seconds = 30}) async {
  final Stopwatch watch = Stopwatch()..start();
  while (!done() && watch.elapsed < Duration(seconds: seconds)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Answers the visible choice the way a linear reader would: never the
/// locked option, preferring plain acknowledgements (no @goto) so the
/// drive stays on the spine of the part.
Future<void> _answer(GameStateNotifier notifier) async {
  final List<NtbNode> options = notifier.state.activeChoice!;
  bool forks(NtbNode o) =>
      o.param('goto').isNotEmpty ||
      o.children.any((NtbNode c) => c.name == 'goto');
  final NtbNode pick = options.firstWhere(
    (NtbNode o) => o.name != 'choice_locked' && !forks(o),
    orElse: () => options.firstWhere(
      (NtbNode o) => o.name != 'choice_locked',
      orElse: () => options.first,
    ),
  );
  await notifier.chooseOption(pick);
}

/// Drives the run (tapping gates, opening held threads, answering
/// choices) until [done] holds or the budget runs out.
Future<void> _driveUntil(
  GameStateNotifier notifier,
  bool Function(GameScreenState state) done,
  String what,
) async {
  final Stopwatch watch = Stopwatch()..start();
  while (watch.elapsed < const Duration(seconds: 120)) {
    final GameScreenState s = notifier.state;
    if (done(s)) return;
    if (s.puzzleRequest != null) {
      notifier.resolvePuzzle('success');
    } else if (s.waitingOnThreadId != null) {
      await notifier.openThread(s.waitingOnThreadId!);
    } else if (s.activeChoice != null && s.activeChoice!.isNotEmpty) {
      await _answer(notifier);
    } else if (s.interpreterStatus == InterpreterStatus.awaitingInput) {
      notifier.tapToContinue();
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('never reached $what: status=${notifier.state.interpreterStatus}, '
      'waiting=${notifier.state.waitingOnThreadId}, '
      'choice=${notifier.state.activeChoice?.map((NtbNode o) => o.param('text')).toList()}');
}

Map<String, NtbNode> _nodesById(NtbProgram program) {
  final Map<String, NtbNode> byId = <String, NtbNode>{};
  for (final NtbNode node in program.instructions) {
    final String id = node.param('id');
    if (id.isNotEmpty) byId.putIfAbsent(id, () => node);
  }
  return byId;
}

List<String> _optionTextsOf(NtbProgram program, String choiceId) {
  final NtbNode choice = program.instructions.firstWhere(
    (NtbNode n) => n.name == 'choice' && n.param('id') == choiceId,
  );
  final List<String> texts = <String>[];
  for (final NtbNode child in choice.children) {
    if (child.name == 'reply' || child.name == 'choice_locked') {
      texts.add(child.param('text'));
    } else if (child.name == 'choice_if') {
      // Mirror the interpreter: the option is the gated block's reply.
      for (final NtbNode inner in child.children) {
        if (inner.name == 'reply' || inner.name == 'choice_locked') {
          texts.add(inner.param('text'));
          break;
        }
      }
    }
  }
  return texts;
}

List<String> _liveOptionIds(GameStateNotifier notifier) => <String>[
      for (final NtbNode o in notifier.state.activeChoice ?? const <NtbNode>[])
        o.param('id'),
    ];

List<String> _liveOptionTexts(GameStateNotifier notifier) => <String>[
      for (final NtbNode o in notifier.state.activeChoice ?? const <NtbNode>[])
        o.param('text'),
    ];

void _expectBucketRemapped(
  GameStateNotifier notifier,
  String threadId,
  NtbProgram targetProgram,
  List<String> expectedIdPrefix,
) {
  final Map<String, NtbNode> byId = _nodesById(targetProgram);
  final List<ChatMessage> bucket = notifier.messagesFor(threadId);
  expect(
    <String>[for (final ChatMessage m in bucket) m.scriptMessageId]
        .sublist(0, expectedIdPrefix.length),
    expectedIdPrefix,
    reason: 'delivery order changed across the migration',
  );
  for (final ChatMessage message in bucket) {
    if (message.messageType == MessageType.playerReply ||
        message.messageType == MessageType.reaction) {
      continue;
    }
    final NtbNode? node = byId[message.scriptMessageId];
    if (node == null) continue;
    switch (node.name) {
      case 'image':
      case 'video':
      case 'audio':
        expect(message.mediaCaption,
            notifier.interpolate(node.param('caption')),
            reason: 'caption of ${message.scriptMessageId} not re-mapped');
      case 'message':
      case 'thought':
      case 'system_message':
        expect(message.bodyText, notifier.interpolate(node.param('text')),
            reason: 'body of ${message.scriptMessageId} not re-mapped');
      default:
        break;
    }
  }
}

String _firstMessageIdAfterScene(NtbProgram program, String label) {
  final int start = program.sceneIndex[label]!;
  for (int i = start + 1; i < program.length; i++) {
    final NtbNode node = program.instructions[i];
    if (node.name == 'message' ||
        node.name == 'image' ||
        node.name == 'video' ||
        node.name == 'audio' ||
        node.name == 'thought') {
      return node.param('id');
    }
  }
  fail('scene $label has no message');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LanguageNotifier.prefKey: 'en',
    });
    await LocalStore.open();
    await IsarService.open();
    _enProgram = await _realProgram('en');
    _deProgram = await _realProgram('de');
  });

  test(
    'real scripts: live EN->DE swap at the opening choice',
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer container = _realContainer();
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.setPace(1000);
      await notifier.startNewGame();

      final List<String> enAck = _optionTextsOf(_enProgram, 'ack_p1_a');
      await _driveUntil(
        notifier,
        (GameScreenState s) =>
            _liveOptionTexts(notifier).join('|') == enAck.join('|'),
        'the EN ack_p1_a choice',
      );
      final List<String> enPrefix = <String>[
        for (final ChatMessage m in notifier.messagesFor('group_island'))
          m.scriptMessageId,
      ];
      expect(enPrefix, isNotEmpty);

      await container
          .read(languageProvider.notifier)
          .setLanguage(const Locale('de'));

      final List<String> deAck = _optionTextsOf(_deProgram, 'ack_p1_a');
      await _poll(
        () => _liveOptionTexts(notifier).join('|') == deAck.join('|'),
      );
      expect(_liveOptionTexts(notifier), deAck,
          reason: 'the opening choice did not re-present in German');

      await notifier.chooseOption(notifier.state.activeChoice!.first);

      // Park at the next choice for a stable conversation to assert over.
      final List<String> deC001 = _optionTextsOf(_deProgram, 'c001');
      await _driveUntil(
        notifier,
        (GameScreenState s) =>
            _liveOptionTexts(notifier).join('|') == deC001.join('|'),
        'the DE c001 choice',
      );

      _expectBucketRemapped(notifier, 'group_island', _deProgram, enPrefix);

      final List<ChatMessage> bucket = notifier.messagesFor('group_island');
      final ChatMessage reply = bucket.firstWhere(
        (ChatMessage m) => m.messageType == MessageType.playerReply,
      );
      expect(reply.bodyText, deAck.first,
          reason: 'the player reply was not rendered in German');
      expect(reply.senderId, 'player');
      // The lines after the reply are German and in script order.
      final int replyAt = bucket.indexOf(reply);
      // The opening ack forks now: Abigail answers the player before Maya's
      // line resumes the scene.
      expect(bucket[replyAt + 1].scriptMessageId, 'ack_p1_a_r1_1');
      final int resumeAt = bucket
          .indexWhere((ChatMessage m) => m.scriptMessageId == 'm003');
      expect(resumeAt, greaterThan(replyAt + 1));
      expect(bucket[resumeAt].bodyText,
          notifier.interpolate(_nodesById(_deProgram)['m003']!.param('text')));
      expect(notifier.state.saveIncompatible, isFalse);
    },
  );

  test(
    'real scripts: cold EN->DE load at the premium-locked choice',
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'en',
      });
      final ProviderContainer first = _realContainer();
      final GameStateNotifier n1 = first.read(gameStateProvider.notifier);
      await n1.setPace(1000);
      await n1.startNewGame();
      await _driveUntil(
        n1,
        (GameScreenState s) =>
            _liveOptionIds(n1).contains('c006_prem'),
        'the EN c006 choice',
      );
      final List<String> enDmPrefix = <String>[
        for (final ChatMessage m in n1.messagesFor('dm_abigail'))
          m.scriptMessageId,
      ];
      expect(enDmPrefix, contains('m032_10'));
      await n1.persistNow();
      first.dispose();

      // Same install, later launch, language now German.
      SharedPreferences.setMockInitialValues(<String, Object>{
        LanguageNotifier.prefKey: 'de',
      });
      final ProviderContainer second = _realContainer();
      addTearDown(second.dispose);
      final GameStateNotifier n2 = second.read(gameStateProvider.notifier);
      await n2.setPace(1000);
      await _poll(
        () => second.read(languageProvider).languageCode == 'de',
        seconds: 5,
      );
      await n2.resume();

      await _driveUntil(
        n2,
        (GameScreenState s) =>
            _liveOptionIds(n2).contains('c006_prem'),
        'the DE c006 choice',
      );
      expect(n2.state.saveIncompatible, isFalse);
      final NtbNode deLocked = _nodesById(_deProgram)['c006_prem']!;
      expect(
        n2.state.activeChoice!
            .firstWhere((NtbNode o) => o.param('id') == 'c006_prem')
            .param('text'),
        deLocked.param('text'),
        reason: 'the locked option did not re-present in German',
      );
      _expectBucketRemapped(n2, 'dm_abigail', _deProgram, enDmPrefix);

      // Tap the locked option: with no entitlement the drawer must come
      // back (re-presented, in German); with one, the premium branch runs.
      // Either way the continuation must be German.
      final String premFirst =
          _firstMessageIdAfterScene(_deProgram, 'ep1_abigail_prem_photo');
      final String normFirst =
          _firstMessageIdAfterScene(_deProgram, 'ep1_abigail_normal');
      bool continuationArrived() => n2
          .messagesFor('dm_abigail')
          .any((ChatMessage m) =>
              m.scriptMessageId == premFirst ||
              m.scriptMessageId == normFirst);
      final NtbNode locked = n2.state.activeChoice!
          .firstWhere((NtbNode o) => o.param('id') == 'c006_prem');
      await n2.chooseOption(locked);
      await _poll(
        () => continuationArrived() || _liveOptionIds(n2).contains('c006_prem'),
        seconds: 15,
      );
      if (!continuationArrived()) {
        // Premium denied: the same choice came back. Take the free reply.
        final NtbNode free = n2.state.activeChoice!
            .firstWhere((NtbNode o) => o.name == 'reply');
        await n2.chooseOption(free);
      }
      await _poll(continuationArrived, seconds: 30);
      expect(continuationArrived(), isTrue,
          reason: 'the c006 continuation never arrived in German');
      final ChatMessage cont = n2.messagesFor('dm_abigail').firstWhere(
            (ChatMessage m) =>
                m.scriptMessageId == premFirst ||
                m.scriptMessageId == normFirst,
          );
      expect(
        cont.bodyText,
        n2.interpolate(_nodesById(_deProgram)[cont.scriptMessageId]!
            .param('text')),
        reason: 'the continuation line is not the German script line',
      );
    },
  );
}
