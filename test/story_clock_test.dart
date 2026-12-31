import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A scene's messages must be stamped inside the scene.
///
/// Reported by a tester: they were reading Jessica's private chat "from 12 until 3:00
/// am" while the group chat, at 2 am, was reporting her missing. They were right, and
/// the cause was arithmetic rather than authorship: every bubble added a flat two
/// minutes, so part 3 — which anchors `12:04 AM` and plays 107 bubbles — reached
/// **03:38 AM**. The script says the scene lasts eighteen minutes. Nothing in the
/// writing put a conversation at 3 am; the clock did.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  group('the window fits the scene to its anchors', () {
    test('a prose environment label clears the numeric clock window', () async {
      const String source = '''
@environment time="07:42 AM"
@environment time="Morning"
''';
      final NtbProgram program = NtbParser().parseSource(source);
      final NtbInterpreter interpreter = NtbInterpreter(
        program: program,
        runtime: _SilentRuntime(),
        paceMultiplier: 10000,
      );

      await interpreter.run();

      expect(interpreter.sceneWindow, isNull,
          reason: 'Morning is a scene label, not a clock anchor');
    });

    test('a long scene is compressed, not stretched', () {
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '12:04 AM',
        messageCount: 107,
        nextAnchor: '12:22 AM',
      );
      // 18 minutes over 107 bubbles: about ten seconds a bubble, and the last one
      // is still before 12:22.
      final DateTime last = StoryClock.parse(window.stampAt(107))!;
      expect(last.isBefore(StoryClock.parse('12:22 AM')!), isTrue);
      expect(last.isAfter(StoryClock.parse('12:04 AM')!), isTrue);
    });

    test('a short scene reads at a human pace', () {
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '12:41 AM',
        messageCount: 12,
        nextAnchor: '01:03 AM',
      );
      final DateTime first = StoryClock.parse(window.stampAt(1))!;
      final DateTime last = StoryClock.parse(window.stampAt(12))!;
      // 22 minutes over 12 bubbles is just under two minutes each — a human pace,
      // and it still fits.
      expect(window.step, const Duration(seconds: 110));
      expect(last.difference(first).inSeconds, greaterThan(60));
      expect(last.isBefore(StoryClock.parse('01:03 AM')!), isTrue);
    });

    test('a scene that crosses midnight is not clamped onto its own anchor', () {
      // Part 2 ends at 11:52 PM and part 3 opens at 12:04 AM, which is an *earlier*
      // DateTime. Taken literally the ceiling sat before the scene and every bubble was
      // pinned to the anchor — all 88 messages of that scene read 11:52 PM.
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '11:52 PM',
        messageCount: 88,
        nextAnchor: '12:04 AM',
      );
      // Compared as *text*, because that is what the screen shows and all it shows. A
      // stamp carries no date, so `parse('12:03 AM')` is earlier than
      // `parse('11:52 PM')` — comparing the re-parsed values across midnight is
      // meaningless, and an assertion that does it is testing the parser, not the clock.
      expect(window.stampAt(1), '11:52 PM');
      expect(window.stampAt(88), '12:03 AM');
      expect(window.stampAt(88), isNot(window.stampAt(1)),
          reason: 'the scene used to stamp all 88 lines at 11:52 PM');
      expect(window.endsAt, StoryClock.parse('12:04 AM')!.add(const Duration(days: 1)));
    });

    test('no stamp ever reaches the next anchor', () {
      // The cap matters more than the step: a message count the script understates
      // must not let a bubble claim the next scene had started.
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '11:52 PM',
        messageCount: 4,
        nextAnchor: '11:54 PM',
      );
      for (int i = 1; i <= 40; i++) {
        expect(
          StoryClock.parse(window.stampAt(i))!.isBefore(
            StoryClock.parse('11:54 PM')!,
          ),
          isTrue,
          reason: 'bubble $i ran past the anchor',
        );
      }
    });

    test('a scene too thin for its gap does not put eight minutes between lines',
        () {
      // Part 1: 03:15 PM → 06:40 PM with 25 bubbles. Fitting 205 minutes across 25
      // lines gives 8m12s each, and two text bubbles eight minutes apart is not a
      // conversation — it is two people in different rooms. The pace wins and the
      // scene ends early; the next anchor is a jump anyway.
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '03:15 PM',
        messageCount: 25,
        nextAnchor: '06:40 PM',
      );
      expect(window.step, StoryClock.maxStep);
      final DateTime last = StoryClock.parse(window.stampAt(25))!;
      expect(last.isBefore(StoryClock.parse('06:40 PM')!), isTrue);
    });

    test('a scene with more messages than minutes still moves forward', () {
      // 107 bubbles in 18 minutes is a plausible burst of panic typing, but not if
      // the clock freezes: adjacent bubbles must still differ.
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '12:04 AM',
        messageCount: 107,
        nextAnchor: '12:22 AM',
      );
      // 18 minutes over 107 bubbles is ten seconds each. The stamp is shown to the
      // minute, so several bubbles legitimately share one — that is what a burst of
      // panicked typing looks like, and it is not the old bug. What must be true is
      // that the scene *moves*, and stays inside its own eighteen minutes.
      expect(window.step, const Duration(seconds: 10));
      expect(window.step, greaterThanOrEqualTo(StoryClock.minStep));
      expect(window.step, lessThanOrEqualTo(StoryClock.maxStep));
      final DateTime first = StoryClock.parse(window.stampAt(1))!;
      final DateTime last = StoryClock.parse(window.stampAt(107))!;
      expect(last.isAfter(first), isTrue);
      expect(last.difference(first).inMinutes, greaterThanOrEqualTo(15));
      expect(last.isBefore(StoryClock.parse('12:22 AM')!), isTrue);
    });

    test('the last scene of the episode is bounded too', () {
      // Nothing follows the finale, so there is no next anchor to contradict it —
      // which is exactly why it drifted furthest (part 3: 12:22 → 04:22).
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '01:03 AM',
        messageCount: 51,
      );
      expect(window.cap, StoryClock.parse('01:03 AM')!.add(StoryClockWindow.episodeEnd));
      // Far more messages than the finale has: the cap holds, one minute short.
      final DateTime last = StoryClock.parse(window.stampAt(400))!;
      expect(last.isBefore(window.cap!), isTrue);
      expect(window.endsAt!.difference(last), const Duration(minutes: 1));
    });

    test('a short scene never stamps a bubble before the one above it', () {
      // Kai's first conversation: five messages between 03:15 PM and 06:40 PM, so the
      // pace is four minutes and the scene opens with the five-minute conversation gap.
      // The opening was once added to line one only, which put line two at 03:23 — a
      // minute *before* the 03:24 line above it, in the first DM of the game.
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '03:15 PM',
        messageCount: 5,
        nextAnchor: '06:40 PM',
      );
      // Line one opens the conversation (`sceneChanged`), the rest belong to it.
      final DateTime first = StoryClock.parse(window.stampAt(1, sceneChanged: true))!;
      final DateTime second = StoryClock.parse(window.stampAt(2))!;
      final DateTime last = StoryClock.parse(window.stampAt(5))!;

      expect(StoryClock.format(first), '03:24 PM');
      expect(second.isAfter(first), isTrue,
          reason: 'line two cannot predate line one');
      expect(last.isAfter(second), isTrue);
      expect(last.isBefore(StoryClock.parse('06:40 PM')!), isTrue);
      expect(first.isAfter(StoryClock.parse('03:15 PM')!), isTrue,
          reason: 'the scene opens after its own anchor');
    });

    test('a resume mid-scene continues the window instead of restarting it', () {
      final StoryClockWindow window = StoryClock.windowFor(
        anchor: '12:04 AM',
        messageCount: 20,
        nextAnchor: '12:24 AM',
      );
      // The first bubble of a resumed run is stamped where the scene's eleventh
      // was, not back at the anchor — otherwise a player who closed the app
      // mid-scene would watch the clock go backwards.
      final StoryClockWindow resumed =
          StoryClockWindow(start: window.start, step: window.step, cap: window.cap, floorLast: 10);
      expect(resumed.stampAt(1), window.stampAt(11));
    });
  });

  group('the real episode', () {
    test('every scene stays between its own anchors', () async {
      // The whole installed script, parsed the way the game parses it. This is the
      // assertion the tester's report amounts to: no scene may run into the next
      // scene's time.
      final NtbProgram program = await NtbParser().parseEpisode(
        files: AppConfig.allScripts,
      );
      final List<String> errors = <String>[];
      int checked = 0;

      for (int i = 0; i < program.instructions.length; i++) {
        final NtbNode node = program.instructions[i];
        if (node.name != 'environment' || !node.has('time')) continue;
        final StoryClockWindow? window = windowForAt(program, i);
        if (window == null || window.start == null || window.cap == null) continue;
        checked++;
        // Walk the scene's own messages and stamp each one in order.
        int n = 0;
        for (int j = i + 1; j < program.instructions.length; j++) {
          final NtbNode inner = program.instructions[j];
          if (inner.name == 'environment' && inner.has('time')) break;
          if (inner.partNumber != node.partNumber) break;
          if (inner.name != 'message' &&
              inner.name != 'image' &&
              inner.name != 'audio' &&
              inner.name != 'video' &&
              inner.name != 'notification') {
            continue;
          }
          n++;
          DateTime at = StoryClock.parse(window.stampAt(n))!;
          // A stamp has no date. A scene that runs past midnight produces stamps that
          // re-parse onto the previous day, so put them back on the window's day before
          // comparing against its ceiling.
          if (window.start != null && at.isBefore(window.start!)) {
            at = at.add(const Duration(days: 1));
          }
          if (!at.isBefore(window.endsAt!)) {
            errors.add('${node.param('time')} bubble $n reached '
                '${StoryClock.format(at)}, past ${StoryClock.format(window.endsAt!)}');
          }
        }
      }

      expect(checked, greaterThan(5),
          reason: 'the walk must have found the episode\'s anchors');
      expect(errors, isEmpty, reason: errors.take(5).join('\n'));

      // And explicitly: the last scene of a part is bounded by the *next part's*
      // first anchor. Part 1's finale had no ceiling before this, and ran past
      // the 08:12 AM that opens part 2's morning (the hacking scene runs
      // overnight into it; 11:24 PM is that evening).
      final int p1Finale = program.instructions.indexWhere(
        (NtbNode n) => n.name == 'environment' && n.param('time') == '10:48 PM',
      );
      expect(p1Finale, greaterThanOrEqualTo(0));
      final StoryClockWindow finale = windowForAt(program, p1Finale)!;
      // Compared as a clock face: the cap is day-rolled onto the next day.
      expect(StoryClock.format(finale.cap!), '08:12 AM',
          reason: 'the ceiling is part 2\'s morning anchor, not the end of part 1');
    });

    test('the authored anchors move forward, part after part', () async {
      // Every guarantee above rests on this: the anchors are the ceiling *and* the next
      // floor. A part whose first `@environment` is earlier than the previous part's last
      // would make the window's cap sit before its start, and the clock would run
      // backwards by design. This is the check to keep when episode 2 lands.
      final NtbProgram program = await NtbParser().parseEpisode(
        files: AppConfig.allScripts,
      );
      final List<String> times = program.instructions
          .where((NtbNode n) =>
              n.name == 'environment' &&
              StoryClock.parse(n.param('time')) != null)
          .map((NtbNode n) => n.param('time'))
          .toList();
      expect(times.length, greaterThan(5));

      DateTime? previous;
      for (final String time in times) {
        DateTime current = StoryClock.parse(time)!;
        if (previous != null) {
          // Episode 1 spans several days (arrival day, the next morning and night,
          // the day after, then Episode 2's dawn): after midnight the wall clock
          // wraps, so a jump backwards by hours is a genuine roll-over, while a
          // small one is a script that states its scenes out of order. A morning
          // anchor to the same day's late night is legitimately ~15 hours, so the
          // bound is 18 hours rather than half a day.
          // Roll until after the previous anchor: Episode 1 crosses midnight
          // several times, so one roll is not enough by the third day.
          while (!current.isAfter(previous)) {
            current = current.add(const Duration(days: 1));
          }
          final Duration step = current.difference(previous);
          expect(step.inMinutes, greaterThan(0),
              reason: '$time does not move forward from the anchor before it');
          expect(step.inHours, lessThan(18),
              reason: '$time is more than 18 hours after ${StoryClock.format(previous)} '
                  '— no two authored anchors sit near a full day apart; one of them '
                  'is probably on the wrong side of midnight');
        }
        previous = current;
      }
    });

    test('a long real scene stays before its next clock anchor', () async {
      // Every shipped `@environment time=` is a numeric anchor now, so Part 1's
      // 10:48 PM finale is bounded by Part 2's 08:12 AM morning anchor.
      final NtbProgram program = await NtbParser().parseEpisode(
        files: AppConfig.allScripts,
      );
      final int anchor = program.instructions.indexWhere(
        (NtbNode n) => n.name == 'environment' && n.param('time') == '10:48 PM',
      );
      expect(anchor, greaterThanOrEqualTo(0));
      final StoryClockWindow window = windowForAt(program, anchor)!;
      // The cap is day-rolled onto the next day; compare clock faces.
      expect(StoryClock.format(window.cap!), '08:12 AM');

      int bubbles = 0;
      for (int j = anchor + 1; j < program.instructions.length; j++) {
        final NtbNode inner = program.instructions[j];
        if (inner.partNumber != program.instructions[anchor].partNumber) break;
        if (inner.name == 'environment' && inner.has('time')) break;
        if (inner.name == 'message' ||
            inner.name == 'image' ||
            inner.name == 'audio' ||
            inner.name == 'video' ||
            inner.name == 'notification') {
          bubbles++;
        }
      }
      expect(bubbles, greaterThan(20),
          reason: 'this is the long scene whose clock must be bounded');
      DateTime last = StoryClock.parse(window.stampAt(bubbles))!;
      // The finale now runs overnight toward the morning anchor, past
      // midnight, so its last stamp re-parses onto the previous day.
      if (last.isBefore(StoryClock.parse('10:48 PM')!)) {
        last = last.add(const Duration(days: 1));
      }
      expect(last.isAfter(StoryClock.parse('10:48 PM')!), isTrue);
      expect(last.isBefore(window.endsAt!), isTrue,
          reason: 'a bubble must not reach the next part\'s authored morning');
    });

    test('every shipped environment time is a numeric clock anchor', () async {
      // Prose labels ("Morning", "Later", "Night") are not clock anchors: the
      // runtime clears its scene window for them and the fallback pace then
      // restarts the clock at 08:00 AM whatever the label says — an Afternoon
      // or Night scene opening on a morning clock while the dialogue talks
      // about evening. The shipped scripts state actual times.
      final NtbProgram program = await NtbParser().parseEpisode(
        files: AppConfig.allScripts,
      );
      final List<String> prose = program.instructions
          .where((NtbNode n) =>
              n.name == 'environment' &&
              n.param('time').isNotEmpty &&
              StoryClock.parse(n.param('time')) == null)
          .map((NtbNode n) =>
              'part ${n.partNumber} line ${n.lineNumber}: "${n.param('time')}"')
          .toList();
      expect(prose, isEmpty,
          reason: 'prose @environment times found:\n${prose.join('\n')}');
    });

    test('times spoken in dialogue match the stamp on that bubble', () async {
      // A character who says "leave at seven" under an 08:xx stamp (or marks
      // 04:44 on a bubble stamped 04:50) reads as a broken clock however good
      // the interpolation is. These are the lines that state a time; the
      // bubble carrying them must carry that time (or, for a departure, that
      // hour).
      final NtbProgram program = await NtbParser().parseEpisode(
        files: AppConfig.allScripts,
      );
      final Map<String, String> stamps = stampsByMessageId(program);
      NtbNode byId(String id) => program.instructions.firstWhere(
            (NtbNode n) => n.param('id') == id,
          );

      // Departure hour: Jessica asks about the eight o'clock boat in the
      // 07:42 AM -> 08:55 AM scene, stamped in the 08 hour.
      expect(byId('m011a_8').param('text'), contains('eight'));
      expect(stamps['m011a_8'], startsWith('08:'));
      // Still in the future when spoken: lab at nine, curfew at ten.
      expect(stamps['m085_5'], '08:37 AM');
      expect(stamps['m075_8'], startsWith('09:'));
      // Beatrice's scratch marks, twelve minutes apart.
      expect(byId('ep2_p1_m055').param('text'), startsWith('04:50'));
      expect(stamps['ep2_p1_m055'], '04:50 AM');
      expect(byId('ep2_p1_m108').param('text'), contains('five o\'two'));
      expect(byId('ep2_p1_m108').param('text'), contains('twelve minutes'));
      expect(stamps['ep2_p1_m108'], '05:02 AM');
      expect(byId('ep2_p1_m195').param('text'), contains('05:30'));
      expect(stamps['ep2_p1_m195'], '05:30 AM');
      // The dock move, and the recording Kathy timestamps seven minutes
      // before her 09:11 AM bubble.
      expect(byId('ep2_p3_m135').param('text'), contains('08:46'));
      expect(stamps['ep2_p3_m135'], '08:46 AM');
      expect(byId('ep2_p4_m055').param('text'), contains('09:04'));
      expect(byId('ep2_p4_m055').param('text'), contains('seven minutes'));
      expect(stamps['ep2_p4_m055'], '09:11 AM');
    });
  });

  group('a resumed run keeps its scene', () {
    test('a run starting mid-scene still measures that scene', () async {
      // The bug's likeliest survivor: a player who closed the app mid-scene resumes
      // at an index that is *not* an anchor, so `@environment` never runs on that
      // pass. Without rebuilding the window from the enclosing anchor, every resume
      // went back to the flat per-message step — the drift, for the players who
      // stopped reading and came back later.
      const String source = '''
@environment time="12:04 AM"
@message chat="group_island" sender="abigail" text="one"
@message chat="group_island" sender="abigail" text="two"
@message chat="group_island" sender="abigail" text="three"
@message chat="group_island" sender="abigail" text="four"
@environment time="12:24 AM"
@message chat="group_island" sender="abigail" text="after"
''';
      final NtbProgram program = NtbParser().parseSource(source);
      // Resume on the third line, inside the first scene.
      final int third = program.instructions.indexWhere(
        (NtbNode n) => n.name == 'message' && n.param('text') == 'three',
      );
      expect(third, greaterThan(0));

      final _SilentRuntime runtime = _SilentRuntime();
      // The interpreter holds the window and the runtime asks it for one; the
      // construction itself is the assertion, so nothing runs.
      final NtbInterpreter interpreter =
          NtbInterpreter(program: program, runtime: runtime, startIndex: third);
      final StoryClockWindow? window = interpreter.sceneWindow;
      expect(window, isNotNull, reason: 'the window must be rebuilt on resume');
      expect(window!.start, StoryClock.parse('12:04 AM'));
      expect(window.cap, StoryClock.parse('12:24 AM'));
      // Two bubbles were delivered before the pointer, so the clock does not go
      // backwards when the run is picked up: the first new bubble is two steps past
      // the anchor.
      expect(window.floorLast, 2);
      expect(window.stampAt(1), StoryClock.format(window.start!.add(window.step * 3)));
    });
  });

  group('the runtime stamps from the scene window', () {
    test('a mid-bubble resume advances past the mirrored bubble exactly once',
        () async {
      await IsarService.instance.clearMessages();
      await IsarService.instance.saveThreads(ChatThreads.seed);

      const String source = '''
:: ep1_start
@environment time="07:42 AM"
@message id="resume_first" chat="dm_abigail" sender="abigail" text="first" delay="0" wait="0"
@message id="resume_current" chat="dm_abigail" sender="abigail" text="current" delay="0" wait="0"
@message id="resume_next" chat="dm_abigail" sender="abigail" text="next" delay="0" wait="0"
''';
      final NtbProgram program = NtbParser().parseSource(source);
      int messageIndex(String id) => program.instructions.indexWhere(
            (NtbNode node) => node.name == 'message' && node.param('id') == id,
          );
      final int firstIndex = messageIndex('resume_first');
      final int currentIndex = messageIndex('resume_current');
      final int nextIndex = messageIndex('resume_next');
      expect(firstIndex, lessThan(currentIndex));
      expect(currentIndex, lessThan(nextIndex));

      final StoryClockWindow original = StoryClock.windowFor(
        anchor: '07:42 AM',
        messageCount: 3,
      );
      final String firstStamp = original.stampAt(1, sceneChanged: true);
      final String currentStamp = original.stampAt(2);
      final String nextStamp = original.stampAt(3);
      const String runId = 'run_mid_bubble_resume';

      ChatMessage mirrored(String id, int order, String stamp, String body) =>
          ChatMessage(
            scriptMessageId: id,
            threadId: 'dm_abigail',
            senderId: 'abigail',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: order,
            inGameTimestamp: stamp,
            runId: runId,
          );
      await IsarService.instance.saveMessages('dm_abigail', <ChatMessage>[
        mirrored('resume_first', firstIndex, firstStamp, 'first'),
        mirrored('resume_current', currentIndex, currentStamp, 'current'),
      ]);
      await IsarService.instance.saveActive(
        GameSaveState.fresh.copyWith(
          runId: runId,
          currentSceneLabel: 'ep1_start',
          instructionPointerIndex: currentIndex,
          environmentTime: currentStamp,
          variables: <String, dynamic>{
            ...GameSaveState.fresh.variables,
            'current_chat': 'dm_abigail',
          },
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

      await notifier.resume(program: program);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final List<ChatMessage> messages = notifier.messagesFor('dm_abigail');
      expect(messages, hasLength(3),
          reason: 'the mirrored current bubble was duplicated on resume');
      final ChatMessage continued = messages.singleWhere(
        (ChatMessage message) => message.scriptMessageId == 'resume_next',
      );
      expect(continued.inGameTimestamp, nextStamp);
      expect(
        StoryClock.parse(continued.inGameTimestamp)!
            .isAfter(StoryClock.parse(currentStamp)!),
        isTrue,
        reason: 'the next bubble reused the timestamp of the mirrored line',
      );
      expect(container.read(gameStateProvider).unreadByThread['dm_abigail'], 1,
          reason: 'the mirrored line must not inflate the unread count');
    });

    // A plain `test`, not `testWidgets`: this drives real timers, and the
    // widget-test zone's fake clock never fires `Future.delayed`, so the run below
    // would hang until the ten-minute suite timeout. Same shape as
    // `resume_position_test`.
    test('a live run stamps inside the anchors, not past them', () async {
      // End to end: the interpreter publishes the window, `onMessage` reads it.
      // A fixture with one short scene and a far-off next anchor proves the wiring;
      // the numbers above prove the arithmetic.
      const String source = '''
@environment time="12:04 AM"
@message chat="group_island" sender="abigail" text="one"
@message chat="group_island" sender="abigail" text="two"
@message chat="group_island" sender="abigail" text="three"
@environment time="12:10 AM"
@message chat="group_island" sender="abigail" text="after the anchor"
''';
      final NtbProgram program = NtbParser().parseSource(source);

      await IsarService.instance.saveActive(
        GameSaveState.fresh.copyWith(instructionPointerIndex: 0),
      );
      final ProviderContainer container = ProviderContainer();
      final ProviderSubscription<GameScreenState> keep =
          container.listen<GameScreenState>(gameStateProvider, (_, __) {});
      addTearDown(() {
        keep.close();
        container.dispose();
      });
      final GameStateNotifier notifier = container.read(gameStateProvider.notifier);

      await notifier.resume(program: program);
      await Future<void>.delayed(const Duration(seconds: 2));

      final List<ChatMessage> group = notifier.messagesFor('group_island');
      final List<String> stamps =
          group.map((ChatMessage m) => m.inGameTimestamp).toList();
      expect(stamps, isNotEmpty);

      final DateTime ceiling = StoryClock.parse('12:10 AM')!;
      for (final String stamp in stamps) {
        final DateTime? at = StoryClock.parse(stamp);
        if (at == null) continue; // the anchor's own bubble may be exactly 12:10
        expect(at.isBefore(ceiling) || StoryClock.format(at) == '12:10 AM', isTrue,
            reason: '$stamp is past the scene that produced it');
      }
    });
  });
}

/// The stamp the runtime would give each message id, walked in file order.
///
/// Mirrors the provider's stamping (a counter reset at every anchor, a
/// conversation gap when the thread changes) over the interpreter's window
/// for the enclosing anchor. Choice branches are all walked, so a line after
/// a choice may count sibling-branch bubbles the player never saw; the
/// assertions using this helper are on lines before any choice, behind
/// equal-length branches, or clamped by the next anchor, where the count
/// cannot move the stamp.
Map<String, String> stampsByMessageId(NtbProgram program) {
  final Map<String, String> stamps = <String, String>{};
  const Set<String> bubbleTypes = <String>{
    'message',
    'image',
    'audio',
    'video',
    'notification',
  };
  StoryClockWindow? window;
  int sceneStamps = 0;
  String? lastThread;
  for (int i = 0; i < program.instructions.length; i++) {
    final NtbNode node = program.instructions[i];
    if (node.name == 'environment' && node.param('time').isNotEmpty) {
      window = windowForAt(program, i);
      sceneStamps = 0;
      lastThread = null;
      continue;
    }
    final StoryClockWindow? currentWindow = window;
    if (currentWindow == null || !bubbleTypes.contains(node.name)) continue;
    sceneStamps++;
    final bool newConversation = lastThread != node.param('chat');
    lastThread = node.param('chat');
    final String stamp =
        currentWindow.stampAt(sceneStamps, sceneChanged: newConversation);
    final String id = node.param('id');
    if (id.isNotEmpty) stamps.putIfAbsent(id, () => stamp);
  }
  return stamps;
}

/// The window the interpreter would build for the anchor at [anchorIndex].
///
/// Duplicates the interpreter's three-line measurement rather than reaching into it:
/// the point is to check the result of that measurement against the script, and a
/// test that calls the same helper proves only that the helper is consistent with
/// itself.
StoryClockWindow? windowForAt(NtbProgram program, int anchorIndex) {
  final NtbNode anchor = program.instructions[anchorIndex];
  final String time = anchor.param('time');
  if (time.isEmpty) return null;

  int end = program.instructions.length;
  String? next;
  for (int i = anchorIndex + 1; i < program.instructions.length; i++) {
    final NtbNode node = program.instructions[i];
    // The next anchor may be in the *next part*: part 1 ends at 10:48 PM and part 2
    // opens at 08:12 AM the next morning, and a scene that stops looking at the
    // file boundary has no ceiling — which is how part 1's finale used to run
    // to 01:24 AM, past part 2's
    // opening. Counting stops at the boundary (the next part counts its own
    // bubbles), but the ceiling does not.
    if (node.partNumber != anchor.partNumber) {
      end = i;
      break;
    }
    if (node.name == 'environment' && node.has('time')) {
      end = i;
      break;
    }
  }
  for (int i = anchorIndex + 1; i < program.instructions.length; i++) {
    final NtbNode node = program.instructions[i];
    final String time = node.param('time');
    if (node.name == 'environment' && StoryClock.parse(time) != null) {
      next = time;
      break;
    }
  }

  int count = 0;
  for (int i = anchorIndex; i < end; i++) {
    final NtbNode node = program.instructions[i];
    if (node.name == 'message' ||
        node.name == 'image' ||
        node.name == 'audio' ||
        node.name == 'video' ||
        node.name == 'notification') {
      count++;
    }
  }
  return StoryClock.windowFor(
    anchor: time,
    messageCount: count,
    nextAnchor: next,
  );
}

/// The minimum runtime the interpreter needs to construct and open a window.
///
/// `onChoose` is declared loosely because the constructor never calls it — the test
/// stops before running the program, which is the point: the window must exist
/// before a single line executes.
class _SilentRuntime implements NtbRuntime {
  @override
  StoryClockWindow? get sceneWindow => null;

  @override
  String get currentTime => '12:04 AM';

  @override
  bool get isMuted => true;

  @override
  PlayerProfile get profile => const PlayerProfile();

  @override
  String interpolate(String text) => text;

  @override
  void onFault(String message) {}

  @override
  void onEnvironment({
    String? time,
    String? location,
    String? weather,
    String? network,
  }) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
