
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'play_billing.dart';
import 'play_verifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_config.dart';
import 'store_channel.dart';
import '../core/constants/store_skus.dart';
import '../models/player_profile.dart';

/// Which billing rail this build talks to. Chosen at compile time:
///   flutter build apk --dart-define=NTB_STORE=amazon
/// Defaults to Google Play.
enum StoreType {
  googlePlay,
  amazon,
  samsung;

  static StoreType fromEnvironment() {
    const String raw = String.fromEnvironment('NTB_STORE', defaultValue: 'googleplay');
    return switch (raw.toLowerCase()) {
      'amazon' || 'amzn' => StoreType.amazon,
      'samsung' || 'galaxy' || 'galx' => StoreType.samsung,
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
  GameStore({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    PlayVerifier? verifier,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _verifier = verifier ?? PlayVerifier() {
    // Play re-delivers a purchase that was paid for but never finished — the
    // player closed the app during the payment, the payment cleared later, or
    // verification failed on the first attempt. Nobody is watching a method
    // channel at that moment, so the recovery has to be wired here, once, and
    // it goes through the same verify -> grant -> finish order as a live buy.
    play.onRedelivered = _recoverDelivered;
  }

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  /// Google Play Billing, direct — the rail for Play installs.
  ///
  /// RevenueCat used to sit in front of Play. It is still used for Amazon and
  /// Samsung, where this app has no console of its own, but a Play install now
  /// talks to Play itself: [GameStore.buy] asks Play for the product, opens
  /// Play's sheet, verifies the token, grants, and only then finishes the
  /// transaction.
  late final PlayBilling play = PlayBilling(verify: _verifier.verify);

  final PlayVerifier _verifier;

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
  /// Configure RevenueCat for this user.
  ///
  /// `Purchases.configure` may only be called once per process, so the app id
  /// the SDK was actually built with is remembered. The Test Store key is picked
  /// up from Preferences when the build did not carry it, and a key change needs
  /// a restart — saying so is better than silently talking to the live project.
  Future<void> _configurePurchases(String userId) async {
    final String? key = _revenueCatKey();
    if (key == null) return;
    if (_openedWithKey != null && _openedWithKey != key) {
      debugPrint(
        'GameStore: RevenueCat already opened with ${_openedWithKey!}. This '
        'install now resolves $key — restart the app for it to take effect.',
      );
      return;
    }
    if (_purchasesConfigured && _configuredUid == userId) return;
    try {
      await Purchases.setLogLevel(
        kDebugMode ? LogLevel.debug : LogLevel.error,
      );
      await Purchases.configure(PurchasesConfiguration(key));
      _openedWithKey = key;
      await Purchases.logIn(userId);
      _purchasesConfigured = true;
      _configuredUid = userId;
    } catch (error) {
      debugPrint('GameStore: RevenueCat configure failed: $error');
    }
  }

  /// True when the key came from a `test_…` constant or was pasted in-app.
  bool get usesTestStore => _revenueCatKey()?.startsWith('test_') ?? false;

  /// `test_…`, `amzn_…`, `galx_…` or `goog_…` — safe to show: it identifies the
  /// project without revealing a credential.
  String get railDescription {
    // The Google Play rail has no key to name: it is the store itself. Say which
    // one is actually in use, so a support report cannot mean two things.
    if (storeType == StoreType.googlePlay) {
      return play.canCharge ? 'PLAY DIRECT' : 'PLAY DIRECT · NO CATALOGUE';
    }
    final String? key = _revenueCatKey();
    if (key == null) return 'NO KEY';
    return switch (key.split('_').first) {
      'test' => 'TEST STORE',
      'amzn' => 'AMAZON',
      'galx' => 'GALAXY',
      'goog' => 'PLAY',
      _ => 'UNKNOWN KEY',
    };
  }

  /// Sets a Test Store key at runtime so a Play-installed APK can be pointed at
  /// RevenueCat's Test Store without a rebuild. Needs an app restart, because
  /// the SDK's app id cannot change in a running process.
  Future<void> setTestStoreKey(String key) async {
    final String trimmed = key.trim();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (trimmed.isEmpty) {
      await prefs.remove(_testKeyPreference);
    } else {
      await prefs.setString(_testKeyPreference, trimmed);
    }
  }

  static const String _testKeyPreference = 'revenuecat_test_key';
  /// The app id the SDK was configured with in this process. It cannot change
  /// without a restart, and pretending otherwise hides which project is live.
  static String? _openedWithKey;

  String? _revenueCatKey() {
    final String test = StoreSkus.revenueCatTestKey.trim().isEmpty
        ? _testKeyFromPreferences
        : StoreSkus.revenueCatTestKey.trim();
    if (test.isNotEmpty) {
      if (kReleaseMode && !_allowTestStoreInRelease) {
        // RevenueCat kills a release build that carries a `test_` key ("Wrong
        // API Key ... the app will close now"), so a release build treats it as
        // absent and says so instead of dying on the first BUY.
        debugPrint(
          'GameStore: ignoring a Test Store key in a release build. Test Store '
          'only works in debug builds — build with build_mode=debug.',
        );
        return null;
      }
      return test;
    }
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

  static String _testKeyFromPreferences = '';

  /// Loads a Test Store key pasted in-app. Called once during bootstrap, before
  /// any purchase can configure the SDK.
  static Future<void> loadTestStoreKey() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _testKeyFromPreferences = (prefs.getString(_testKeyPreference) ?? '').trim();
    } catch (error) {
      debugPrint('GameStore.loadTestStoreKey: $error');
    }
  }

  /// Everything this game sells, in one place.
  static const Set<String> _knownSkus = <String>{
    StoreSkus.multimediaPack,
    StoreSkus.coins100,
    StoreSkus.coins500,
    StoreSkus.coins1500,
  };

  /// True when this store has a billing key, so the sheet can say so before the
  /// player taps BUY instead of failing after.
  bool get hasConfiguredRail =>
      play.canCharge || _revenueCatKey() != null;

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

    // 1) Google Play, directly.
    //
    //    This is the rail for Play installs and it comes first: RevenueCat is
    //    only the fallback for stores where this app has no console of its own.
    if (storeType == StoreType.googlePlay) {
      final PurchaseResult? played = await _buyWithPlayBilling(sku);
      if (played != null) return played;
    }

    // 2) RevenueCat (Amazon / Samsung, and Play when no direct rail is set up).
    if (_revenueCatKey() != null) {
      // A null result already carries its reason in [_lastPurchaseError]; do not
      // overwrite it with a generic "no product", which is usually wrong.
      final PurchaseResult? rc = await _buyWithRevenueCat(sku);
      if (rc != null) return rc;
    }

    // 2) Nothing opened a payment window.
    //
    //    A configured rail must NEVER fall through to a sandbox grant: that is
    //    how a broken Test Store looks like a working purchase. Simulate only
    //    when there is no key at all, i.e. nothing could have charged.
    if (_revenueCatKey() == null &&
        (kDebugMode || _allowSimulatedPurchases)) {
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        simulated: true,
        message: 'Sandbox grant (no billing rail configured)',
      );
    }

    return PurchaseResult.failure(
      attempts.isNotEmpty
          ? attempts.join(' • ')
          : _lastPurchaseError ??
              'This build carries no ${storeType.label} billing key, so it '
                  'cannot charge. Install from the store to buy coins.',
    );
  }

  /// The last RevenueCat complaint, surfaced in the sheet so a failed purchase
  /// names its cause instead of showing a generic message.
  String? _lastPurchaseError;

  static const bool _allowSimulatedPurchases =
      bool.fromEnvironment('NTB_ALLOW_SIMULATED_PURCHASES', defaultValue: false);

  /// Escape hatch for a deliberate release-mode Test Store build. Off by
  /// default because the SDK terminates the process when it sees one.
  static const bool _allowTestStoreInRelease =
      bool.fromEnvironment('NTB_ALLOW_TEST_STORE_IN_RELEASE', defaultValue: false);

  /// The direct Google Play rail.
  ///
  /// Returns null when Play could not even offer the product (so the caller can
  /// say why), and a real result once Play's sheet has been through. The order
  /// is deliberate and load-bearing:
  ///
  ///   buy → **verify with Play** → grant in Firestore → finish (consume or
  ///   acknowledge)
  ///
  /// A purchase that is finished before it is granted cannot be recovered: Play
  /// treats it as delivered. A purchase that cannot be verified is left
  /// unfinished so Play re-delivers it, which is why the verification step is
  /// not optional in a release build.
  Future<PurchaseResult?> _buyWithPlayBilling(String sku) async {
    await play.loadProducts(<String>[sku]);
    final PlayProduct? product = play.product(sku);
    if (product == null) {
      _lastPurchaseError = 'Google Play does not offer "$sku" for this build '
          'yet. Add it in Play Console → Monetise → Products.';
      return null;
    }

    final PlayOutcome outcome = await play.buy(sku);
    if (outcome.isCancelled) return PurchaseResult.cancelledByUser();
    if (outcome.isPurchase == false) {
      return PurchaseResult.failure(
        outcome.message ?? 'Play did not complete the purchase.',
      );
    }

    final PlayPurchase purchase = outcome.purchases.first;
    if (purchase.purchaseState != 0) {
      // Pending: Play has a token but no money yet. Grant nothing, finish
      // nothing — Play re-delivers once the payment clears.
      _lastPurchaseError = 'Google Play is still processing this payment. '
          'Nothing has been unlocked yet; it will appear on its own once the '
          'payment clears.';
      return PurchaseResult.failure(_lastPurchaseError!);
    }
    final bool verified = await play.verifyPurchase(purchase);
    if (!verified) {
      // Do NOT finish: an unfinished purchase comes back, so the player is not
      // charged for nothing.
      _lastPurchaseError = 'Play accepted the payment but it could not be '
          'verified, so nothing was unlocked. It will re-check next launch — '
          'contact support with order ${purchase.orderId}.';
      return PurchaseResult.failure(_lastPurchaseError!);
    }

    final PurchaseResult result = PurchaseResult(
      success: true,
      sku: sku,
      transactionId: purchase.orderId.isNotEmpty
          ? purchase.orderId
          : purchase.purchaseToken,
      message: 'Paid with Google Play (${product.price}).',
    );

    // Grant first, then finish. `applyPurchase` is idempotent per order id, so a
    // re-delivered purchase cannot pay out twice.
    try {
      await applyPurchase(result);
    } catch (error) {
      debugPrint('GameStore: Play purchase could not be persisted: $error');
      // Still finish: the player paid, and the local grant stands. The retry
      // path is `restorePurchases`.
    }

    final bool consumed = await play.finish(
      purchase,
      productId: sku,
      consume: StoreSkus.coinsForSku(sku) != null,
    );
    if (!consumed) {
      debugPrint('GameStore: Play would not finish $sku — it will re-deliver.');
    }
    return PurchaseResult(
      success: true,
      sku: result.sku,
      transactionId: result.transactionId,
      message: result.message,
      cloudSynced: result.cloudSynced,
    );
  }

  /// Finishes purchases Play handed back that were never completed.
  ///
  /// Without this, a player who paid and then lost the app to a crash sees the
  /// coins missing until Play happens to re-deliver again — and an acknowledged
  /// entitlement could stay unfinished, which Play eventually refunds.
  Future<void> _recoverDelivered(List<PlayPurchase> purchases) async {
    for (final PlayPurchase purchase in purchases) {
      if (purchase.purchaseState != 0) continue;
      for (final String sku in purchase.productIds) {
        if (!_knownSkus.contains(sku)) continue;
        if (!await play.verifyPurchase(purchase)) {
          // Deliberately left unfinished: Play will hand it back again, and the
          // player is not charged twice for it.
          debugPrint('GameStore: re-delivered $sku is unverified; left open');
          continue;
        }
        await applyPurchase(
          PurchaseResult(
            success: true,
            sku: sku,
            transactionId: purchase.orderId.isNotEmpty
                ? purchase.orderId
                : purchase.purchaseToken,
            message: 'Recovered a purchase Play re-delivered.',
          ),
        );
        await play.finish(
          purchase,
          productId: sku,
          consume: StoreSkus.coinsForSku(sku) != null,
        );
      }
    }
  }

  Future<PurchaseResult?> _buyWithRevenueCat(String sku) async {
    _lastPurchaseError = null;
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
        _lastPurchaseError = usesTestStore
            ? 'RevenueCat Test Store has no product "$sku". Create it in the '
                'Test Store with exactly that identifier.'
            : 'RevenueCat has no product "$sku" for this store. Check the '
                'product ids in the dashboard.';
        return null;
      }
      final StoreProduct product = products.first;
      // Deliberately inferred: this file already defines its own
      // `PurchaseResult`, and naming the SDK type here would shadow it.
      final purchase = await Purchases.purchaseStoreProduct(product);
      // The ledger row is keyed on this id, so it has to be the store's own
      // transaction — the RevenueCat user id is the same for every purchase on
      // the account and would make the second pack a silent no-op.
      final String orderId = purchase.storeTransaction.transactionIdentifier;
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: orderId.isEmpty ? purchase.customerInfo.originalAppUserId : orderId,
      );
    } on PlatformException catch (error) {
      final PurchasesErrorCode code = PurchasesErrorHelper.getErrorCode(error);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return PurchaseResult.cancelledByUser();
      }
      // Configuration / store-missing / network errors are not a verdict on
      // the sku, so the caller gets to fall through to its sandbox path in
      // debug builds instead of the purchase ending as a hard failure.
      debugPrint('GameStore: RevenueCat unavailable: ${error.message}');
      _lastPurchaseError = 'RevenueCat: ${error.message}';
      return null;
    } catch (error) {
      debugPrint('GameStore: RevenueCat purchase failed: $error');
      _lastPurchaseError = 'RevenueCat: $error';
      return null;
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
  }

  /// Restores entitlements.
  ///
  /// The authoritative record is the `players/{uid}` document
  /// written by [applyPurchase], so the cloud read comes first — that is what
  /// makes a reinstall or a new device recover the purchase. RevenueCat is only
  /// consulted when it is configured and the cloud document is empty.
  Future<bool> restorePurchases() async {
    // Play first, when this is a Play install: `queryPurchases` is the account's
    // own list, so a reinstall or a new phone recovers everything without a
    // third party in between.
    if (storeType == StoreType.googlePlay) {
      final List<PlayPurchase> owned = await play.restore();
      bool restoredAny = false;
      for (final PlayPurchase purchase in owned) {
        for (final String sku in purchase.productIds) {
          if (!_knownSkus.contains(sku)) continue;
          final bool verified = await play.verifyPurchase(purchase);
          if (!verified) {
            debugPrint('GameStore: unverified Play purchase $sku — skipped');
            continue;
          }
          await applyPurchase(
            PurchaseResult(
              success: true,
              sku: sku,
              transactionId: purchase.orderId.isNotEmpty
                  ? purchase.orderId
                  : purchase.purchaseToken,
              message: 'Restored from Google Play.',
            ),
          );
          // A restored coin pack is granted again but not re-consumed; an
          // entitlement is acknowledged so Play stops re-delivering it.
          if (StoreSkus.coinsForSku(sku) == null && !purchase.acknowledged) {
            await play.finish(purchase, productId: sku, consume: false);
          }
          restoredAny = true;
        }
      }
      if (restoredAny) return true;
    }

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
      if (pack) _local.multimediaUnlocked = true;
      if (coins > 0) _local.coins = coins;
      // Finding a balance is NOT a restore: it used to return true right here,
      // so a restore that changed nothing reported success and hid the very
      // failure the player pressed the button for. Only the store call below
      // may return true.
    } catch (error) {
      debugPrint('GameStore.restorePurchases (cloud) failed: $error');
    }

    // 2) RevenueCat, when this build has a key.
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
