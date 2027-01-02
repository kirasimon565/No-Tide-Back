import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';

/// A character going offline is a story beat, so it has to be visible.
///
/// Before this, `@offline` only changed the avatar's presence dot — and a player
/// reading the group chat never looks at a dot. The banner is also the thing that
/// makes the signal dropping feel like a signal dropping.
void main() {
  const String source = '''
:: scene
@message chat="group_island" sender="jessica" text="going to bed"
@offline character="jessica"
@message chat="group_island" sender="maya" text="night"
@online character="jessica"
@online character="maya"
''';

  Future<List<ChatMessage>> run() async {
    final NtbProgram program = NtbParser().parseSource(source);
    final _PresenceRuntime runtime = _PresenceRuntime();
    await NtbInterpreter(program: program, runtime: runtime).run();
    return runtime.messages;
  }

  group('a private departure stays private', () {
    test('is announced in the DM, not in the group', () async {
      // A tester could not reconcile the group panicking about a missing character while
      // the app itself announced, in that same group, that she had gone offline — status
      // stated in a room she was not in. The announcement belongs where the player is.
      const String dm = '''
@ui open="dm_jessica"
@online character="jessica"
@message chat="dm_jessica" sender="jessica" text="coming back in"
@offline character="jessica"
''';
      final NtbProgram program = NtbParser().parseSource(dm);
      final _PresenceRuntime runtime = _PresenceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();

      final List<ChatMessage> notices = runtime.messages
          .where((ChatMessage m) => m.messageType == MessageType.system)
          .toList();
      expect(notices, hasLength(1));
      expect(notices.single.threadId, 'dm_jessica',
          reason: 'the group must not be told about a private chat');
      expect(notices.single.bodyText, contains('quiet'));
    });
  });

  group('departures that happen together are said once', () {
    // The reported screenshot: the whole cast going home for the night, five `@offline`
    // lines in a row, and five grey banners stacked down the group chat — a status
    // ledger in the middle of a conversation. The status still has to change on each
    // line; only the saying is grouped.
    Future<List<ChatMessage>> runScript(String script) async {
      final NtbProgram program = NtbParser().parseSource(script);
      final _PresenceRuntime runtime = _PresenceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();
      return runtime.messages
          .where((ChatMessage m) => m.messageType == MessageType.system)
          .toList();
    }

    test('five in a row is one line, and it does not list them', () async {
      final List<ChatMessage> notices = await runScript('''
@message chat="group_island" sender="maya" text="goodnight then"
@offline character="kathy"
@offline character="maya"
@offline character="jessica"
@offline character="beatrice"
@offline character="abigail"
@environment time="03:15 PM"
''');
      expect(notices, hasLength(1));
      expect(notices.single.bodyText, 'the relay went quiet. 5 of them are offline.');
    });

    test('two in a row is one sentence', () async {
      final List<ChatMessage> notices = await runScript('''
@offline character="kathy"
@offline character="jessica"
@environment time="03:15 PM"
''');
      expect(notices, hasLength(1));
      expect(notices.single.bodyText, 'Kathy and Jessica went offline.');
    });

    test('one on its own still reads as before', () async {
      final List<ChatMessage> notices = await runScript('''
@offline character="jessica"
@message chat="group_island" sender="maya" text="night"
''');
      expect(notices, hasLength(1));
      expect(notices.single.bodyText, 'Jessica went offline.');
    });

    test('a departure separated by a real line is its own event', () async {
      // Grouping is about happening *together*, not about being nearby: a scene that
      // says something between two departures has two beats.
      final List<ChatMessage> notices = await runScript('''
@offline character="kathy"
@message chat="group_island" sender="maya" text="wait, Kathy?"
@offline character="jessica"
''');
      expect(notices, hasLength(2));
      expect(notices.first.bodyText, 'Kathy went offline.');
      expect(notices.last.bodyText, 'Jessica went offline.');
    });
  });

  group('@offline', () {
    test('drops one grey system line into the group thread', () async {
      final List<ChatMessage> messages = await run();
      final List<ChatMessage> notices = messages
          .where((ChatMessage m) => m.messageType == MessageType.system)
          .toList();

      expect(notices, hasLength(1),
          reason: 'a return to online is the reveal, not an announcement');
      expect(notices.single.bodyText, 'Jessica went offline.');
      expect(notices.single.threadId, 'group_island');
      expect(notices.single.senderId, 'system');
    });

    test('the banner is not counted as an unread message', () async {
      final NtbProgram program = NtbParser().parseSource(source);
      final _PresenceRuntime runtime = _PresenceRuntime();
      await NtbInterpreter(program: program, runtime: runtime).run();
      // A *message-shaped* thread update is what raises an unread badge and
      // rewrites the inbox preview. Presence status changes are expected and
      // harmless; the banner must not be delivered as if it were a message, or
      // every departure would light the inbox row as if Jessica had spoken.
      final int jessicaWithMessage = runtime.messageShaped
          .where((String t) => t == 'dm_jessica')
          .length;
      expect(jessicaWithMessage, 0);
      final int groupWithMessage = runtime.messageShaped
          .where((String t) => t == 'group_island')
          .length;
      expect(groupWithMessage, 2,
          reason: 'only the two real @message lines carry a preview');
    });

    test('coming back online stays silent', () async {
      // Paired with every departure often enough that announcing both would put
      // two banners on screen per beat, and "Jessica is back online." gives away
      // that she is about to type before she types it.
      final List<ChatMessage> messages = await run();
      expect(
        messages.where((ChatMessage m) => m.bodyText.contains('back online')),
        isEmpty,
      );
    });

    test('its id is derived from the line, so a replay cannot stack banners',
        () async {
      final List<ChatMessage> first = await run();
      final List<ChatMessage> second = await run();
      String idOf(List<ChatMessage> m) => m
          .firstWhere((ChatMessage x) => x.messageType == MessageType.system)
          .scriptMessageId;
      expect(idOf(first), idOf(second));
      expect(idOf(first), isNotEmpty);
    });
  });
}

class _PresenceRuntime implements NtbRuntime {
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
  final List<String> updates = <String>[];

  /// Threads updated *with a message*, which is what an inbox row reacts to.
  final List<String> messageShaped = <String>[];

  @override
  Future<NtbNode?> requestChoice(List<NtbNode> options, String threadId) async =>
      options.isEmpty ? null : options.first;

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
  }) {
    updates.add(threadId);
    if (message != null) messageShaped.add(threadId);
  }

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
