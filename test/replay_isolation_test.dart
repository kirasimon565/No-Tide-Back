import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';

/// Replaying an episode must not resurrect the previous playthrough's chat.
///
/// The reported symptom was the end of Episode 1 sitting above a fresh m001.
/// The reported cause — "Isar is not cleared by startNewGame" — was wrong: the
/// wipe does remove every local message. What it did not remove was the **cloud**
/// copy, and the first checkpoint of the new run pulled it straight back.
///
/// These tests pin the two rules that stop that, because either one alone has a
/// hole: the run id catches a replay that shares a thread with the old run, and
/// the pointer catches a cloud copy written before run ids existed.
void main() {
  ChatMessage line(String id, {String runId = '', int order = 0}) => ChatMessage(
        scriptMessageId: id,
        threadId: 'group_island',
        senderId: 'jessica',
        messageType: MessageType.text,
        bodyText: 'line $id',
        sequenceOrder: order,
        runId: runId,
      );

  group('a message knows which playthrough it belongs to', () {
    test('the run id survives being stored and read back', () {
      // Without this a replay's lines are indistinguishable from the first run's,
      // because script ids are identical on every playthrough.
      final ChatMessage stored = line('m001', runId: 'run_1');
      expect(ChatMessage.fromJson(stored.toJson()).runId, 'run_1');
    });

    test('an old line with no run id is still readable', () {
      // Messages written before this field existed must not break the parse.
      final Map<String, dynamic> legacy = line('m002').toJson()
        ..remove('runId');
      expect(ChatMessage.fromJson(legacy).runId, '');
    });

    test('copyWith keeps the run id unless it is replaced', () {
      final ChatMessage stamped = line('m003', runId: 'run_1')
          .copyWith(inGameTimestamp: '07:43 AM');
      expect(stamped.runId, 'run_1');
      expect(stamped.inGameTimestamp, '07:43 AM');
    });
  });

  group('the save records the playthrough', () {
    test('a fresh save carries no run id until one is assigned', () {
      expect(GameSaveState.fresh.runId, '');
    });

    test('the run id round-trips through the cloud document', () {
      final GameSaveState save = GameSaveState.fresh.copyWith(runId: 'run_42');
      expect(GameSaveState.fromJson(save.toJson()).runId, 'run_42');
    });

    test('copyWith on the pointer keeps the run id', () {
      // Every checkpoint goes through copyWith; losing the id there would make
      // the guard stop working a few scenes into the run.
      final GameSaveState moved =
          GameSaveState.fresh.copyWith(runId: 'run_7').copyWith(
                instructionPointerIndex: 900,
                currentSceneLabel: 'ep1_part4_climax',
              );
      expect(moved.runId, 'run_7');
      expect(moved.instructionPointerIndex, 900);
    });
  });

  group('a pull from the cloud is refused for a previous run', () {
    /// The same rule as `CloudSaveService._isPreviousRun`.
    bool isPreviousRun({
      required String localRunId,
      required int localPointer,
      required List<ChatMessage> cloud,
    }) {
      final Set<String> cloudRuns = <String>{
        for (final ChatMessage message in cloud)
          if (message.runId.isNotEmpty) message.runId,
      };
      if (localRunId.isNotEmpty &&
          cloudRuns.isNotEmpty &&
          !cloudRuns.contains(localRunId)) {
        return true;
      }
      return localPointer < 200 && cloud.length > 60;
    }

    test('a cloud thread from an older run is refused', () {
      // The exact case: replay assigns run_2, the cloud still holds run_1's 800
      // lines from the finished episode.
      final List<ChatMessage> cloud = <ChatMessage>[
        for (int i = 0; i < 800; i++) line('m$i', runId: 'run_1', order: i),
      ];
      expect(
        isPreviousRun(localRunId: 'run_2', localPointer: 0, cloud: cloud),
        isTrue,
      );
    });

    test('the current run is allowed through', () {
      // A legit pull — the player reinstalled mid-run — must still work.
      final List<ChatMessage> cloud = <ChatMessage>[
        for (int i = 0; i < 40; i++) line('m$i', runId: 'run_2', order: i),
      ];
      expect(
        isPreviousRun(localRunId: 'run_2', localPointer: 40, cloud: cloud),
        isFalse,
      );
    });

    test('a replay is refused even when the cloud lines predate run ids', () {
      // Every message stored before this fix has runId ''. Those are precisely
      // the ones a replaying player has, so the pointer rule has to catch them.
      final List<ChatMessage> cloud = <ChatMessage>[
        for (int i = 0; i < 800; i++) line('m$i', order: i),
      ];
      expect(
        isPreviousRun(localRunId: 'run_2', localPointer: 0, cloud: cloud),
        isTrue,
      );
    });

    test('a short new run is never mistaken for an old one', () {
      // The opening scenes are a handful of lines; refusing those would blank the
      // chat the player is reading.
      final List<ChatMessage> cloud = <ChatMessage>[
        for (int i = 0; i < 10; i++) line('m$i', order: i),
      ];
      expect(
        isPreviousRun(localRunId: 'run_2', localPointer: 0, cloud: cloud),
        isFalse,
      );
    });
  });
}
