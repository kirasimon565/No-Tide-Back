import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStore store;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = await LocalStore.open();
  });

  setUp(() async {
    await store.wipe();
  });

  test('legacy unowned story data is not assigned to the first account', () async {
    await store.writeThreads(<Map<String, dynamic>>[
      <String, dynamic>{'owner': 'legacy'},
    ]);
    await store.writeMessages('group_island', <Map<String, dynamic>>[
      <String, dynamic>{'body': 'legacy history'},
    ]);

    await store.activateAccount('account-a');

    expect(store.activeAccountUid, 'account-a');
    expect(store.readThreads(), isEmpty);
    expect(store.readMessages('group_island'), isEmpty);
  });

  test('story data is parked and restored independently for each account',
      () async {
    await store.activateAccount('account-a');
    await store.writeThreads(<Map<String, dynamic>>[
      <String, dynamic>{'owner': 'A'},
    ]);
    await store.writeMessages('group_island', <Map<String, dynamic>>[
      <String, dynamic>{'body': 'account A'},
    ]);
    await store.writeEvidence(<Map<String, dynamic>>[
      <String, dynamic>{'owner': 'A'},
    ]);
    await store.writeProfile(<String, dynamic>{'playerName': 'A'});
    await store.writeInboxLastMedia(<String, dynamic>{'group_island': 'A.jpg'});
    await store.writeSave('active', <String, dynamic>{'owner': 'A'});

    await store.activateAccount('account-b');
    expect(store.readThreads(), isEmpty);
    expect(store.readMessages('group_island'), isEmpty);
    expect(store.readEvidence(), isEmpty);
    expect(store.readProfile(), isNull);
    expect(store.readInboxLastMedia(), isEmpty);
    expect(store.readSave('active'), isNull);

    await store.writeThreads(<Map<String, dynamic>>[
      <String, dynamic>{'owner': 'B'},
    ]);
    await store.writeMessages('group_island', <Map<String, dynamic>>[
      <String, dynamic>{'body': 'account B'},
    ]);

    await store.activateAccount('account-a');
    expect(store.readThreads().single['owner'], 'A');
    expect(store.readMessages('group_island').single['body'], 'account A');
    expect(store.readEvidence().single['owner'], 'A');
    expect(store.readProfile()?['playerName'], 'A');
    expect(store.readInboxLastMedia()['group_island'], 'A.jpg');
    expect(store.readSave('active')?['owner'], 'A');

    await store.activateAccount('account-b');
    expect(store.readThreads().single['owner'], 'B');
    expect(store.readMessages('group_island').single['body'], 'account B');
  });

  test('removed active saves are pruned from the parked snapshot', () async {
    await store.activateAccount('account-a');
    await store.writeSave('save_slot_1', <String, dynamic>{'old': true});
    await store.activateAccount('account-b');
    await store.activateAccount('account-a');
    expect(store.readSave('save_slot_1'), isNotNull);

    await store.deleteSave('save_slot_1');
    await store.activateAccount('account-b');
    await store.activateAccount('account-a');

    expect(store.readSave('save_slot_1'), isNull,
        reason: 'a deleted save must not return from a stale parked snapshot');
  });

  test('economy flags are account-scoped and concurrent updates are merged',
      () async {
    await Future.wait<void>(<Future<void>>[
      store.setAccountFlag('account-a', 'coins', 120),
      store.setAccountFlag('account-a', 'purchases.verified', <String, Object?>{
        'order-a': <String, Object?>{'coins': 100},
      }),
      store.setAccountFlag('account-b', 'coins', 5),
    ]);

    expect(store.readAccountFlag('account-a', 'coins'), 120);
    expect(store.readAccountFlag('account-a', 'purchases.verified'), isA<Map>());
    expect(store.readAccountFlag('account-b', 'coins'), 5);
    expect(store.readAccountFlags('account-a').keys,
        containsAll(<String>['coins', 'purchases.verified']));
  });

  test('concurrent app preference updates are merged', () async {
    await Future.wait<void>(<Future<void>>[
      store.setFlag('sfxMuted', true),
      store.setFlag('musicMuted', true),
    ]);

    expect(store.readFlag('sfxMuted'), isTrue);
    expect(store.readFlag('musicMuted'), isTrue);
  });

  test('a deletion retry marker stays with its account until local cleanup',
      () async {
    await store.markAccountDeletionPending('account-a');
    expect(store.isAccountDeletionPending('account-a'), isTrue);

    await store.activateAccount('account-b');
    expect(store.isAccountDeletionPending('account-b'), isFalse);
    expect(store.isAccountDeletionPending('account-a'), isTrue);

    await store.clearAccount('account-a');
    expect(store.isAccountDeletionPending('account-a'), isFalse);
  });

  test('deleting one account keeps other parked accounts and app settings',
      () async {
    await store.setFlag('onboarded', true);
    await store.activateAccount('account-a');
    await store.writeProfile(<String, dynamic>{'playerName': 'A'});
    await store.setAccountFlag('account-a', 'coins', 100);

    await store.activateAccount('account-b');
    await store.writeProfile(<String, dynamic>{'playerName': 'B'});
    await store.setAccountFlag('account-b', 'coins', 200);

    await store.activateAccount('account-a');
    await store.clearAccount('account-a');

    expect(store.activeAccountUid, isNull);
    expect(store.readProfile(), isNull);
    expect(store.readAccountFlag('account-a', 'coins'), isNull);
    expect(store.isOnboarded, isTrue);

    await store.activateAccount('account-b');
    expect(store.readProfile()?['playerName'], 'B');
    expect(store.readAccountFlag('account-b', 'coins'), 200);
  });
}
