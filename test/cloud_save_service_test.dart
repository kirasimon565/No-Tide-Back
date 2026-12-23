import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/services/cloud_save_service.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exercises the production CloudSaveService restore and comparison paths
/// against a small in-memory Firestore surface. No test-local copy of either
/// rule is used here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late IsarService local;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    local = IsarService(await LocalStore.open());
  });

  setUp(() async {
    await LocalStore.instance!.wipe();
  });

  GameSaveState save({
    required int pointer,
    required DateTime updatedAt,
    required String owner,
    String? runId,
  }) =>
      GameSaveState.fresh.copyWith(
        slotId: 'active',
        instructionPointerIndex: pointer,
        currentSceneLabel: 'scene_$owner',
        variables: <String, dynamic>{'owner': owner},
        runId: runId ?? 'run_$owner',
        updatedAt: updatedAt,
      );

  test('restore for another account never pushes or displays the previous\n'
      "account's local save, profile, or messages", () async {
    final DateTime old = DateTime.utc(2026, 1, 1);
    await local.activateAccount('account-a');
    await local.saveActive(save(pointer: 900, updatedAt: old, owner: 'A'));
    await local.saveProfile(const PlayerProfile(playerName: 'Account A'));
    await local.saveMessages('group_island', <ChatMessage>[
      ChatMessage(
        scriptMessageId: 'a-message',
        threadId: 'group_island',
        senderId: 'abigail',
        messageType: MessageType.text,
        bodyText: 'private account A history',
        sequenceOrder: 0,
      ),
    ]);

    final GameSaveState accountBSave = save(
      pointer: 12,
      updatedAt: DateTime.utc(2026, 2, 1),
      owner: 'B',
    );
    final _FakeFirestore firestore = _FakeFirestore(<String, Map<String, dynamic>>{
      '${StoreSkus.playersCollection}/account-b': <String, dynamic>{
        FirestoreFields.activeSave: accountBSave.toJson(),
        FirestoreFields.profile:
            const PlayerProfile(playerName: 'Account B').toJson(),
      },
    });
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    await cloud.restoreInto('account-b');

    expect(local.activeAccountUid, 'account-b');
    expect(local.activeSave?.instructionPointerIndex, 12);
    expect(local.activeSave?.variables['owner'], 'B');
    expect(local.loadProfile().playerName, 'Account B');
    expect(local.loadMessages('group_island'), isEmpty);
    expect(firestore.writes, isEmpty,
        reason: 'account A progress must not be uploaded to account B');

    // Switching back restores A's local-only state rather than losing it.
    await local.activateAccount('account-a');
    expect(local.activeSave?.instructionPointerIndex, 900);
    expect(local.activeSave?.variables['owner'], 'A');
    expect(local.loadProfile().playerName, 'Account A');
    expect(local.loadMessages('group_island').single.bodyText,
        'private account A history');
  });

  test('a deletion retry activates local data without reading cloud state',
      () async {
    await local.activateAccount('account-a');
    await local.saveProfile(const PlayerProfile(playerName: 'Account A'));
    final _FakeFirestore firestore = _FakeFirestore(
      <String, Map<String, dynamic>>{
        '${StoreSkus.playersCollection}/account-a': <String, dynamic>{
          FirestoreFields.profile:
              const PlayerProfile(playerName: 'Cloud A').toJson(),
        },
      },
    );
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    await cloud.restoreInto('account-a', restoreCloud: false);

    expect(local.activeAccountUid, 'account-a');
    expect(local.loadProfile().playerName, 'Account A');
    expect(firestore.reads, isEmpty);
    expect(firestore.writes, isEmpty);
  });

  test('concurrent account restores do not interleave the active local mirror',
      () async {
    final DateTime updatedAt = DateTime.utc(2026, 2, 1);
    final GameSaveState accountASave =
        save(pointer: 10, updatedAt: updatedAt, owner: 'A');
    final GameSaveState accountBSave =
        save(pointer: 20, updatedAt: updatedAt, owner: 'B');
    final _FakeFirestore firestore = _FakeFirestore(
      <String, Map<String, dynamic>>{
        '${StoreSkus.playersCollection}/account-a': <String, dynamic>{
          FirestoreFields.activeSave: accountASave.toJson(),
          FirestoreFields.profile:
              const PlayerProfile(playerName: 'Account A').toJson(),
        },
        '${StoreSkus.playersCollection}/account-b': <String, dynamic>{
          FirestoreFields.activeSave: accountBSave.toJson(),
          FirestoreFields.profile:
              const PlayerProfile(playerName: 'Account B').toJson(),
        },
      },
    )..blockedReadPath = '${StoreSkus.playersCollection}/account-a';
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    final Future<PlayerProfile?> restoreA = cloud.restoreInto('account-a');
    await firestore.blockedReadStarted.future;
    expect(local.activeAccountUid, 'account-a');

    final Future<PlayerProfile?> restoreB = cloud.restoreInto('account-b');
    await Future<void>.delayed(Duration.zero);
    expect(
      local.activeAccountUid,
      'account-a',
      reason: 'the second restore must wait until the first account is done',
    );

    firestore.releaseBlockedRead.complete();
    await Future.wait<PlayerProfile?>(<Future<PlayerProfile?>>[
      restoreA,
      restoreB,
    ]);

    expect(local.activeAccountUid, 'account-b');
    expect(local.loadProfile().playerName, 'Account B');
    expect(local.activeSave?.variables['owner'], 'B');

    await local.activateAccount('account-a');
    expect(local.loadProfile().playerName, 'Account A');
    expect(local.activeSave?.variables['owner'], 'A');
    expect(firestore.writes, isEmpty);
  });

  test('a same-pointer local checkpoint with a later timestamp wins', () async {
    final DateTime cloudTime = DateTime.utc(2026, 3, 1, 10);
    final DateTime localTime = DateTime.utc(2026, 3, 1, 11);
    await local.activateAccount('account-a');
    await local.saveActive(
      save(
        pointer: 20,
        updatedAt: localTime,
        owner: 'local',
        runId: 'run_same',
      ),
    );

    final GameSaveState cloudSave = save(
      pointer: 20,
      updatedAt: cloudTime,
      owner: 'cloud',
      runId: 'run_same',
    );
    final _FakeFirestore firestore = _FakeFirestore(<String, Map<String, dynamic>>{
      '${StoreSkus.playersCollection}/account-a': <String, dynamic>{
        FirestoreFields.activeSave: cloudSave.toJson(),
      },
    });
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    final GameSaveState? restored = await cloud.pullActiveSave('account-a');

    expect(restored?.variables['owner'], 'local');
    final Map<String, dynamic> savedRoot =
        firestore.documents['${StoreSkus.playersCollection}/account-a']!;
    final Map<String, dynamic> savedActive = Map<String, dynamic>.from(
      savedRoot[FirestoreFields.activeSave] as Map,
    );
    final Map<String, dynamic> savedVariables = Map<String, dynamic>.from(
      savedActive['variables'] as Map,
    );
    expect(
      savedVariables['owner'],
      'local',
      reason: 'the newer local snapshot should be pushed to the cloud mirror',
    );
    expect(
      firestore.writes,
      <String>['${StoreSkus.playersCollection}/account-a'],
    );
  });

  test('a newer replay is not replaced by the previous run at a higher pointer',
      () async {
    await local.activateAccount('account-a');
    await local.saveActive(
      save(
        pointer: 2,
        updatedAt: DateTime.utc(2026, 4, 1, 12),
        owner: 'replay',
        runId: 'run_2',
      ),
    );
    final GameSaveState cloudSave = save(
      pointer: 900,
      updatedAt: DateTime.utc(2026, 4, 1, 11),
      owner: 'previous',
      runId: 'run_1',
    );
    final _FakeFirestore firestore = _FakeFirestore(<String, Map<String, dynamic>>{
      '${StoreSkus.playersCollection}/account-a': <String, dynamic>{
        FirestoreFields.activeSave: cloudSave.toJson(),
      },
    });
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    final GameSaveState? restored = await cloud.pullActiveSave('account-a');

    expect(restored?.variables['owner'], 'replay');
    final Map<String, dynamic> savedRoot =
        firestore.documents['${StoreSkus.playersCollection}/account-a']!;
    final Map<String, dynamic> savedActive = Map<String, dynamic>.from(
      savedRoot[FirestoreFields.activeSave] as Map,
    );
    expect(
      (savedActive['variables'] as Map<String, dynamic>)['owner'],
      'replay',
    );
  });

  test('an equal-pointer cloud checkpoint wins when its timestamp is later',
      () async {
    await local.activateAccount('account-a');
    await local.saveActive(
      save(
        pointer: 20,
        updatedAt: DateTime.utc(2026, 3, 1, 10),
        owner: 'local',
        runId: 'run_same',
      ),
    );
    final GameSaveState cloudSave = save(
      pointer: 20,
      updatedAt: DateTime.utc(2026, 3, 1, 11),
      owner: 'cloud',
      runId: 'run_same',
    );
    final _FakeFirestore firestore = _FakeFirestore(<String, Map<String, dynamic>>{
      '${StoreSkus.playersCollection}/account-a': <String, dynamic>{
        FirestoreFields.activeSave: cloudSave.toJson(),
      },
    });
    final CloudSaveService cloud = CloudSaveService(
      local: local,
      firestore: firestore,
    );

    final GameSaveState? restored = await cloud.pullActiveSave('account-a');

    expect(restored?.variables['owner'], 'cloud');
    expect(local.activeSave?.variables['owner'], 'cloud');
    expect(firestore.writes, isEmpty);
  });
}

class _FakeFirestore implements FirebaseFirestore {
  _FakeFirestore([Map<String, Map<String, dynamic>>? documents])
      : documents = documents ?? <String, Map<String, dynamic>>{};

  final Map<String, Map<String, dynamic>> documents;
  final List<String> reads = <String>[];
  final List<String> writes = <String>[];
  String? blockedReadPath;
  bool _hasBlockedRead = false;
  final Completer<void> blockedReadStarted = Completer<void>();
  final Completer<void> releaseBlockedRead = Completer<void>();

  Future<void> beforeRead(String path) async {
    if (path != blockedReadPath || _hasBlockedRead) return;
    _hasBlockedRead = true;
    blockedReadStarted.complete();
    await releaseBlockedRead.future;
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeCollection(this, collectionPath);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeFirestore.${invocation.memberName}');
}

class _FakeCollection implements CollectionReference<Map<String, dynamic>> {
  const _FakeCollection(this.firestore, this.path);

  final _FakeFirestore firestore;
  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? documentPath]) =>
      _FakeDocumentReference(
        firestore,
        '$path/${documentPath ?? 'generated'}',
      );

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async =>
      _FakeQuerySnapshot(<QueryDocumentSnapshot<Map<String, dynamic>>>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeCollection.${invocation.memberName}');
}

class _FakeDocumentReference implements DocumentReference<Map<String, dynamic>> {
  const _FakeDocumentReference(this.firestore, this.path);

  final _FakeFirestore firestore;
  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeCollection(firestore, '$path/$collectionPath');

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    firestore.reads.add(path);
    await firestore.beforeRead(path);
    return _FakeDocumentSnapshot(firestore, path);
  }

  @override
  Future<void> set(
    Map<String, dynamic> data, [
    SetOptions? options,
  ]) async {
    firestore.documents.putIfAbsent(path, () => <String, dynamic>{})
      ..addAll(data);
    firestore.writes.add(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeDocumentReference.${invocation.memberName}');
}

class _FakeDocumentSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  const _FakeDocumentSnapshot(this.firestore, this.path);

  final _FakeFirestore firestore;
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  bool get exists => firestore.documents.containsKey(path);

  @override
  Map<String, dynamic>? data() => firestore.documents[path];

  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      _FakeDocumentReference(firestore, path);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeDocumentSnapshot.${invocation.memberName}');
}

class _FakeQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  const _FakeQuerySnapshot(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeQuerySnapshot.${invocation.memberName}');
}
