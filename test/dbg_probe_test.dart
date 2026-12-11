import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

void main() {
  test('probe', () async {
    const String source = '''
:: scene
@message chat="group_island" sender="jessica" text="going to bed"
@offline character="jessica"
@message chat="group_island" sender="maya" text="night"
@online character="jessica"
@online character="maya"
''';
    final NtbProgram program = NtbParser().parseSource(source);
    final R r = R();
    await NtbInterpreter(program: program, runtime: r).run();
    for (final ChatMessage m in r.messages) {
      // ignore: avoid_print
      print('${m.messageType} | ${m.bodyText} | ${m.scriptMessageId}');
    }
  });
}

class R implements NtbRuntime {
  final List<ChatMessage> messages = <ChatMessage>[];
  @override Future<NtbNode?> requestChoice(List<NtbNode> o, String t) async => null;
  @override Future<void> waitForPlayerInput(String p) async {}
  @override void onMessage(ChatMessage m) => messages.add(m);
  @override void onThreadUpdate(String t, {ThreadStatus? status, ChatMessage? message, String? typingCharacter}) {}
  @override void onNotification({required String threadId, required String senderName, required String text}) {}
  @override void onUiOpen(String threadId) {}
  @override void onEnvironment({String? time, String? location, String? weather, String? network}) {}
  @override void onEvidence(EvidenceItem item) {}
  @override void onReaction({required String threadId, required String targetMessageId, required String senderId, required String emoji}) {}
  @override void onSound(String file) {}
  @override void onMusic(String file, {bool loop = true, double volume = 0.5}) {}
  @override void onStopMusic({double fadeOut = 1}) {}
  @override void onVibration(String pattern) {}
  @override void onCameraEffect(String effect, double duration) {}
  @override void onShowText(String text, double duration) {}
  @override void onFade({required bool toBlack, double duration = 1}) {}
  @override void onNetwork({String? request, String? response}) {}
  @override void onCheckpoint({required int instructionPointer, required String sceneLabel, bool force = false}) {}
  @override void onPackageLocked(String part) {}
  @override void onAchievement(String id, String title, String description) {}
  @override void onEndScene(String title, String? nextEpisode) {}
  @override Future<String> onLaunchHackingTool({required String puzzleId, required String difficulty, required String targetFile}) async => 'success';
  @override void onDatabaseLookup(String query) {}
  @override void onFault(String message) {}
  @override Future<bool?> requestPremiumUnlock({required String choiceId, required int cost, required String text}) async => true;
  @override bool get isMuted => true;
  @override PlayerProfile get profile => const PlayerProfile(playerName: 'T', gender: PlayerGender.neutral);
  @override String get currentTime => '00:00';
  @override String interpolate(String text) => text;
}
