import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';
import 'package:no_tide_back/services/backend_api.dart';
import 'package:no_tide_back/services/game_store.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/services/play_billing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exercises the client GameStore purchase, Worker-confirmation and finish code
/// with in-memory Firebase/Play/Worker fakes. No real Play order and no real
/// network call is created; the fake backend is not payment evidence or a
/// security test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String uid = 'player-account';
  late LocalStore local;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    local = await LocalStore.open();
  });

  setUp(() async {
    await local.wipe();
  });

  GameStore makeStore({
    required _FakeFirestore firestore,
    required _FakePlayBilling billing,
    BackendApi? backend,
  }) =>
      GameStore(
        auth: _FakeAuth(_FakeUser(uid)),
        firestore: firestore,
        backendApi: backend ?? _FakeBackendApi(),
        playBilling: billing,
        paidEconomyEnabledOverride: true,
      );

  test('an explicit disabled override ignores legacy cloud economy', () async {
    final _FakeFirestore firestore = _FakeFirestore()
      ..documents['players/$uid'] = <String, dynamic>{
        FirestoreFields.coins: 1200,
        FirestoreFields.multimediaUnlocked: false,
        FirestoreFields.unlockedEntitlements: <String>['multimedia'],
      };
    final GameStore store = GameStore(
      auth: _FakeAuth(_FakeUser(uid)),
      firestore: firestore,
      backendApi: _FakeBackendApi(),
      playBilling: _FakePlayBilling(
        _purchase(sku: StoreSkus.coins100, orderId: 'GPA.legacy'),
      ),
      paidEconomyEnabledOverride: false,
    );

    final Map<String, dynamic>? player = await store.fetchPlayer();

    expect(player?[FirestoreFields.coins], 0);
    expect(player?[FirestoreFields.multimediaUnlocked], isTrue);
    expect(player?[FirestoreFields.unlockedEntitlements], isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('paid purchases reach Play and grant by default', () async {
    expect(StoreSkus.paidEconomyEnabled, isTrue);
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(sku: StoreSkus.coins100, orderId: 'GPA.default-enabled'),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final _FakeBackendApi backend = _FakeBackendApi();
    final GameStore store = GameStore(
      auth: _FakeAuth(_FakeUser(uid)),
      firestore: firestore,
      backendApi: backend,
      playBilling: billing,
    );

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isTrue);
    expect(result.cloudSynced, isTrue);
    expect(billing.buyCalls, 1);
    expect(billing.finishCalls, hasLength(1));
    expect(billing.finishCalls.single.consume, isTrue);
    expect(backend.verifyCalls, 1);
    expect(backend.lastPurchaseToken, 'token-GPA.default-enabled');
    expect(backend.lastProductId, StoreSkus.coins100);
    expect(backend.lastUserId, uid);
    // The grant itself is the Worker's write; a real order must not run the
    // client's own Firestore grant transaction anymore.
    expect(firestore.transactionAttempts, 0);
  });

  test('an explicit disabled override stops before Play checkout', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(sku: StoreSkus.coins100, orderId: 'GPA.no-charge'),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = GameStore(
      auth: _FakeAuth(_FakeUser(uid)),
      firestore: firestore,
      backendApi: _FakeBackendApi(),
      playBilling: billing,
      paidEconomyEnabledOverride: false,
    );

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(result.message, contains('disabled'));
    expect(billing.buyCalls, 0);
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('sign-in bootstrap does not recreate a parent under deletion retry',
      () async {
    await local.markAccountDeletionPending(uid);
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(
      firestore: firestore,
      billing: _FakePlayBilling(_purchase(sku: StoreSkus.coins100, orderId: 'unused')),
    );

    await store.ensurePlayerDocument(_FakeUser(uid));

    expect(firestore.documentReads, 0);
    expect(firestore.documents, isEmpty);
  });

  test('coin pack is journaled, granted once by the Worker, then consumed',
      () async {
    final PlayPurchase purchase = _purchase(
      sku: StoreSkus.coins100,
      orderId: 'GPA.coin-100',
    );
    final _FakePlayBilling billing = _FakePlayBilling(purchase);
    final _FakeFirestore firestore = _FakeFirestore();
    final _FakeBackendApi backend = _FakeBackendApi();
    final GameStore store =
        makeStore(firestore: firestore, billing: billing, backend: backend);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isTrue);
    expect(result.cloudSynced, isTrue);
    expect(result.accountUid, uid);
    expect(billing.finishCalls, hasLength(1));
    expect(billing.finishCalls.single.productId, StoreSkus.coins100);
    expect(billing.finishCalls.single.consume, isTrue);
    expect(backend.verifyCalls, 1);
    expect(backend.lastPurchaseToken, 'token-GPA.coin-100');
    expect(
      firestore.transactionAttempts, 0,
      reason: 'real orders grant through the Worker, not a client transaction',
    );
    expect(
      store.purchaseIsCloudSynced(
        accountUid: uid,
        transactionId: 'GPA.coin-100',
      ),
      isTrue,
    );

    // A duplicate Play delivery uses the production idempotency path and must
    // not verify (or grant) the same order twice.
    await store.applyPurchase(
      const PurchaseResult(
        success: true,
        sku: StoreSkus.coins100,
        transactionId: 'GPA.coin-100',
        accountUid: uid,
      ),
    );
    expect(backend.verifyCalls, 1);
  });

  test('a pending Play order is neither granted nor finished', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(
        sku: StoreSkus.coins100,
        orderId: 'GPA.pending',
        state: 2,
      ),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(firestore: firestore, billing: billing);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(result.pending, isTrue);
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('UNSPECIFIED is not mistaken for checkout cancellation', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(
        sku: StoreSkus.coins100,
        orderId: 'GPA.unspecified-state',
        state: 0,
      ),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(firestore: firestore, billing: billing);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(result.cancelled, isFalse);
    expect(result.pending, isFalse);
    expect(result.message, contains('did not confirm'));
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('user cancellation comes from the checkout result', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(sku: StoreSkus.coins100, orderId: 'unused'),
      outcome: const PlayOutcome(status: 'cancelled'),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(firestore: firestore, billing: billing);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(result.cancelled, isTrue);
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('an unreadable Play state is not mislabeled as pending or granted',
      () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(
        sku: StoreSkus.coins100,
        orderId: 'GPA.unknown-state',
        state: -1,
      ),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(firestore: firestore, billing: billing);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(result.pending, isFalse);
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('Play cannot grant a different SKU than the one requested', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(sku: StoreSkus.coins500, orderId: 'GPA.wrong-sku'),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final GameStore store = makeStore(firestore: firestore, billing: billing);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isFalse);
    expect(billing.finishCalls, isEmpty);
    expect(firestore.transactionAttempts, 0);
  });

  test('a Firestore outage never debits the local balance', () async {
    final _FakeFirestore firestore = _FakeFirestore()
      ..documents['players/$uid'] = <String, dynamic>{
        FirestoreFields.coins: 25,
      };
    final GameStore store = makeStore(
      firestore: firestore,
      billing: _FakePlayBilling(_purchase(sku: StoreSkus.coins100, orderId: 'unused')),
    );
    await store.fetchPlayer();
    firestore.failTransactions = true;

    final CoinSpendResult result = await store.spendCoins(10);

    expect(result.status, CoinSpendStatus.unavailable);
    expect(result.balance, 25);
    expect(firestore.documents['players/$uid']?[FirestoreFields.coins], 25);
  });

  test('concurrent coin spends cannot overspend the Firestore balance', () async {
    final _FakeFirestore firestore = _FakeFirestore()
      ..documents['players/$uid'] = <String, dynamic>{
        FirestoreFields.coins: 15,
      };
    final GameStore store = makeStore(
      firestore: firestore,
      billing: _FakePlayBilling(_purchase(sku: StoreSkus.coins100, orderId: 'unused')),
    );
    await store.fetchPlayer();

    final List<CoinSpendResult> results = await Future.wait<CoinSpendResult>(
      <Future<CoinSpendResult>>[
        store.spendCoins(10),
        store.spendCoins(10),
      ],
    );

    expect(
      results.map((CoinSpendResult result) => result.status),
      <CoinSpendStatus>[
        CoinSpendStatus.spent,
        CoinSpendStatus.insufficientFunds,
      ],
    );
    expect(firestore.documents['players/$uid']?[FirestoreFields.coins], 5);
    expect(results.map((CoinSpendResult result) => result.balance), <int?>[5, 5]);
  });

  test('multimedia package is acknowledged rather than consumed', () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(
        sku: StoreSkus.multimediaPack,
        orderId: 'GPA.multimedia',
      ),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final _FakeBackendApi backend = _FakeBackendApi();
    final GameStore store =
        makeStore(firestore: firestore, billing: billing, backend: backend);

    final PurchaseResult result = await store.buy(StoreSkus.multimediaPack);

    expect(result.success, isTrue);
    expect(result.cloudSynced, isTrue);
    expect(billing.finishCalls, hasLength(1));
    expect(billing.finishCalls.single.productId, StoreSkus.multimediaPack);
    expect(billing.finishCalls.single.consume, isFalse);
    expect(backend.verifyCalls, 1);
    expect(backend.lastProductId, StoreSkus.multimediaPack);
    expect(backend.lastPurchaseToken, 'token-GPA.multimedia');
  });

  test('worker outage leaves a local pending credit and retries without double grant',
      () async {
    final _FakePlayBilling billing = _FakePlayBilling(
      _purchase(sku: StoreSkus.coins100, orderId: 'GPA.retry'),
    );
    final _FakeFirestore firestore = _FakeFirestore();
    final _FakeBackendApi backend = _FakeBackendApi()
      ..verification = PurchaseVerification.unavailable;
    final GameStore store =
        makeStore(firestore: firestore, billing: billing, backend: backend);

    final PurchaseResult result = await store.buy(StoreSkus.coins100);

    expect(result.success, isTrue,
        reason: 'the fake Play callback was accepted; the device journal holds '
            'the pending credit');
    expect(result.cloudSynced, isFalse);
    expect(
      billing.finishCalls,
      isEmpty,
      reason: 'a purchase is never finished (consumed) before the Worker has '
          'actually granted it',
    );
    final int attemptsAfterBuy = backend.verifyCalls;
    expect(attemptsAfterBuy, greaterThan(0));
    expect(
      local.readAccountFlag(uid, 'purchases.verified'),
      isA<Map>(),
    );
    expect(
      store.purchaseIsCloudSynced(
        accountUid: uid,
        transactionId: 'GPA.retry',
      ),
      isFalse,
    );

    backend.verification = PurchaseVerification.verified;
    await store.replayVerifiedPurchases();

    expect(
      store.purchaseIsCloudSynced(
        accountUid: uid,
        transactionId: 'GPA.retry',
      ),
      isTrue,
    );
    expect(
      backend.verifyCalls,
      attemptsAfterBuy + 1,
      reason: 'the replay verifies exactly once more and never double-grants',
    );
    expect(firestore.transactionAttempts, 0);
  });
}

PlayPurchase _purchase({
  required String sku,
  required String orderId,
  int state = 1,
}) =>
    PlayPurchase(
      orderId: orderId,
      purchaseToken: 'token-$orderId',
      productIds: <String>[sku],
      acknowledged: false,
      purchaseState: state,
      originalJson: '{}',
      signature: 'test-signature',
    );

/// Stands in for the Cloudflare Worker: records verification calls and plays
/// back a canned verdict. It writes nothing to Firestore — in production the
/// Worker's own transaction does that, server-side.
class _FakeBackendApi extends BackendApi {
  _FakeBackendApi({this.verification = PurchaseVerification.verified});

  PurchaseVerification verification;
  int verifyCalls = 0;
  String? lastPurchaseToken;
  String? lastProductId;
  String? lastUserId;

  @override
  Future<PurchaseVerification> verifyPurchase({
    required String purchaseToken,
    required String productId,
    required String userId,
  }) async {
    verifyCalls++;
    lastPurchaseToken = purchaseToken;
    lastProductId = productId;
    lastUserId = userId;
    return verification;
  }
}

class _FakePlayBilling extends PlayBilling {
  _FakePlayBilling(this.purchase, {this.outcome}) : super();

  final PlayPurchase purchase;
  final PlayOutcome? outcome;
  final List<_FinishCall> finishCalls = <_FinishCall>[];
  int buyCalls = 0;

  @override
  bool get canCharge => true;

  @override
  PlayProduct? product(String id) =>
      PlayProduct(productId: id, title: id, description: '', price: 'TEST');

  @override
  Future<List<PlayProduct>> loadProducts(List<String> ids) async =>
      <PlayProduct>[
        for (final String id in ids)
          PlayProduct(productId: id, title: id, description: '', price: 'TEST'),
      ];

  @override
  Future<PlayOutcome> buy(String productId) async {
    buyCalls++;
    return outcome ??
        PlayOutcome(status: 'purchases', purchases: <PlayPurchase>[purchase]);
  }

  @override
  Future<bool> verifyPurchase(PlayPurchase purchase) async => true;

  @override
  Future<List<PlayPurchase>> restore() async => <PlayPurchase>[];

  @override
  Future<bool> finish(
    PlayPurchase purchase, {
    required String productId,
    required bool consume,
  }) async {
    finishCalls.add(_FinishCall(productId: productId, consume: consume));
    return true;
  }
}

class _FinishCall {
  const _FinishCall({required this.productId, required this.consume});

  final String productId;
  final bool consume;
}

class _FakeUser implements User {
  const _FakeUser(this.uid);

  @override
  final String uid;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeUser.${invocation.memberName}');
}

class _FakeAuth implements FirebaseAuth {
  const _FakeAuth(this.currentUser);

  @override
  final User currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeAuth.${invocation.memberName}');
}

class _FakeFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> documents =
      <String, Map<String, dynamic>>{};
  Future<void> _transactionTail = Future<void>.value();
  bool failTransactions = false;
  int transactionAttempts = 0;
  int documentReads = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeCollectionReference(this, collectionPath);

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) transactionHandler, {
    Duration timeout = const Duration(seconds: 5),
    int maxAttempts = 5,
  }) async {
    transactionAttempts++;
    final Future<void> previous = _transactionTail;
    final Completer<void> completed = Completer<void>();
    _transactionTail = completed.future;
    try {
      await previous;
      if (failTransactions) throw StateError('simulated Firestore outage');
      final _FakeTransaction transaction = _FakeTransaction(this);
      final T result = await transactionHandler(transaction);
      transaction.commit();
      return result;
    } finally {
      if (!completed.isCompleted) completed.complete();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeFirestore.${invocation.memberName}');
}

class _FakeCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  const _FakeCollectionReference(this.firestore, this.path);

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
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeCollection.${invocation.memberName}');
}

class _FakeDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  const _FakeDocumentReference(this.firestore, this.path);

  final _FakeFirestore firestore;

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeCollectionReference(firestore, '$path/$collectionPath');

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    firestore.documentReads++;
    return _FakeDocumentSnapshot(firestore, this);
  }

  @override
  Future<void> set(
    Map<String, dynamic> data, [
    SetOptions? options,
  ]) async {
    firestore.documents.putIfAbsent(path, () => <String, dynamic>{})
      ..addAll(data);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeDocumentReference.${invocation.memberName}');
}

class _FakeDocumentSnapshot
    implements DocumentSnapshot<Map<String, dynamic>> {
  const _FakeDocumentSnapshot(this.firestore, this.reference);

  final _FakeFirestore firestore;

  @override
  final DocumentReference<Map<String, dynamic>> reference;

  @override
  String get id => reference.id;

  @override
  bool get exists => firestore.documents.containsKey(reference.path);

  @override
  Map<String, dynamic>? data() => firestore.documents[reference.path];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeDocumentSnapshot.${invocation.memberName}');
}

class _FakeTransaction implements Transaction {
  _FakeTransaction(this.firestore);

  final _FakeFirestore firestore;
  final Map<String, Map<String, dynamic>> _writes =
      <String, Map<String, dynamic>>{};

  @override
  Future<DocumentSnapshot<T>> get<T>(DocumentReference<T> reference) async {
    final Map<String, dynamic>? data =
        _writes[reference.path] ?? firestore.documents[reference.path];
    return _FakeGenericDocumentSnapshot<T>(
      reference,
      data == null ? null : data as T,
    );
  }

  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    _writes[reference.path] = Map<String, dynamic>.from(data as Map);
    return this;
  }

  void commit() {
    for (final MapEntry<String, Map<String, dynamic>> entry in _writes.entries) {
      firestore.documents.putIfAbsent(entry.key, () => <String, dynamic>{})
        ..addAll(entry.value);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeTransaction.${invocation.memberName}');
}

class _FakeGenericDocumentSnapshot<T> implements DocumentSnapshot<T> {
  const _FakeGenericDocumentSnapshot(this.reference, this.value);

  @override
  final DocumentReference<T> reference;
  final T? value;

  @override
  String get id => reference.id;

  @override
  bool get exists => value != null;

  @override
  T? data() => value;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeGenericDocumentSnapshot.${invocation.memberName}');
}

