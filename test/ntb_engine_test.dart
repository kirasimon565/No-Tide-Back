import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_expression.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

void main() {
  group('lines that name no thread follow the scene', () {
    // Reported with two screenshots: the DM's post-puzzle thoughts — "She wasn't
    // exaggerating…", "Zoom in. I've seen that jacket today." — appeared in
    // Sector Four / Island Group, and so did the choice that followed them,
    // underneath Abigail's own bubbles. The scene never runs `@ui open`, so
    // `current_chat` was empty and every line without a `chat=` fell through to
    // the group thread, even though the lines around it say `chat="dm_abigail"`.
    const String source = '''
:: ep1_dm_scene
@message chat="dm_abigail" sender="abigail" text="well? did it work?"
@thought text="She wasn't exaggerating."
@thought text="Zoom in. I've seen that jacket today."
@choice id="c1"
  @reply text="I fixed the frame, Abi."
    @set trust_abigail +1
    @goto ep1_after
:: ep1_after
@message chat="dm_abigail" sender="abigail" text="thank you"
''';

    test('thoughts and the choice stay in the conversation being written',
        () async {
      final NtbProgram program = NtbParser().parseSource(source);
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      final NtbInterpreter interpreter = NtbInterpreter(
        program: program,
        runtime: runtime,
      );
      await interpreter.run();

      final List<ChatMessage> thoughts = runtime.messages
          .where((ChatMessage m) => m.messageType == MessageType.thought)
          .toList();
      expect(thoughts, hasLength(2));
      expect(
        thoughts.map((ChatMessage m) => m.threadId).toSet(),
        <String>{'dm_abigail'},
        reason: 'a thought belongs to the scene, not the group',
      );
      expect(
        runtime.messages
            .where((ChatMessage m) => m.messageType == MessageType.playerReply)
            .map((ChatMessage m) => m.threadId)
            .toSet(),
        <String>{'dm_abigail'},
        reason: 'the reply must be rendered in the thread that asked for it',
      );
      expect(runtime.choiceThreads, <String>['dm_abigail']);
    });

    const String splitSource = '''
:: ep1_start
@ui open="group_island"
@message id="g1" chat="group_island" sender="maya" text="signal is dead" wait="0"
@choice id="split_choice"
  @reply text="keep the group chat open, girls"
    @goto stays_group
  @reply text="Chloe, keep Mom down in the kitchen"
    @goto to_sister
:: stays_group
@message id="g2" chat="group_island" sender="maya" text="still here" wait="0"
@goto ep1_done
:: to_sister
@message id="s1" chat="dm_sister" sender="sister" text="we are in the kitchen" wait="0"
:: ep1_done
@message id="g3" chat="group_island" sender="kathy" text="back to group" wait="0"
''';

    test('a cross-thread branch receives the reply in its own conversation',
        () async {
      final NtbProgram program = NtbParser().parseSource(splitSource);
      final _ChoiceRuntime runtime = _ChoiceRuntime()..optionIndex = 1;
      await NtbInterpreter(program: program, runtime: runtime).run();

      final List<ChatMessage> replies = runtime.messages
          .where((ChatMessage m) => m.messageType == MessageType.playerReply)
          .toList();
      expect(replies, hasLength(1));
      expect(
        replies.single.threadId,
        'dm_sister',
        reason: 'the Chloe reply belongs to Chloe DM, not the group that '
            'happened to be open when the drawer was shown',
      );
      expect(runtime.uiOpens, contains('dm_sister'));
      expect(
        runtime.messages.map((ChatMessage m) => m.bodyText),
        containsAll(<String>['we are in the kitchen', 'back to group']),
      );
    });

    test('a same-thread branch keeps the reply where the choice was asked',
        () async {
      final NtbProgram program = NtbParser().parseSource(splitSource);
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();

      final List<ChatMessage> replies = runtime.messages
          .where((ChatMessage m) => m.messageType == MessageType.playerReply)
          .toList();
      expect(replies, hasLength(1));
      expect(replies.single.threadId, 'group_island');
      expect(runtime.uiOpens, isNot(contains('dm_sister')));
    });

    test('a resolved choice checkpoints after its selected branch', () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@choice id="resume_choice"
  @reply text="yes"
    @set chose_yes = true
    @goto ep1_after
@message id="not_selected" chat="group_island" sender="maya" text="wrong branch"
:: ep1_after
@message id="after_choice" chat="group_island" sender="maya" text="after choice" wait="0"
''');
      final int choiceIndex = program.instructions
          .indexWhere((NtbNode node) => node.name == 'choice');
      final int targetIndex = program.indexOfScene('ep1_after')!;
      final _ChoiceRuntime runtime = _ChoiceRuntime();

      await NtbInterpreter(program: program, runtime: runtime).run();

      expect(runtime.checkpoints, contains(targetIndex),
          reason: 'resuming must not ask the just-answered choice again');
      expect(
        runtime.messages.map((ChatMessage message) => message.bodyText),
        contains('after choice'),
      );
      expect(runtime.messages.map((ChatMessage message) => message.bodyText),
          isNot(contains('wrong branch')));
      expect(targetIndex, isNot(choiceIndex));
    });

    test('a resumed hold checkpoints with its containing scene label', () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@message id="opening" chat="group_island" sender="maya" text="opening" wait="0"
:: ep1_later
@wait_input prompt="continue"
''');
      final int waitIndex = program.instructions
          .indexWhere((NtbNode node) => node.name == 'wait_input');
      final _ChoiceRuntime runtime = _ChoiceRuntime();

      await NtbInterpreter(
        program: program,
        runtime: runtime,
        startIndex: waitIndex,
      ).run();

      expect(runtime.checkpointScenes, <String>['ep1_later', 'ep1_later'],
          reason: 'a cold start mid-scene must not save the default scene label');
    });

    test('a tap-to-continue checkpoint advances after the tap', () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@wait_input prompt="continue"
@message id="after_tap" chat="group_island" sender="maya" text="continued" wait="0"
''');
      final int waitIndex = program.instructions
          .indexWhere((NtbNode node) => node.name == 'wait_input');
      final _ChoiceRuntime runtime = _ChoiceRuntime();

      await NtbInterpreter(program: program, runtime: runtime).run();

      expect(runtime.checkpoints, contains(waitIndex),
          reason: 'a cold start while waiting should keep the tap gate');
      expect(runtime.checkpoints, contains(waitIndex + 1),
          reason: 'a cold start after tapping must continue past the gate');
    });

    test('a solved hacking tool checkpoints the line after its paired wait',
        () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@custom action="launch_hacking_tool" puzzle_id="test" difficulty="easy" target_file="clip.mp4"
@wait_input prompt="tool resolves this"
@message id="after_tool" chat="group_island" sender="maya" text="recovered" wait="0"
''');
      final int afterTool = program.instructions
          .indexWhere((NtbNode node) => node.name == 'message');
      final _PuzzleRuntime runtime = _PuzzleRuntime(answer: 'success');

      await NtbInterpreter(program: program, runtime: runtime).run();

      expect(runtime.checkpoints, contains(afterTool),
          reason: 'resuming after a win must not replay the solved puzzle');
      expect(runtime.messages.last.bodyText, 'recovered');
    });

    test('a scene opened by a chat= line owns the choice that follows it',
        () async {
      // The reported screenshot: Kai's five messages land in his DM, then "what do you
      // say" renders over the island group with Kai in neither the chat nor the cast —
      // and the DM itself says "a choice is waiting in another conversation". The scene
      // names its thread on every line and never says `@ui open`, so the drawer was
      // inherited from whatever the *previous* scene had opened.
      const String dmScene = '''
@ui open="group_island"
@message chat="group_island" sender="maya" text="I'll send you the mockups later"
@choice id="ack_group"
  @reply text="blue and white? bold choice"
@environment time="03:15 PM"
@notification chat="dm_kai" sender="Kai" text="{player_name}? the friend on the mainland?"
@message id="k1" chat="dm_kai" sender="kai" text="{player_name}? The friend on the mainland?"
@message id="k2" chat="dm_kai" sender="kai" text="She says you're the calm one."
@message id="k3" chat="dm_kai" sender="kai" text="Weather's fine. For now."
@choice id="c009"
  @reply text="yeah, that's me. did everything go okay getting them to the island, Kai?"
    @goto after
:: after
@message chat="dm_kai" sender="kai" text="Smooth."
''';
      final NtbProgram program = NtbParser().parseSource(dmScene);
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();

      expect(runtime.choiceThreads, <String>['group_island', 'dm_kai'],
          reason: 'the second choice belongs to Kai, not to the group he is not in');
    });

    test('@ui open still wins when it is the more recent move', () async {
      // The other half of the same rule: the script walking the player into a thread
      // is the answer until a line names a different one. Without this, a scene that
      // opens a DM and then writes a `chat=` line would ask in the wrong place.
      const String source = '''
@message chat="group_island" sender="maya" text="heading up"
@ui open="dm_abigail"
@thought text="she wants to talk"
@choice id="c_after_open"
  @reply text="I'm here"
''';
      final NtbProgram program = NtbParser().parseSource(source);
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();
      expect(runtime.choiceThreads, <String>['dm_abigail']);
    });

    test('a resumed run keeps the thread it was saved in', () async {
      // A cold start begins mid-scene: no `@ui open` has run on this pass, so
      // the seed is the only thing that can say which conversation it is.
      final NtbProgram program = NtbParser().parseSource(source);
      final _ChoiceRuntime runtime = _ChoiceRuntime();
      final NtbInterpreter interpreter = NtbInterpreter(
        program: program,
        runtime: runtime,
        startIndex: program.indexOfScene('ep1_dm_scene')! + 2,
        initialThread: 'dm_abigail',
      );
      await interpreter.run();
      expect(
        runtime.messages.map((ChatMessage m) => m.threadId).toSet(),
        <String>{'dm_abigail'},
        reason: 'a resumed scene must not drift into the group thread',
      );
    });
  });

  group('Multimedia Package entitlement', () {
    test('a script @set cannot turn the pack off', () async {
      // Part 1's preamble contains `@set multimedia_package_owned = false`.
      // The runtime owns this flag based on the account's actual entitlement;
      // script data must not be able to overwrite that policy.
      final NtbInterpreter interpreter = NtbInterpreter(
        program: NtbProgram(
          instructions: <NtbNode>[
            NtbNode(
              name: 'set',
              params: const <String, String>{},
              freeArgs: 'multimedia_package_owned = false',
              children: const <NtbNode>[],
              lineNumber: 1,
              partNumber: 1,
            ),
          ],
          sceneIndex: const <String, int>{},
          partStartIndex: const <int, int>{1: 0},
        ),
        runtime: _ChoiceRuntime(),
      );
      interpreter.setMultimediaOwned(true);
      await interpreter.run();
      expect(interpreter.multimediaOwned, isTrue,
          reason: 'the script reset the included Multimedia entitlement');
    });
  });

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

    test('a choice option without @goto is reported when its siblings branch',
        () async {
      // Regression: the fallback was `blockEnd(choiceIndex)`, which skips every
      // instruction indented deeper than the @choice — i.e. the whole option
      // body. A branch without @goto therefore vanished and the story carried
      // on with the characters talking, exactly as if the choice was skipped.
      //
      // The rule is narrower now that acknowledgements are legal: if any sibling
      // in the same block jumps, this option was meant to jump too, and the
      // silence is a defect rather than a deliberate beat.
      // The unfinished option is chosen (the fake runtime picks the first), and
      // its sibling is what makes the silence a defect.
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@choice id="c1"
  @reply text="no jump here"
    @set flag = true
  @reply text="jumps somewhere"
    @goto ep1_after
:: ep1_after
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

    test('a stop requested during a parked run cannot be reset by a later run',
        () async {
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@wait_input prompt="hold"
@message chat="group_island" sender="abigail" text="must not run after teardown"
''');
      final _BlockingInputRuntime runtime = _BlockingInputRuntime();
      final NtbInterpreter interpreter =
          NtbInterpreter(program: program, runtime: runtime);

      final Future<void> running = interpreter.run();
      await runtime.entered.future;
      interpreter.requestStop();
      runtime.release.complete();
      await running;

      expect(runtime.messages, isEmpty);
      expect(interpreter.status, InterpreterStatus.paused);
      await interpreter.run();
      expect(runtime.messages, isEmpty,
          reason: 'a stopped interpreter is terminal for that instance');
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

  group('conditional directives', () {
    test('a condition keeps its operator instead of becoming an attribute', () {
      // `_splitAttributes` read `flag == true` as the attribute `flag='='` with
      // the free text `true`, so every conditional choice evaluated the bare
      // word `true`. Both halves of a `== true` / `== false` pair in the real
      // episode were therefore offered at once, which showed two contradictory
      // replies to the same message.
      final NtbParser parser = NtbParser();
      final NtbProgram program = parser.parseSource('''
:: ep1_start
@choice id="c_pair"
  @choice_if hack_1_success == true
    @reply text="I fixed the frame"
      @goto ep1_after
  @choice_if hack_1_success == false
    @reply text="the signal messed it up"
      @goto ep1_after
:: ep1_after
@if sister_suspicious == true
  @message chat="dm_sister" sender="sister" text="wipe it"
@else
  @message chat="dm_sister" sender="sister" text="goodnight"
''');
      NtbNode? conditional;
      for (final NtbNode node in program.instructions) {
        if (node.name == 'choice_if') {
          conditional ??= node;
        }
      }
      expect(conditional, isNotNull);
      expect(conditional!.freeArgs, 'hack_1_success == true');
      expect(conditional.params, isEmpty);
      expect(
        NtbExpression(conditional.freeArgs)
            .evaluate(<String, dynamic>{'hack_1_success': true}),
        isTrue,
      );
      expect(
        NtbExpression(conditional.freeArgs)
            .evaluate(<String, dynamic>{'hack_1_success': false}),
        isFalse,
      );
      for (final NtbNode node in program.instructions) {
        if (node.name == 'if') {
          expect(node.freeArgs, 'sister_suspicious == true');
        }
      }
    });

    test('only one reply of a complementary pair reaches the player', () async {
      // The player-visible symptom: two opposite answers to the same message,
      // both offered, whichever way the flag was set.
      for (final bool success in <bool>[true, false]) {
        final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@choice id="c_pair"
  @choice_if hack_1_success == true
    @reply text="I fixed the frame"
      @goto ep1_after
  @choice_if hack_1_success == false
    @reply text="the signal messed it up"
      @goto ep1_after
:: ep1_after
@message chat="group_island" sender="abigail" text="tail"
''');
        final _ChoiceRuntime runtime = _ChoiceRuntime();
        final NtbInterpreter interpreter = NtbInterpreter(
          program: program,
          runtime: runtime,
          initialVariables: <String, dynamic>{'hack_1_success': success},
        );
        await interpreter.run();
        expect(runtime.choices, 1);
        expect(runtime.lastOptionCount, 1,
            reason: 'hack_1_success=$success offered both replies');
      }
    });
  });

  group('@set assignments', () {
    test('an assignment keeps its value instead of becoming an attribute', () async {
      // `@set flag = true` is a `name=value` shape to an attribute splitter,
      // which took the `=` as the value and left the assignment empty. Every
      // one of the 37 `@set x = y` lines in the episode was dropped — including
      // the puzzle's own outcome, so the story never knew whether the frame was
      // recovered.
      final NtbProgram program = NtbParser().parseSource('''
:: ep1_start
@set hack_1_success = true
@set trust_kai = 4
@set home_safe = false
@set stress +2
@if hack_1_success == true
  @message chat="group_island" sender="abigail" text="fixed"
@else
  @message chat="group_island" sender="abigail" text="not fixed"
@endif
@if trust_kai == 4 && home_safe == false
  @message chat="group_island" sender="abigail" text="numbers landed"
@endif
''');
      for (final NtbNode node in program.instructions) {
        if (node.name != 'set') continue;
        expect(node.params, isEmpty,
            reason: 'a @set must not be split into attributes: ${node.freeArgs}');
        expect(node.freeArgs, isNot(isEmpty));
      }

      final _ChoiceRuntime runtime = _ChoiceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();
      final List<String> bodies =
          runtime.messages.map((ChatMessage m) => m.bodyText).toList();
      expect(bodies, contains('fixed'),
          reason: 'the assignment never reached the variable');
      expect(bodies, isNot(contains('not fixed')));
      expect(bodies, contains('numbers landed'));
    });

    test('the puzzle outcome drives the branch the script meant', () async {
      // The whole point of the decryption tool: the result becomes
      // `puzzle_result`, the script tests it, and the honest branch must be the
      // one that plays. Both outcomes are exercised, because the failure mode
      // was symmetric (nothing was assigned at all).
      for (final bool success in <bool>[true, false]) {
        final NtbProgram program = NtbParser().parseSource('''
:: ep1_hack
@custom action="launch_hacking_tool" puzzle_id="ep1_vid_frame_01" difficulty="easy" target_file="vid_abigail_corrupted_01.mp4"
@system_message chat="dm_abigail" text="frame 01 of 04"
@wait_input
@if puzzle_result == "success"
  @set hack_1_success = true
  @set evidence_count +1
@else
  @set hack_1_success = false
@endif
@goto ep1_result
:: ep1_result
@if hack_1_success == true
  @message chat="dm_abigail" sender="abigail" text="FRAME RECOVERED"
@else
  @message chat="dm_abigail" sender="abigail" text="PACKET LOSS"
@endif
''');
        final _PuzzleRuntime runtime = _PuzzleRuntime(answer: success ? 'success' : 'fail');
        final NtbInterpreter interpreter =
            NtbInterpreter(program: program, runtime: runtime);
        // The tool is a UI interaction: run() parks on it, then the caller
        // resumes with the result in hand — exactly what the game screen does.
        for (int i = 0; i < 8; i++) {
          await interpreter.run();
          if (interpreter.status == InterpreterStatus.awaitingPuzzle) {
            interpreter.resume();
            continue;
          }
          break;
        }

        final List<String> bodies =
            runtime.messages.map((ChatMessage m) => m.bodyText).toList();
        expect(runtime.puzzleLaunches, 1);
        expect(bodies, contains(success ? 'FRAME RECOVERED' : 'PACKET LOSS'),
            reason: 'puzzle_result=$success did not reach the branch');
        expect(
          bodies,
          isNot(contains(success ? 'PACKET LOSS' : 'FRAME RECOVERED')),
        );
      }
    });
  });

  group('chat thread seed', () {
    test('the B.H. records line is reachable, not a dead bucket', () {
      // Ten lines in episode 1 are addressed to chat="system" — the escrow
      // record, and every "MULTIMEDIA PACKAGE unlocked" notice. They used to
      // land in a bucket with no thread behind it, so the player read the crew
      // reacting to a document they had never seen. The id must resolve to a
      // real, openable thread without polluting the seeded inbox.
      final ChatThread? records = ChatThreads.byId('system');
      expect(records, isNotNull);
      expect(records!.threadId, 'system');
      expect(records.displayName, isNotEmpty);
      expect(records.isGroup, isFalse);
      expect(
        ChatThreads.seed.every((ChatThread t) => t.threadId != 'system'),
        isTrue,
        reason: 'the inbox only reveals a thread once it carries a line',
      );
      expect(
        ChatThreads.optional.map((ChatThread t) => t.threadId),
        contains('system'),
      );
    });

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
  // Episode 2 commands: concrete no-ops in the interface, but `implements`
  // does not inherit them — every hand-written fake re-declares them.
  @override
  void onHallucination(String character, double durationSeconds) {}

  @override
  void onClearHallucination() {}

  @override
  void onFloatingThought(String text) {}

  @override
  void onCharacterLocation(String character, String location, String time) {}

  final List<ChatMessage> messages = <ChatMessage>[];
  final List<String> faults = <String>[];
  final List<int> checkpoints = <int>[];
  final List<String> checkpointScenes = <String>[];
  int choices = 0;
  int lastOptionCount = 0;

  /// Which option [requestChoice] hands back (default: the first).
  int optionIndex = 0;

  /// Threads the script walked the player into via `@ui open`.
  final List<String> uiOpens = <String>[];

  /// The thread each choice was asked in, so a test can prove the drawer
  /// belongs to the conversation the scene is in.
  final List<String> choiceThreads = <String>[];

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async {
    choices++;
    lastOptionCount = options.length;
    choiceThreads.add(threadId);
    if (options.isEmpty) return null;
    final int at = optionIndex.clamp(0, options.length - 1).toInt();
    return options[at];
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
  void onPackageLocked(String part) {}

  @override
  void onNotification({
    required String threadId,
    required String senderName,
    required String text,
  }) {}

  @override
  void onUiOpen(String threadId) => uiOpens.add(threadId);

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
  }) {
    checkpoints.add(instructionPointer);
    checkpointScenes.add(sceneLabel);
  }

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
  StoryClockWindow? get sceneWindow => null;

  @override
  String interpolate(String text) => text;
}

class _BlockingInputRuntime extends _ChoiceRuntime {
  final Completer<void> entered = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<void> waitForPlayerInput(String prompt) {
    if (!entered.isCompleted) entered.complete();
    return release.future;
  }
}

/// Answers the decryption tool with a scripted outcome, so the script's
/// `@if puzzle_result == ...` branch can be asserted.
class _PuzzleRuntime extends _ChoiceRuntime {
  _PuzzleRuntime({required this.answer});

  final String answer;
  int puzzleLaunches = 0;

  @override
  Future<String> onLaunchHackingTool({
    required String puzzleId,
    required String difficulty,
    required String targetFile,
  }) async {
    puzzleLaunches++;
    return answer;
  }
}
