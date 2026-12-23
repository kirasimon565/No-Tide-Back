import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/providers/chat_threads_provider.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  setUp(() async {
    await IsarService.instance.clearMessages();
  });

  test(
    'same script id on distinct lines survives across active conversations',
    () async {
      final ProviderContainer container = _container();
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await notifier.openThread('dm_kathy');

      void deliver({
        required String id,
        required String thread,
        required int order,
        required String sender,
        required String text,
      }) {
        notifier.onMessage(
          ChatMessage(
            scriptMessageId: id,
            threadId: thread,
            senderId: sender,
            messageType: MessageType.text,
            bodyText: text,
            sequenceOrder: order,
            runId: 'run_ordering_test',
          ),
        );
      }

      // These are the Part 3 group lines: the authored script reuses m137_17 and
      // m137_18 later in the same conversation for different speakers and text.
      // The separate Part 4 DMs follow later while the Kathy route is active.
      deliver(
        id: 'm137_17',
        thread: 'group_island',
        order: 100,
        sender: 'beatrice',
        text: 'so she was outside. in the dark. alone out there',
      );
      deliver(
        id: 'm137_18',
        thread: 'group_island',
        order: 110,
        sender: 'kathy',
        text: 'courtyard gate logs every badge. checking it now',
      );
      deliver(
        id: 'm137_17',
        thread: 'group_island',
        order: 120,
        sender: 'abigail',
        text: "I'm going to cry. I'm actually going to cry right now",
      );
      deliver(
        id: 'm137_18',
        thread: 'group_island',
        order: 130,
        sender: 'maya',
        text: 'Abi. breathe. please breathe',
      );
      deliver(
        id: 'mm_p4_kathy_01_1',
        thread: 'dm_kathy',
        order: 200,
        sender: 'kathy',
        text: "I'm in Sub-Level B. There are cells down here, real cells.",
      );
      deliver(
        id: 'mm_p4_kathy_01_2',
        thread: 'dm_kathy',
        order: 210,
        sender: 'kathy',
        text: 'I saw them myself. The doors. All of them.',
      );
      deliver(
        id: 'mm_p4_kai_01_1',
        thread: 'dm_kai',
        order: 300,
        sender: 'kai',
        text: 'Island lost signal. I can see it from the boat out here.',
      );
      deliver(
        id: 'mm_p4_kai_01_2',
        thread: 'dm_kai',
        order: 310,
        sender: 'kai',
        text: 'Lights went dark. Then red. Then dark again.',
      );

      // Replaying the same source instruction from a checkpoint is still a
      // duplicate. Its id, order and run are unchanged.
      deliver(
        id: 'm137_17',
        thread: 'group_island',
        order: 120,
        sender: 'abigail',
        text: "I'm going to cry. I'm actually going to cry right now",
      );

      final List<ChatMessage> group =
          container.read(threadMessagesProvider('group_island'));
      final List<ChatMessage> kathy =
          container.read(threadMessagesProvider('dm_kathy'));
      final List<ChatMessage> kai =
          container.read(threadMessagesProvider('dm_kai'));

      expect(
        group.map((ChatMessage m) => m.threadId),
        everyElement(equals('group_island')),
      );
      expect(
        group.map((ChatMessage m) => m.sequenceOrder),
        <int>[100, 110, 120, 130],
      );
      expect(
        group.map((ChatMessage m) => m.bodyText),
        <String>[
          'so she was outside. in the dark. alone out there',
          'courtyard gate logs every badge. checking it now',
          "I'm going to cry. I'm actually going to cry right now",
          'Abi. breathe. please breathe',
        ],
      );
      expect(
        kathy.map((ChatMessage m) => m.threadId),
        everyElement(equals('dm_kathy')),
      );
      expect(
        kathy.map((ChatMessage m) => m.sequenceOrder),
        <int>[200, 210],
      );
      expect(
        kai.map((ChatMessage m) => m.threadId),
        everyElement(equals('dm_kai')),
      );
      expect(
        kai.map((ChatMessage m) => m.sequenceOrder),
        <int>[300, 310],
      );

      final List<ChatMessage> acrossThreads = <ChatMessage>[
        ...group,
        ...kathy,
        ...kai,
      ]..sort((ChatMessage a, ChatMessage b) =>
          a.sequenceOrder.compareTo(b.sequenceOrder));
      final List<DateTime> stamps = acrossThreads
          .map((ChatMessage m) => StoryClock.parse(m.inGameTimestamp)!)
          .toList();
      for (int i = 1; i < stamps.length; i++) {
        expect(
          stamps[i].isAfter(stamps[i - 1]),
          isTrue,
          reason: 'source order ${acrossThreads[i].sequenceOrder} moved the '
              'in-game clock backwards across conversations',
        );
      }
    },
  );

  test('generated package notice is ordered after the thread history', () {
    final ProviderContainer container = _container();
    final GameStateNotifier notifier =
        container.read(gameStateProvider.notifier);

    notifier.onMessage(
      ChatMessage(
        scriptMessageId: 'late_kathy_line',
        threadId: 'group_island',
        senderId: 'kathy',
        messageType: MessageType.text,
        bodyText: 'the latest line already in this thread',
        sequenceOrder: 1200,
        runId: 'run_ordering_test',
      ),
    );
    notifier.onPackageLocked('4');

    final List<ChatMessage> group =
        container.read(threadMessagesProvider('group_island'));
    expect(group, hasLength(2));
    expect(group.last.scriptMessageId, 'pkg_locked_4');
    expect(group.last.sequenceOrder, greaterThan(1200));
  });
}

ProviderContainer _container() {
  final ProviderContainer container = ProviderContainer();
  final ProviderSubscription<GameScreenState> keepAlive =
      container.listen<GameScreenState>(gameStateProvider, (_, __) {});
  addTearDown(() {
    keepAlive.close();
    container.dispose();
  });
  return container;
}
