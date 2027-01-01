import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

/// A choice whose branches converge must not carry the wrong branch's answer
/// into the shared scene.
///
/// Reported from a playthrough: picking "don't forget the little people" at c002
/// still produced Beatrice's "I read every clause" — the answer to the *other*
/// option's question. Both branches jump to `ep1_nda_talk`, so the scene has to
/// know which one happened.
void main() {
  const String source = '''
:: c002
@choice id="c002"
  @reply text="don't forget the little people"
    @set nda_discussed = false
    @goto c002_r1
  @reply text="did any of you read the NDA?"
    @set nda_discussed = true
    @goto c002_r2

:: c002_r1
@message chat="group_island" sender="jessica" text="if I get rich, my mom comes first"
@goto ep1_nda_talk

:: c002_r2
@message chat="group_island" sender="beatrice" text="Section four is the one that worries me."
@goto ep1_nda_talk

:: ep1_nda_talk
@if nda_discussed == true
  @message chat="group_island" sender="beatrice" text="I read every clause, {player_name}."
@else
  @message chat="group_island" sender="beatrice" text="For the record, I read every clause of that NDA."
@endif
@message chat="group_island" sender="beatrice" text="No going past the fences."
''';

  Future<List<String>> runPicking(int optionIndex) async {
    final NtbProgram program = NtbParser().parseSource(source);
    final _BranchRuntime runtime = _BranchRuntime(optionIndex);
    await NtbInterpreter(program: program, runtime: runtime).run();
    return runtime.messages.map((ChatMessage m) => m.bodyText).toList();
  }

  group('c002 branches keep their own dialogue', () {
    // Option order in the source above: 0 = "don't forget the little people",
    // 1 = "did any of you read the NDA?". The first version of this test had them
    // the other way round and "passed" its failures — worth naming the indices.
    test('the "little people" branch never gets the NDA answer', () async {
      final List<String> said = await runPicking(0);
      expect(
        said.any((String line) => line.startsWith('I read every clause,')),
        isFalse,
        reason: 'Beatrice answered a question the player never asked',
      );
      expect(
        said.any((String line) => line.contains('For the record')),
        isTrue,
        reason: 'she should volunteer it instead',
      );
    });

    test('the NDA branch still gets it, as an answer', () async {
      final List<String> said = await runPicking(1);
      expect(
        said.any((String line) => line.startsWith('I read every clause,')),
        isTrue,
      );
    });

    test('both branches still reach the line after the gate', () async {
      for (final int pick in <int>[0, 1]) {
        final List<String> said = await runPicking(pick);
        expect(
          said.any((String line) => line.contains('No going past the fences')),
          isTrue,
          reason: 'option $pick fell out of the scene at the @if; '
              'emitted: ${said.join(' | ')}',
        );
      }
    });
  });
}

/// Picks [firstIndex] at the first choice, then the first option every time, so
/// a loop cannot spin forever.
class _BranchRuntime implements NtbRuntime {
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

  _BranchRuntime(this.firstIndex);

  final int firstIndex;
  int _asked = 0;
  final List<ChatMessage> messages = <ChatMessage>[];

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async {
    if (options.isEmpty) return null;
    final int pick = _asked++ == 0 ? firstIndex : 0;
    return options[pick.clamp(0, options.length - 1)];
  }

  @override
  Future<void> waitForPlayerInput(String prompt) async {}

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
  void onFault(String message) {}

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
