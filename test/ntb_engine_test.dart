import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_expression.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

void main() {
  group('pronoun interpolation', () {
    test('maps genders to pronoun tokens', () {
      expect(PlayerGender.male.pronounThey, 'he');
      expect(PlayerGender.female.pronounThem, 'her');
      expect(PlayerGender.neutral.pronounTheir, 'their');
      expect(PlayerGender.male.broSis, 'bro');
      expect(PlayerGender.female.broSis, 'sis');
      expect(PlayerGender.neutral.broSis, 'sib');
    });

    test('profile exposes every script token', () {
      const PlayerProfile profile = PlayerProfile(
        playerName: 'Alex',
        gender: PlayerGender.female,
      );
      expect(
        profile.interpolationTokens.keys,
        containsAll(<String>['player_name', 'they', 'them', 'their', 'bro_sis']),
      );
      expect(profile.interpolationTokens['player_name'], 'Alex');
    });
  });

  group('NtbExpression', () {
    test('evaluates comparisons and booleans', () {
      final Map<String, dynamic> vars = <String, dynamic>{
        'sister_suspicious': true,
        'home_safe': false,
        'trust_kathy': 5,
        'puzzle_result': 'success',
      };
      expect(NtbExpression('sister_suspicious == true').evaluate(vars), isTrue);
      expect(
        NtbExpression('sister_suspicious == true && home_safe == false').evaluate(vars),
        isTrue,
      );
      expect(NtbExpression('trust_kathy >= 4').evaluate(vars), isTrue);
      expect(NtbExpression('trust_kathy > 6').evaluate(vars), isFalse);
      expect(NtbExpression('puzzle_result == "success"').evaluate(vars), isTrue);
      expect(NtbExpression('!home_safe').evaluate(vars), isTrue);
    });
  });

  group('NtbParser', () {
    const String source = '''
@version 1.0
@metadata title="Test Episode" episode="1"

:: start
@set trust_abigail = 7
@typing character="abigail" duration="2"
@message id="m001" chat="group_island" sender="abigail" text="hey {player_name}"

@choice id="c001"
  @reply text="hello"
    @set trust_abigail +1
    @goto next_scene
  @choice_locked id="c_prem" cost="15" text="[PREMIUM - 15 Coins] extra"
    @goto next_scene

:: next_scene
@if trust_abigail >= 8
  @message id="m002" chat="group_island" sender="abigail" text="high trust"
@else
  @message id="m003" chat="group_island" sender="abigail" text="low trust"
@endif
@delay seconds="1"
@add_evidence id="ev_test" title="Test" description="A test clue."
@end_scene title="END OF EPISODE 1"
''';

    test('builds a flat stream with scene indexing', () {
      final NtbProgram program = NtbParser().parseSource(source);
      expect(program.indexOfScene('start'), isNotNull);
      expect(program.indexOfScene('next_scene'), isNotNull);

      final Iterable<NtbNode> messages =
          program.instructions.where((NtbNode n) => n.name == 'message');
      expect(messages.length, 3);
      expect(
        program.instructions.where((NtbNode n) => n.name == 'choice').length,
        1,
      );
    });

    test('nests reply bodies under the choice', () {
      final NtbProgram program = NtbParser().parseSource(source);
      final NtbNode choice =
          program.instructions.firstWhere((NtbNode n) => n.name == 'choice');

      expect(choice.children.length, 2);
      final NtbNode reply = choice.children.first;
      expect(reply.name, 'reply');
      expect(reply.param('text'), 'hello');
      expect(reply.children.any((NtbNode c) => c.name == 'goto'), isTrue);

      final NtbNode locked = choice.children.last;
      expect(locked.name, 'choice_locked');
      expect(locked.intParam('cost'), 15);
    });

    test('indent based block skips are correct for @if', () {
      final NtbProgram program = NtbParser().parseSource(source);
      final int ifIndex =
          program.instructions.indexWhere((NtbNode n) => n.name == 'if');
      final int end = program.blockEnd(ifIndex);

      final NtbNode afterIf = program.instructions[end];
      expect(afterIf.name, 'else');
    });

    test('a choice option without @goto is reported, not played through', () async {
      // Regression: the fallback was `blockEnd(choiceIndex)`, which skips every
      // instruction indented deeper than the @choice — i.e. the whole option
      // body. A branch without @goto therefore vanished and the story carried
      // on with the characters talking, exactly as if the choice was skipped.
      // No shipped option omits @goto, so the defect is now reported.
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@choice id="c1"
  @reply text="no jump here"
    @set flag = true
@message chat="group_island" sender="abigail" text="after"
''');

      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();

      expect(runtime.faults, isNotEmpty,
          reason: 'an option that jumps nowhere must not pass silently');
      expect(runtime.faults.first, contains('NO @goto'));
    });

    test('a choice with no available options stops instead of walking on', () async {
      // The reported bug: a choice whose every option is gated out returned
      // null while still `running`, so the index advanced by one and the story
      // continued by itself — the player's choice was skipped and the
      // characters kept talking.
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@message chat="group_island" sender="abigail" text="before"
@choice id="c_gated"
  @choice_if flag_that_is_false == true
    @reply text="never offered"
      @goto ep1_after
@message chat="group_island" sender="abigail" text="AFTER THE CHOICE"
:: ep1_after
@message chat="group_island" sender="abigail" text="tail"
''');

      final _ChoiceRuntime runtime = _ChoiceRuntime();
      final NtbInterpreter interpreter =
          NtbInterpreter(program: program, runtime: runtime);
      await interpreter.run();

      // Nothing past the unanswered choice may be delivered.
      final List<String> bodies = runtime.messages
          .map((ChatMessage m) => m.bodyText)
          .toList();
      expect(bodies, isNot(contains('AFTER THE CHOICE')));
      expect(bodies, isNot(contains('tail')));
      // And it must be parked, not finished: the run is waiting on the player.
      expect(interpreter.status, InterpreterStatus.paused);
      expect(runtime.faults.any((String f) => f.contains('NO AVAILABLE OPTIONS')),
          isTrue);
    });

    test('a choice reached twice without advancing stops instead of looping',
        () async {
      // A branch that jumps onto its own question would otherwise re-ask it
      // forever, which reads as a drawer that never answers.
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@choice id="c_loop"
  @reply text="back to the top"
    @goto ep1_start
''');
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      final NtbInterpreter interpreter =
          NtbInterpreter(program: program, runtime: runtime);
      await interpreter.run();

      expect(interpreter.status, InterpreterStatus.paused);
      expect(runtime.choices, lessThan(4),
          reason: 'the walk must not keep re-asking the same choice');
    });

    test('an unresolvable @goto is reported as a fault', () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@goto nowhere_at_all
@message chat="group_island" sender="abigail" text="unreachable"
''');
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();
      expect(runtime.faults, isNotEmpty,
          reason: 'a dangling jump must not fail silently');
    });

    test('captures metadata and ignores comments', () {
      final NtbParser parser = NtbParser();
      parser.parseSource('${source}\n@comment ignored line\n');
      expect(parser.metadata['title'], 'Test Episode');
      expect(
        parser.metadata.containsKey('comment'),
        isFalse,
      );
    });
  });

  group('chat thread seed', () {
    test('has the nine documented threads', () {
      expect(ChatThreads.seed.length, 9);
      expect(
        ChatThreads.seed.map((ChatThread t) => t.threadId).toList(),
        <String>[
          'group_island',
          'dm_abigail',
          'dm_beatrice',
          'dm_jessica',
          'dm_maya',
          'dm_kathy',
          'dm_kai',
          'dm_mom',
          'dm_sister',
        ],
      );
    });
  });
}

/// Minimal runtime for interpreter-level tests: records messages, answers every
/// choice with its first option, and collects script faults.
class _ChoiceRuntime implements NtbRuntime {
  final List<ChatMessage> messages = <ChatMessage>[];
  final List<String> faults = <String>[];
  int choices = 0;

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async {
    choices++;
    return options.isEmpty ? null : options.first;
  }

  @override
  Future<void> waitForPlayerInput(String prompt) async {}

  @override
  void onFault(String message) => faults.add(message);

  @override
  void onMessage(ChatMessage message) => messages.add(message);

  @override
  void onThreadUpdate(
    String threadId, {
    ThreadStatus? status,
    ChatMessage? message,
    String? typingCharacter,
  }) {}

  @override
  void onDatabaseLookup(String query) {}

  @override
  void onNotification({
    required String threadId,
    required String senderName,
    required String text,
  }) {}

  @override
  void onUiOpen(String threadId) {}

  @override
  void onEnvironment({
    String? time,
    String? location,
    String? weather,
    String? network,
  }) {}

  @override
  void onEvidence(EvidenceItem item) {}

  @override
  void onReaction({
    required String threadId,
    required String targetMessageId,
    required String senderId,
    required String emoji,
  }) {}

  @override
  void onSound(String file) {}

  @override
  void onMusic(String file, {bool loop = true, double volume = 0.5}) {}

  @override
  void onStopMusic({double fadeOut = 1}) {}

  @override
  void onVibration(String pattern) {}

  @override
  void onCameraEffect(String effect, double duration) {}

  @override
  void onShowText(String text, double duration) {}

  @override
  void onFade({required bool toBlack, double duration = 1}) {}

  @override
  void onNetwork({String? request, String? response}) {}

  @override
  void onCheckpoint({
    required int instructionPointer,
    required String sceneLabel,
    bool force = false,
  }) {}

  @override
  void onAchievement(String id, String title, String description) {}

  @override
  void onEndScene(String title, String? nextEpisode) {}

  @override
  Future<String> onLaunchHackingTool({
    required String puzzleId,
    required String difficulty,
    required String targetFile,
  }) async =>
      'success';

  @override
  Future<bool?> requestPremiumUnlock({
    required String choiceId,
    required int cost,
    required String text,
  }) async =>
      true;

  @override
  bool get isMuted => true;

  @override
  PlayerProfile get profile =>
      const PlayerProfile(playerName: 'Tester', gender: PlayerGender.neutral);

  @override
  String get currentTime => '00:00';

  @override
  String interpolate(String text) => text;
}
