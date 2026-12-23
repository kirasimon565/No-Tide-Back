import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late IsarService local;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    local = await IsarService.open();
  });

  setUp(() async {
    await local.store!.wipe();
    await local.activateAccount('account-a');
    await local.saveProfile(const PlayerProfile(playerName: 'Rae'));
    await local.saveActive(
      GameSaveState.fresh.copyWith(
        variables: <String, dynamic>{'private': 'account A'},
      ),
    );
    await local.saveMessages('group_island', <ChatMessage>[
      ChatMessage(
        scriptMessageId: 'account-a-message',
        threadId: 'group_island',
        senderId: 'abigail',
        messageType: MessageType.text,
        bodyText: 'private account A history',
        sequenceOrder: 0,
      ),
    ]);
  });

  test('sign-out clears in-memory story but preserves the local account', () async {
    final ProviderContainer container = ProviderContainer();
    final ProviderSubscription<GameScreenState> keepAlive =
        container.listen<GameScreenState>(gameStateProvider, (_, __) {});
    addTearDown(() {
      keepAlive.close();
      container.dispose();
    });

    final GameStateNotifier game = container.read(gameStateProvider.notifier);
    expect(game.state.profile.playerName, 'Rae');
    expect(game.receivedMessages['group_island'], hasLength(1));

    game.clearForSignedOutAccount();

    expect(game.accountSwitchInProgress, isTrue);
    expect(game.state.profile.playerName, 'Player');
    expect(game.state.save, isNull);
    expect(game.receivedMessages, isEmpty);
    expect(local.activeAccountUid, 'account-a');
    expect(local.loadProfile().playerName, 'Rae');
    expect(local.activeSave?.variables['private'], 'account A');
    expect(local.loadMessages('group_island').single.bodyText,
        'private account A history');

    // A stale callback arriving after sign-out must not write into that account's
    // local namespace until a successful restore explicitly unlocks it.
    await game.saveProfile(const PlayerProfile(playerName: 'Wrong account'));
    expect(local.loadProfile().playerName, 'Rae');
  });
}
