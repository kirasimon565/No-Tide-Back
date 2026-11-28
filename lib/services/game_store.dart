
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../core/constants/app_config.dart';
import 'store_channel.dart';
import '../core/constants/store_skus.dart';
import '../models/player_profile.dart';

/// Which billing rail this build talks to. Chosen at compile time:
///   flutter build apk --dart-define=NTB_STORE=amazon
/// Defaults to the Google Play / Xsolla rail.
enum StoreType {
  googlePlay,
  amazon,
  samsung,
  xsolla;

  static StoreType fromEnvironment() {
    const String raw = String.fromEnvironment('NTB_STORE', defaultValue: 'googleplay');
    return switch (raw.toLowerCase()) {
      'amazon' || 'amzn' => StoreType.amazon,
      'samsung' || 'galaxy' || 'galx' => StoreType.samsung,
      'xsolla' => StoreType.xsolla,
      _ => StoreType.googlePlay,
    };
  }

  String get installerPackage => switch (this) {
        StoreType.amazon => 'com.amazon.venezia',
        StoreType.samsung => 'com.sec.android.app.samsungapps',
        _ => 'com.android.vending',
      };

  String get label => switch (this) {
        StoreType.googlePlay => 'Google Play',
        StoreType.amazon => 'Amazon Appstore',
        StoreType.samsung => 'Samsung Galaxy Store',
        StoreType.xsolla => 'Xsolla',
      };
}

/// In-memory mirror of the player document, used when the app runs without a
/// configured Firebase project (or offline). The authoritative copy always
/// lives in Firestore; this only keeps the UI consistent within a session.
class _LocalPlayerCache {
  int coins = 0;
  bool multimediaUnlocked = false;
  Map<String, dynamic>? profile;
  final Set<String> purchases = <String>{};
}

/// Raised when a payment succeeded but the entitlement could not be persisted to
/// Firestore. Distinct from a failed purchase: the player *has* been charged.
class PurchasePersistenceException implements Exception {
  const PurchasePersistenceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PurchaseResult {
  const PurchaseResult({
    required this.success,
    this.sku,
    this.transactionId,
    this.cancelled = false,
    this.message,
    this.simulated = false,
    this.cloudSynced = false,
  });

  final bool success;
  final String? sku;
  final String? transactionId;
  final bool cancelled;
  final String? message;

  /// True when the entitlement came from a simulated purchase (debug builds
  /// without a billing rail available). Never trusted in release.
  final bool simulated;

  /// True once the entitlement is confirmed in `players/{uid}`. The UI must not
  /// tell the player their purchase is saved unless this is true.
  final bool cloudSynced;

  static PurchaseResult cancelledByUser() =>
      const PurchaseResult(success: false, cancelled: true, message: 'Purchase cancelled');

  static PurchaseResult failure(String message) =>
      PurchaseResult(success: false, message: message);
}

/// The single place that talks to Firebase Auth, Firestore (economy +
/// entitlements) and the billing rails.
///
/// Rule from the design document: balances and entitlements live in Cloud
/// Firestore under players/{uid}. They are *never* stored only on device, and
/// a purchase is only granted after the store confirms it.
class GameStore {
  GameStore({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  static const MethodChannel _xsollaChannel = MethodChannel(StoreSkus.xsollaChannel);

  /// Rail chosen at compile time. Only the fallback: [storeType] is the
  /// authority once the install source is known.
  final StoreType _compiledStoreType = StoreType.fromEnvironment();

  StoreType _storeType = StoreType.fromEnvironment();

  /// The rail this install should use.
  ///
  /// On a Galaxy or Amazon device this differs from the compiled value, which is
  /// what stopped those builds from charging at all: the RevenueCat key was
  /// selected from the *build flag*, so an Amazon install was handed the Google
  /// Play key (empty) and then reported "RevenueCat has no product".
  StoreType get storeType => _storeType;

  bool _purchasesConfigured = false;
  String? _configuredUid;
  final _LocalPlayerCache _local = _LocalPlayerCache();

  /// Resolves the rail from the install source. Called once during bootstrap;
  /// safe to call again (the installer never changes for a live install).
  Future<StoreType> resolveStoreType() async {
    final String? installer = await StoreChannel.installerPackage();
    _storeType = StoreChannel.resolve(installer, _compiledStoreType);
    if (_storeType != _compiledStoreType) {
      debugPrint(
        'GameStore: installed by ${installer ?? '(sideload)'} — '
        'using ${_storeType.label}, built for ${_compiledStoreType.label}',
      );
    }
    // A different rail can mean a different RevenueCat project key.
    _purchasesConfigured = false;
    return _storeType;
  }

  // ---------------------------------------------------------------------- auth
  User? get currentUser => _auth.currentUser;
  String? get uid => _auth.currentUser?.uid;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Google Sign-In → Firebase credential exchange.
  ///
  /// Failure modes are surfaced as text the player can act on instead of a
  /// silent `false`:
  ///   • `GoogleSignIn.signIn()` throwing `PlatformException(sign_in_failed,
  ///     …, 10)` — the SHA-1 of the signing certificate is not registered for
  ///     this package in the Firebase console / Google Cloud OAuth client.
  ///   • `[cloud_firestore/permission-denied]` — Firestore rules are not
  ///     deployed, so `players/{uid}` cannot be created. Sign-in itself
  ///     succeeded; we keep the session and let the economy fall back to the
  ///     local mirror rather than bouncing the player back to the splash.
  String? lastAuthError;

  Future<User?> signInWithGoogle() async {
    lastAuthError = null;
    final GoogleSignIn googleSignIn = GoogleSignIn(
      scopes: const <String>['email', 'profile'],
    );

    final GoogleSignInAccount? account;
    try {
      await googleSignIn.signOut();
      account = await googleSignIn.signIn();
    } on PlatformException catch (error) {
      lastAuthError = _authErrorFor(error);
      debugPrint('GameStore.signInWithGoogle: ${error.code} ${error.message}');
      rethrow;
    }

    if (account == null) {
      lastAuthError = 'Sign-in cancelled';
      return null;
    }

    final GoogleSignInAuthentication tokens = await account.authentication;
    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: tokens.accessToken,
      idToken: tokens.idToken,
    );

    final UserCredential result = await _auth.signInWithCredential(credential);
    final User? user = result.user;
    if (user == null) {
      lastAuthError = 'Firebase rejected the Google credential';
      return null;
    }

    // Firebase-first bootstrap. Both of these are best-effort: a rules or
    // network problem must not undo a successful authentication.
    try {
      await ensurePlayerDocument(user);
    } on FirebaseException catch (error) {
      lastAuthError = _firestoreErrorFor(error);
      debugPrint('GameStore.ensurePlayerDocument: ${error.code}');
    }
    try {
      await _configurePurchases(user.uid);
    } catch (error) {
      debugPrint('GameStore._configurePurchases: $error');
    }
    return user;
  }

  /// Turns the opaque platform codes into something the splash screen can show.
  static String _authErrorFor(PlatformException error) {
    final String detail = '${error.message ?? ''} ${error.details ?? ''}';
    if (error.code == 'sign_in_failed' && detail.contains('10')) {
      return 'Google rejected this install: the app signing SHA-1 is not '
          'registered for this package. Add it in Firebase → Project settings '
          '→ Your apps → SHA certificate fingerprints.';
    }
    if (error.code == 'network_error') {
      return 'No network. Play offline — your relay stays on this device.';
    }
    if (error.code == 'sign_in_canceled') {
      return 'Sign-in cancelled';
    }
    return 'Google sign-in failed (${error.code}). '
        'Check that the SHA-1 of this build is registered in Firebase.';
  }

  static String _firestoreErrorFor(FirebaseException error) {
    if (error.code == 'permission-denied') {
      return 'Cloud save is locked: the Firestore rules are not deployed for '
          'this project (\'permission-denied\'). Run '
          '`firebase deploy --only firestore:rules`.';
    }
    if (error.code == 'unavailable') {
      return 'Cloud save unreachable — playing on the local relay.';
    }
    return 'Cloud save error (${error.code}).';
  }

  Future<void> signOut() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    _configuredUid = null;
    await _auth.signOut();
  }

  // ------------------------------------------------------------------ firestore
  DocumentReference<Map<String, dynamic>> get _playerDoc =>
      _firestore.collection(StoreSkus.playersCollection).doc(uid!);

  /// Creates players/{uid} on first sign-in with the documented defaults.
  Future<void> ensurePlayerDocument(User user) async {
    final DocumentReference<Map<String, dynamic>> doc =
        _firestore.collection(StoreSkus.playersCollection).doc(user.uid);
    final DocumentSnapshot<Map<String, dynamic>> snapshot = await doc.get();
    if (!snapshot.exists) {
      await doc.set(<String, dynamic>{
        FirestoreFields.coins: 0,
        FirestoreFields.multimediaUnlocked: false,
        FirestoreFields.createdAt: FieldValue.serverTimestamp(),
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
        'displayName': user.displayName ?? 'Player',
        'email': user.email,
      }, SetOptions(merge: true));
    }
  }

  /// Live economy + entitlement stream for the Riverpod provider.
  Stream<Map<String, dynamic>?> watchPlayer() {
    if (uid == null) return Stream<Map<String, dynamic>?>.value(null);
    return _playerDoc
        .snapshots()
        .map((DocumentSnapshot<Map<String, dynamic>> snap) => snap.data())
        .handleError((Object error) {
      debugPrint('GameStore.watchPlayer: $error');
      return _localSnapshot();
    });
  }

  Future<Map<String, dynamic>?> fetchPlayer() async {
    if (uid == null) return null;
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _playerDoc.get();
      return snap.data() ?? _localSnapshot();
    } catch (error) {
      debugPrint('GameStore.fetchPlayer: $error');
      return _localSnapshot();
    }
  }

  Map<String, dynamic> _localSnapshot() => <String, dynamic>{
        FirestoreFields.coins: _local.coins,
        FirestoreFields.multimediaUnlocked: _local.multimediaUnlocked,
        if (_local.profile != null) FirestoreFields.profile: _local.profile,
      };

  // ------------------------------------------------------------------- economy
  /// Atomically deducts [cost] coins. Returns false when the balance is short,
  /// which makes the caller open the store sheet instead of unlocking.
  Future<bool> spendCoins(int cost) async {
    final String? userId = uid;
    if (userId == null || cost <= 0) return false;
    final DocumentReference<Map<String, dynamic>> doc =
        _firestore.collection(StoreSkus.playersCollection).doc(userId);

    try {
      return await _firestore.runTransaction<bool>((Transaction tx) async {
        final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(doc);
        final Map<String, dynamic> data = snap.data() ?? <String, dynamic>{};
        final int coins = (data[FirestoreFields.coins] as num?)?.toInt() ?? 0;
        if (coins < cost) return false;
        tx.set(
          doc,
          <String, dynamic>{
            FirestoreFields.coins: coins - cost,
            FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
        return true;
      });
    } catch (error) {
      debugPrint('GameStore.spendCoins failed, using local cache: $error');
      if (_local.coins < cost) return false;
      _local.coins -= cost;
      return true;
    }
  }

  RestoreReport _lastRestore = const RestoreReport();

  /// What the most recent [restorePurchases] actually saw and did.
  ///
  /// The UI needs this because a restore can legitimately do nothing, and saying
  /// "restored" then is a lie the player cannot see through.
  RestoreReport get lastRestore => _lastRestore;

  /// Turns a SKU into coins or an entitlement.
  ///
  /// The single place that mapping happens, so every caller grants the same
  /// way. Returns the SKU's effect on the player document, or null if the SKU
  /// is not one this app sells.
  Future<Map<String, dynamic>?> grantSku(
    String sku, {
    String? orderId,
    bool simulated = false,
  }) async {
    final int? coins = StoreSkus.coinsForSku(sku);
    if (coins != null) {
      await grantCoins(coins, sku: sku, orderId: orderId, simulated: simulated);
    } else if (sku == StoreSkus.multimediaPack) {
      await grantMultimediaPackage(
        sku: sku,
        orderId: orderId,
        simulated: simulated,
      );
    } else {
      return null;
    }
    return fetchPlayer();
  }

  /// Credits a verified purchase. [orderId] makes the grant idempotent.
  Future<void> grantCoins(
    int amount, {
    required String sku,
    String? orderId,
    bool simulated = false,
  }) async {
    final String? userId = uid;
    if (userId == null) throw StateError('Not signed in');

    final DocumentReference<Map<String, dynamic>> doc =
        _firestore.collection(StoreSkus.playersCollection).doc(userId);
    final DocumentReference<Map<String, dynamic>> ledger = doc
        .collection('purchases')
        .doc(orderId ?? '${sku}_${DateTime.now().millisecondsSinceEpoch}');

    await _firestore.runTransaction<void>((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> existing = await tx.get(ledger);
      if (existing.exists) return; // idempotent replay
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(doc);
      final int coins =
          (snap.data()?[FirestoreFields.coins] as num?)?.toInt() ?? 0;
      tx.set(
        doc,
        <String, dynamic>{
          FirestoreFields.coins: coins + amount,
          FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      tx.set(ledger, <String, dynamic>{
        'sku': sku,
        'coins': amount,
        'store': storeType.name,
        if (simulated) 'simulated': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }).catchError((Object error) {
      // Keep the player's coins in the local mirror so the entitlement is not
      // lost, then rethrow: a paid purchase that never reached Firestore must
      // be reported, not silently labelled "saved".
      debugPrint('GameStore.grantCoins failed, using local cache: $error');
      if (_local.purchases.add(orderId ?? 'local_$sku')) {
        _local.coins += amount;
      }
      throw PurchasePersistenceException(error.toString());
    });
  }

  /// Grants the Multimedia Package (permanent, two-way unlock).
  Future<void> grantMultimediaPackage({
    required String sku,
    String? orderId,
    bool simulated = false,
  }) async {
    _local.multimediaUnlocked = true;
    _local.purchases.add(orderId ?? 'local_$sku');
    final String? userId = uid;
    if (userId == null) return;
    final DocumentReference<Map<String, dynamic>> doc =
        _firestore.collection(StoreSkus.playersCollection).doc(userId);
    try {
      await doc.set(<String, dynamic>{
        FirestoreFields.multimediaUnlocked: true,
        FirestoreFields.unlockedEntitlements: FieldValue.arrayUnion(<String>[sku]),
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      // Ledger row: makes RESTORE / support able to prove the order, and lets a
      // replayed transaction be detected instead of granting twice.
      await doc
          .collection('purchases')
          .doc(orderId ?? '${sku}_${DateTime.now().millisecondsSinceEpoch}')
          .set(<String, dynamic>{
        'sku': sku,
        'store': storeType.name,
        if (simulated) 'simulated': true,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('GameStore.grantMultimediaPackage: $error');
      throw PurchasePersistenceException(error.toString());
    }
  }

  // ------------------------------------------------------------------ profile
  Future<void> saveProfile(PlayerProfile profile) async {
    _local.profile = profile.toJson();
    final String? userId = uid;
    if (userId == null) return;
    try {
      await _firestore
          .collection(StoreSkus.playersCollection)
          .doc(userId)
          .set(<String, dynamic>{
        FirestoreFields.profile: profile.toJson(),
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('GameStore.saveProfile: $error');
    }
  }

  // ---------------------------------------------------------------- purchases
  /// Configure the billing rail for this user. RevenueCat is used for Amazon
  /// and Samsung builds; Xsolla is the fallback rail for installer stores
  /// without a RevenueCat key.
  Future<void> _configurePurchases(String userId) async {
    if (_purchasesConfigured && _configuredUid == userId) return;
    final String? key = _revenueCatKey();
    if (key == null) return;
    try {
      await Purchases.setLogLevel(
        kDebugMode ? LogLevel.debug : LogLevel.error,
      );
      await Purchases.configure(PurchasesConfiguration(key));
      await Purchases.logIn(userId);
      _purchasesConfigured = true;
      _configuredUid = userId;
    } catch (error) {
      debugPrint('GameStore: RevenueCat configure failed: $error');
    }
  }

  String? _revenueCatKey() {
    final String storeKey = StoreSkus.installerKeys[storeType.installerPackage] ?? '';
    if (storeKey.isNotEmpty) return storeKey;
    // The generic key belongs to the Play project. Using it on a Galaxy or
    // Amazon build asks the wrong project about the SKU and produces a
    // misleading "no product" for a product that does exist.
    if (storeType == StoreType.googlePlay &&
        StoreSkus.revenueCatAndroidKey.isNotEmpty) {
      return StoreSkus.revenueCatAndroidKey;
    }
    return null;
  }

  /// True when this rail has no way to charge, so the sheet can say so before
  /// the player taps BUY.
  bool get hasConfiguredRail =>
      _revenueCatKey() != null ||
      storeType == StoreType.xsolla ||
      storeType == StoreType.googlePlay;

  /// Routes a SKU to the right rail and returns the verified result.
  ///
  /// Entitlements are applied by [applyPurchase] only after the rail confirms.
  Future<PurchaseResult> buy(String sku) async {
    if (uid == null) {
      return PurchaseResult.failure(
        'Sign in with Google first — purchases are saved to your account.',
      );
    }

    // Collect the *reason* each rail declined, so the sheet can show a real
    // message instead of a flat "no rail available".
    final List<String> attempts = <String>[];

    // 1) RevenueCat (Amazon / Samsung / Play when a key is configured).
    if (_revenueCatKey() != null) {
      final PurchaseResult? rc = await _buyWithRevenueCat(sku);
      if (rc != null) return rc;
      attempts.add('RevenueCat has no product "$sku"');
    }

    // 2) Xsolla Pay Station through the Kotlin bridge.
    //
    // This runs on *every* build that has the bridge, not just the Play and
    // Xsolla rails. It used to be gated to those two, so an Amazon or Samsung
    // install fell straight through to "no billing rail" and the player never
    // saw the Pay Station — even though the Pay Station can settle any order.
    final PurchaseResult xsolla = await _buyWithXsolla(sku);
    if (xsolla.success || xsolla.cancelled) return xsolla;
    if (xsolla.message != null) attempts.add(xsolla.message!);

    // 3) Nothing opened a payment window. Only debug builds may simulate, and
    //    the result is flagged so the UI can label it honestly.
    if (kDebugMode || _allowSimulatedPurchases) {
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        simulated: true,
        message: 'Sandbox grant (no billing rail configured)',
      );
    }

    return PurchaseResult.failure(
      attempts.isEmpty
          ? 'No payment method is available for ${storeType.label} in this build.'
          : attempts.join(' • '),
    );
  }


  static const bool _allowSimulatedPurchases =
      bool.fromEnvironment('NTB_ALLOW_SIMULATED_PURCHASES', defaultValue: false);

  Future<PurchaseResult?> _buyWithRevenueCat(String sku) async {
    try {
      if (!_purchasesConfigured && uid != null) {
        await _configurePurchases(uid!);
      }
      final List<StoreProduct> products = await Purchases.getProducts(
        <String>[sku],
        productCategory: ProductCategory.nonSubscription,
      );
      if (products.isEmpty) {
        // Not an error: this build's RevenueCat project simply does not carry
        // the SKU. Returning null lets the next rail try; it used to end the
        // purchase as a failure named after the wrong provider.
        debugPrint('GameStore: RevenueCat has no product for $sku');
        return null;
      }
      final StoreProduct product = products.first;
      final CustomerInfo info = await Purchases.purchaseStoreProduct(product);
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: info.originalAppUserId,
      );
    } on PlatformException catch (error) {
      final PurchasesErrorCode code = PurchasesErrorHelper.getErrorCode(error);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return PurchaseResult.cancelledByUser();
      }
      // Configuration / store-missing / network errors are not a verdict on
      // the sku: hand over to the Pay Station instead of failing the purchase.
      debugPrint('GameStore: RevenueCat unavailable: ${error.message}');
      return null;
    } catch (error) {
      debugPrint('GameStore: RevenueCat purchase failed: $error');
      return null;
    }
  }

  Future<PurchaseResult> _buyWithXsolla(String sku) async {
    try {
      await _xsollaChannel.invokeMethod<bool>('initXsolla');

      // Before taking money, check whether this SKU was already paid for and
      // never granted. Opening the Pay Station again would charge twice; the
      // player pressing BUY is exactly when they notice nothing arrived.
      // The server-side balance is checked first: a settled order that never
      // reached the app is visible there even when the client's purchase list is
      // empty, and charging again would be the second time for the same item.
      final Map<String, int> owned = await xsollaInventory();
      if (owned.containsKey(sku)) {
        return PurchaseResult(
          success: true,
          sku: sku,
          transactionId: 'xsolla_inventory_${sku}_${owned[sku]}',
          message: 'Xsolla already has this item on your account — granting it '
              'instead of charging you again.',
        );
      }

      final List<PurchaseResult> already = await recoverXsollaPurchases(sku: sku);
      if (already.isNotEmpty) {
        debugPrint('GameStore: recovering ${already.length} undelivered order(s) for $sku');
        return PurchaseResult(
          success: true,
          sku: sku,
          transactionId: already.first.transactionId,
          message: 'Recovered a completed order that never reached the app.',
        );
      }

      // The Xsolla Mobile SDK reports the Pay Station purchase token back so
      // the order can be reconciled server-side. Older bridges returned a bare
      // bool, which is still accepted here.
      final Object? response = await _xsollaChannel.invokeMethod<Object?>(
        'buySku',
        <String, dynamic>{'sku': sku},
      );
      final bool completed = response == true ||
          (response is Map && (response['purchaseToken'] as String?)?.isNotEmpty == true);
      if (completed) {
        final String? token = response is Map
            ? response['purchaseToken'] as String?
            : null;
        return PurchaseResult(
          success: true,
          sku: sku,
          transactionId: token ?? 'XS_${DateTime.now().millisecondsSinceEpoch}',
        );
      }
      // The SDK models this as OUTCOME_UNKNOWN: the flow ended without telling
      // us whether money moved. Reporting a hard failure here is what makes a
      // charged player believe nothing happened, so ask, then say what we know.
      final List<PurchaseResult> late = await recoverXsollaPurchases(sku: sku);
      if (late.isNotEmpty) {
        return PurchaseResult(
          success: true,
          sku: sku,
          transactionId: late.first.transactionId,
          message: 'Your order completed — granting it now.',
        );
      }
      return PurchaseResult.failure(
        'Pay Station closed without confirming the order. If you were charged, '
        'press BUY or RESTORE again — a completed order is picked up '
        'automatically instead of charging you twice.',
      );
    } on MissingPluginException {
      return PurchaseResult.failure(
        'The Xsolla bridge is not in this build (missing plugin channel). '
        'Rebuild with -PwithXsolla.',
      );
    } on PlatformException catch (error) {
      // Distinguish "this build is broken" from "your purchase failed": the
      // former is ours to fix and must not look like a billing problem.
      if (error.code == 'XSOLLA_QUERY' || error.code == 'XSOLLA_INIT') {
        return PurchaseResult.failure(
          '${error.message ?? 'The Xsolla integration could not start.'}',
        );
      }
      return PurchaseResult.failure(error.message ?? 'Xsolla purchase failed');
    }
  }

  /// The player's Xsolla-side inventory: SKU → amount actually owned.
  ///
  /// This reads Xsolla's server, so it is the only source that survives a lost
  /// purchase callback, an app reinstall or a second device. [recoverXsollaPurchases]
  /// depends on the SDK's client-side purchase list, which a settled Pay Station
  /// order does not necessarily appear in.
  /// The Xsolla account the session belongs to (`sub` of its JWT), if readable.
  Future<String?> xsollaUserId() async {
    try {
      return await _xsollaChannel.invokeMethod<String>('xsollaUserId');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('GameStore.xsollaUserId: ${error.code} ${error.message}');
      return null;
    }
  }

  /// Whether the bridge holds an authenticated Xsolla session, and for whom.
  ///
  /// An empty inventory means one of two opposite things: the query failed, or
  /// this device is signed in as an Xsolla user who owns nothing. Only the
  /// session answers which.
  Future<Map<String, dynamic>?> xsollaSessionInfo() async {
    try {
      return await _xsollaChannel.invokeMapMethod<String, dynamic>('sessionInfo');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('GameStore.xsollaSessionInfo: ${error.code} ${error.message}');
      return null;
    }
  }

  /// Reports a Xsolla order id to Xsolla so its account is credited.
  ///
  /// The one structural problem the client cannot solve: a purchase is money in
  /// Xsolla's ledger, and only Xsolla can move it onto the account. This tells
  /// them which order belongs to which player, so a reconciliation (their
  /// support, or a webhook) has something to act on.
  Future<bool> reportOrderForReconciliation({
    required String orderId,
    required String firebaseUid,
    String? xsollaUserId,
  }) async {
    try {
      await _firestore
          .collection(StoreSkus.playersCollection)
          .doc(firebaseUid)
          .collection('purchases')
          .doc('order_$orderId')
          .set(<String, dynamic>{
        'orderId': orderId,
        'xsollaUserId': xsollaUserId,
        'reconciliation': 'requested',
        'store': 'xsolla',
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (error) {
      debugPrint('GameStore.reportOrderForReconciliation: $error');
      return false;
    }
  }

  /// The player's Xsolla-side inventory: SKU -> amount actually owned.
  Future<Map<String, int>> xsollaInventory() async {
    try {
      final List<Object?>? raw =
          await _xsollaChannel.invokeListMethod<Object?>('inventory');
      if (raw == null) return <String, int>{};
      final Map<String, int> owned = <String, int>{};
      for (final Object? entry in raw) {
        if (entry is! Map) continue;
        final String? sku = entry['sku'] as String?;
        final num? amount = entry['amount'] as num?;
        if (sku == null) continue;
        owned[sku] = amount?.toInt() ?? 0;
      }
      return owned;
    } on MissingPluginException {
      return <String, int>{};
    } on PlatformException catch (error) {
      debugPrint('GameStore.xsollaInventory: ${error.code} ${error.message}');
      return <String, int>{};
    }
  }

  /// Purchases the Xsolla SDK knows about but never delivered to us.
  ///
  /// This is the path back from a charged-but-ungranted order: the payment
  /// completed while the app was backgrounded, or the callback was lost. It
  /// asks what was actually bought rather than opening a second payment.
  Future<List<PurchaseResult>> recoverXsollaPurchases({String? sku}) async {
    try {
      final List<Object?>? raw = await _xsollaChannel
          .invokeListMethod<Object?>('recentPurchases', <String, dynamic>{
        if (sku != null) 'sku': sku,
      });
      if (raw == null) return const <PurchaseResult>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) {
            final String? itemSku = m['sku'] as String?;
            final String? token = m['purchaseToken'] as String?;
            if (itemSku == null || token == null) return null;
            return PurchaseResult(
              success: true,
              sku: itemSku,
              transactionId: token,
              message: 'Recovered a completed order that never reached the app.',
            );
          })
          .whereType<PurchaseResult>()
          .toList();
    } on MissingPluginException {
      return const <PurchaseResult>[];
    } on PlatformException catch (error) {
      debugPrint('GameStore.recoverXsollaPurchases: ${error.code} ${error.message}');
      return const <PurchaseResult>[];
    }
  }

  /// Applies a verified purchase to the Firestore economy ledger.
  /// Writes a paid purchase to `players/{uid}`.
  ///
  /// Returns the document snapshot the grant left behind, or null when the sku
  /// is unknown. Throws `PurchasePersistenceException` when the payment went
  /// through but the cloud write did not — the player has been charged, so the
  /// caller must say so rather than pretend it succeeded.
  Future<Map<String, dynamic>?> applyPurchase(PurchaseResult result) async {
    final String? sku = result.sku;
    if (!result.success || sku == null) return null;
    try {
      final Map<String, dynamic>? doc = await grantSku(
        sku,
        orderId: result.transactionId,
        simulated: result.simulated,
      );
      if (doc == null) return null;
      return doc;
    } catch (error) {
      throw PurchasePersistenceException(
        'Payment went through, but the cloud write to players/{uid} failed: $error. '
        'The grant is queued locally — sign in with the same account and use RESTORE.',
      );
    }
    return fetchPlayer();
  }

  /// Restores entitlements.
  ///
  /// The authoritative record for *every* rail is the `players/{uid}` document
  /// written by [applyPurchase], so the cloud read comes first — that is what
  /// makes a reinstall or a new device recover the purchase. RevenueCat is only
  /// consulted when it is configured and the cloud document is empty.
  Future<bool> restorePurchases() async {
    _lastRestore = const RestoreReport();
    final String? userId = uid;
    if (userId == null) return false;

    // 1) Cloud Firestore — the source of truth.
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _firestore
          .collection(StoreSkus.playersCollection)
          .doc(userId)
          .get();
      final Map<String, dynamic> data = snap.data() ?? <String, dynamic>{};
      final int coins = (data[FirestoreFields.coins] as num?)?.toInt() ?? 0;
      final bool pack = data[FirestoreFields.multimediaUnlocked] == true;
      _lastRestore = _lastRestore.copyWith(
        cloudCoins: coins,
        cloudPack: pack,
        checkedCloud: true,
      );
      if (pack) _local.multimediaUnlocked = true;
      if (coins > 0) _local.coins = coins;
      // Finding a balance is NOT a restore. It used to return true here, so a
      // restore that changed nothing still reported success and hid the very
      // failure the player pressed the button for.
      final bool grantedFromCloud = false;
      if (grantedFromCloud) return true;
    } catch (error) {
      debugPrint('GameStore.restorePurchases (cloud) failed: $error');
    }

    // 2) Xsolla inventory — what Xsolla's own server says this player owns.
    //
    // A completed order can be absent from the SDK's purchase list entirely (as
    // a settled Pay Station order was), so RESTORE must reconcile against the
    // balance Xsolla actually holds, not against the client's memory. The ledger
    // document makes the grant idempotent, so reconciling repeatedly is safe.
    try {
      _lastRestore = _lastRestore.copyWith(checkedXsolla: true);
      final Map<String, int> owned = await xsollaInventory();
      _lastRestore = _lastRestore.copyWith(xsollaItems: owned);
      bool reconciled = false;
      for (final MapEntry<String, int> entry in owned.entries) {
        final String sku = entry.key;
        final int amount = entry.value;
        final int? coinsPerUnit = StoreSkus.coinsForSku(sku);
        if (coinsPerUnit == null && sku != StoreSkus.multimediaPack) {
          debugPrint('GameStore.restorePurchases: unknown sku in inventory: $sku');
          continue;
        }
        // One deterministic ledger id per SKU: the inventory reports a running
        // balance, not per-order quantities, so keying on the balance is what
        // makes the grant repeatable without double-crediting.
        final String orderId = 'xsolla_inventory_${sku}_$amount';
        final DocumentSnapshot<Map<String, dynamic>> ledger = await _firestore
            .collection(StoreSkus.playersCollection)
            .doc(userId)
            .collection('purchases')
            .doc(orderId)
            .get();
        if (ledger.exists) continue;
        if (coinsPerUnit != null) {
          await grantCoins(coinsPerUnit * amount, sku: sku, orderId: orderId);
        } else {
          await grantMultimediaPackage(sku: sku, orderId: orderId);
        }
        reconciled = true;
      }
      if (reconciled) return true;
    } catch (error) {
      debugPrint('GameStore.restorePurchases (inventory) failed: $error');
    }

    // 2b) Xsolla: a completed order the app never heard about.
    //
    // This is the only way back for a player who paid while the callback was
    // lost, and it costs nothing to check. RESTORE used to look solely at
    // Firestore and RevenueCat, so a real Xsolla order that failed to grant was
    // invisible here as well.
    try {
      final List<PurchaseResult> recovered = await recoverXsollaPurchases();
      if (recovered.isNotEmpty) {
        bool grantedAny = false;
        for (final PurchaseResult order in recovered) {
          try {
            final Map<String, dynamic>? doc = await applyPurchase(order);
            if (doc != null) grantedAny = true;
          } on PurchasePersistenceException catch (error) {
            debugPrint('GameStore.restorePurchases: recovery grant failed: $error');
          }
        }
        if (grantedAny) return true;
      }
    } catch (error) {
      debugPrint('GameStore.restorePurchases (xsolla) failed: $error');
    }

    // 3) RevenueCat, when this build has a key.
    //
    // The app reads *non-consumable purchases*, not entitlements: attaching the
    // SKUs to an entitlement in the dashboard is optional, and the old check
    // here looked only at entitlements — so a catalogue that was correct but
    // had nothing attached reported "nothing to restore" after a restore.
    if (_revenueCatKey() == null) return false;
    try {
      if (!_purchasesConfigured) await _configurePurchases(userId);
      final CustomerInfo info = await Purchases.restorePurchases();

      // `allPurchasedProductIdentifiers` covers one-time products, which is all
      // this game sells. Entitlements are checked only as a fallback, since the
      // dashboard does not require attaching them.
      for (final String sku in <String>[
        StoreSkus.multimediaPack,
        StoreSkus.coins100,
        StoreSkus.coins500,
        StoreSkus.coins1500,
      ]) {
        if (info.allPurchasedProductIdentifiers.contains(sku)) {
          await applyPurchase(
            PurchaseResult(
              success: true,
              sku: sku,
              // Deterministic, so restoring twice cannot re-credit the grant.
              transactionId: 'rc_restore_${sku}_$userId',
            ),
          );
          return true;
        }
      }

      final bool entitled =
          info.entitlements.all.values.any((EntitlementInfo e) => e.isActive);
      if (entitled) {
        await grantMultimediaPackage(sku: StoreSkus.multimediaPack);
      }
      return entitled;
    } catch (error) {
      debugPrint('GameStore.restorePurchases failed: $error');
      return false;
    }
  }

}

/// What a restore actually found, so the store can report it truthfully.
///
/// A restore that grants nothing must say so: the player presses RESTORE because
/// they believe they were charged, and a green "restored" panel on an unchanged
/// balance is worse than a plain "nothing found".
class RestoreReport {
  const RestoreReport({
    this.checkedCloud = false,
    this.cloudCoins = 0,
    this.cloudPack = false,
    this.checkedXsolla = false,
    this.xsollaItems = const <String, int>{},
  });

  final bool checkedCloud;
  final int cloudCoins;
  final bool cloudPack;
  final bool checkedXsolla;

  /// SKU -> amount, as Xsolla's own server reports it for this session.
  final Map<String, int> xsollaItems;

  /// True when the session's Xsolla account already owns everything Xsolla
  /// knows about, i.e. the coins exist server-side but were not granted here.
  bool get isAccountMismatch => xsollaItems.isNotEmpty;

  RestoreReport copyWith({
    bool? checkedCloud,
    int? cloudCoins,
    bool? cloudPack,
    bool? checkedXsolla,
    Map<String, int>? xsollaItems,
  }) {
    return RestoreReport(
      checkedCloud: checkedCloud ?? this.checkedCloud,
      cloudCoins: cloudCoins ?? this.cloudCoins,
      cloudPack: cloudPack ?? this.cloudPack,
      checkedXsolla: checkedXsolla ?? this.checkedXsolla,
      xsollaItems: xsollaItems ?? this.xsollaItems,
    );
  }
}
