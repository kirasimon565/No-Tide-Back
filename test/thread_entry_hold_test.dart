import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

/// Reported: finishing one chat, the *next* one carried on by itself until a
/// choice — and the inbox was full of unread bursts. A chat should send one
/// line and wait to be entered.
///
/// These drive the real interpreter with the gate on (which is how the app runs
/// it) and count what actually lands in each conversation.
class _Counting implements NtbRuntime, ThreadEntryAware {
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

  /// Conversations the run parked for, in order.
  final List<String> heldFor = <String>[];

  /// Script defects the interpreter reported. A plain acknowledgement must not
  /// appear here.
  final List<String> faults = <String>[];

  /// What the player is looking at, mirroring the controller's `openThread`.
  String? open;

  /// Set when the run parks, so the held `waitForPlayerInput` can be released
  /// by "the player opening the thread".
  final Set<Completer<void>> _waiting = <Completer<void>>{};

  int countIn(String threadId) =>
      messages.where((ChatMessage m) => m.threadId == threadId).length;

  @override
  void onWaitForThreadEntry(String threadId) {
    heldFor.add(threadId);
  }

  @override
  Future<void> waitForPlayerInput(String prompt) {
    final Completer<void> completer = Completer<void>();
    _waiting.add(completer);
    return completer.future;
  }

  /// The player opens [threadId]: that is the only signal the hold needs.
  Future<void> playerOpens(String threadId) async {
    open = threadId;
    for (final Completer<void> completer in _waiting.toList()) {
      _waiting.remove(completer);
      if (!completer.isCompleted) completer.complete();
    }
    await Future<void>.delayed(Duration.zero);
  }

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
  void onNotification({
    required String threadId,
    required String senderName,
    required String text,
  }) {}

  @override
  void onUiOpen(String threadId) => open = threadId;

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
  void onPackageLocked(String part) {}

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
  void onDatabaseLookup(String query) {}

  @override
  Future<bool?> requestPremiumUnlock({
    required String choiceId,
    required int cost,
    required String text,
  }) async =>
      true;

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async =>
      options.first;

  @override
  bool get isMuted => false;

  @override
  PlayerProfile get profile => const PlayerProfile(playerName: 'Rae');

  @override
  String get currentTime => '07:42 AM';

  @override
  StoryClockWindow? get sceneWindow => null;

  @override
  String interpolate(String text) => text;

  @override
  void onFault(String message) => faults.add(message);

}

const String _script = r'''
@version 1
:: start
@ui open="group_island"
@message id="g1" chat="group_island" sender="abigail" text="first in the group"
@message id="g2" chat="group_island" sender="maya" text="second in the group"
@message id="g3" chat="group_island" sender="maya" text="third in the group"
@message id="d1" chat="dm_jessica" sender="jessica" text="a private line"
@message id="d2" chat="dm_jessica" sender="jessica" text="another private line"
@message id="d3" chat="dm_jessica" sender="jessica" text="a third private line"
@message id="g4" chat="group_island" sender="abigail" text="back to the group"
@end_scene
''';

/// Starts the run the way the controller does: fire and forget, because `run()`
/// parks on player input and awaiting it would hang the test exactly the way
/// awaiting it in the app would hang the app.
Future<void> _drive(NtbInterpreter interpreter) async {
  unawaited(interpreter.run());
  // Let the microtasks and the collapsed pacing run out.
  for (int i = 0; i < 40; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('an unread conversation gets one line, then the run waits for you',
      () async {
    final NtbProgram program = NtbParser().parseSource(_script);
    final _Counting runtime = _Counting();
    final NtbInterpreter interpreter = NtbInterpreter(
      program: program,
      runtime: runtime,
      paceMultiplier: 10000,
    )..deliversOnlyWhenRead = true;
    // What `openThread` does in the app: tell the interpreter where the player
    // is. Nothing else in this test stands in for the controller.
    interpreter.activeThread = 'group_island';

    await _drive(interpreter);

    // The group is being read, so it runs. Jessica's DM is not, so one line
    // arrives and the story stops there.
    expect(runtime.countIn('group_island'), greaterThan(0));
    expect(
      runtime.countIn('dm_jessica'),
      1,
      reason: 'an unread thread should get one line, not a burst: '
          '${runtime.messages.map((ChatMessage m) => '${m.threadId}:${m.bodyText}').toList()}',
    );
    expect(runtime.heldFor, contains('dm_jessica'));
    expect(interpreter.status, InterpreterStatus.awaitingInput);
  });

  test('the held conversation finishes once the player walks into it',
      () async {
    final NtbProgram program = NtbParser().parseSource(_script);
    final _Counting runtime = _Counting();
    final NtbInterpreter interpreter = NtbInterpreter(
      program: program,
      runtime: runtime,
      paceMultiplier: 10000,
    )..deliversOnlyWhenRead = true;
    // What `openThread` does in the app: tell the interpreter where the player
    // is. Nothing else in this test stands in for the controller.
    interpreter.activeThread = 'group_island';

    await _drive(interpreter);
    expect(runtime.countIn('dm_jessica'), 1);

    interpreter.activeThread = 'dm_jessica';
    interpreter.notePlayerEnteredThread('dm_jessica');
    await runtime.playerOpens('dm_jessica');
    await _drive(interpreter);

    expect(runtime.countIn('dm_jessica'), greaterThan(1),
        reason: 'the rest of the conversation should arrive once it is read');
  });

  test('a reply with no @goto says its piece and the chat continues', () async {
    // The shape every messaging game uses and this engine refused: a cheap
    // acknowledgement between two question beats. It used to be reported as a
    // script fault, which is why the scripts only ever dared to ask the player
    // something once every few dozen bubbles.
    const String script = r'''
:: start
@message id="a1" chat="dm_maya" sender="maya" text="are you up"
@choice id="c1"
  @reply text="yeah, barely"
  @reply text="what's wrong"
@message id="a2" chat="dm_maya" sender="maya" text="something is happening at the dock"
@choice id="c2"
  @reply text="call me"
  @reply text="stay where you are"
@message id="a3" chat="dm_maya" sender="maya" text="too late for that"
@end_scene
''';
    final NtbProgram program = NtbParser().parseSource(script);
    final _Counting runtime = _Counting();
    final NtbInterpreter interpreter = NtbInterpreter(
      program: program,
      runtime: runtime,
      paceMultiplier: 10000,
    );
    interpreter.activeThread = 'dm_maya';

    await _drive(interpreter);

    final List<String> bodies = runtime.messages
        .where((ChatMessage m) => m.threadId == 'dm_maya')
        .map((ChatMessage m) => m.bodyText)
        .toList();
    // Both turns happened, both replies landed, and the scene reached its end
    // instead of parking on a fault.
    expect(bodies, contains('are you up'));
    expect(bodies, contains('yeah, barely'));
    expect(bodies, contains('something is happening at the dock'));
    expect(bodies, contains('too late for that'));
    expect(runtime.faults, isEmpty,
        reason: 'an acknowledgement is not a script defect: ${runtime.faults}');
  });

  test('with the gate off, pacing is unchanged', () async {
    // The four-part playthrough drives the run headlessly and relies on this.
    final NtbProgram program = NtbParser().parseSource(_script);
    final _Counting runtime = _Counting();
    final NtbInterpreter interpreter = NtbInterpreter(
      program: program,
      runtime: runtime,
      paceMultiplier: 10000,
    );
    interpreter.activeThread = 'group_island';

    await _drive(interpreter);
    expect(runtime.countIn('dm_jessica'), greaterThan(1),
        reason: 'the gate must be opt-in');
  });
}
