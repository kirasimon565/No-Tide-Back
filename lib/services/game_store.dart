import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'account_deletion.dart';
import 'isar_service.dart';
import 'local_store.dart';
import 'play_billing.dart';
import 'play_signature.dart';
import 'play_verifier.dart';
import 'profile_photo.dart';

import '../core/constants/app_config.dart';
import 'store_channel.dart';
import '../core/constants/store_skus.dart';
import '../models/player_profile.dart';

/// Which store this install came from.
///
/// One rail: **Google Play, billed directly.** The app talks to Play Billing in
/// `PlayBilling.kt` and verifies every purchase with Play's own API; there is no
/// third-party billing SDK, no hosted checkout and no server of ours in the
/// path. A Galaxy or Amazon build used to be routed through RevenueCat, and
/// that is gone — those installs are recognised and told plainly that purchases
/// are Play-only rather than failing at the payment sheet.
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

  /// True when this install can charge at all. Only Play can: the direct
  /// billing client lives in the Play build's `PlayBilling.kt` and asks Play for
  /// its catalogue.
  bool get canCharge => this == StoreType.googlePlay;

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

  /// Forgets the cached profile. Called when the account behind it is deleted,
  /// so nothing can resurrect a deleted player from memory.
  void clear() {
    coins = 0;
    multimediaUnlocked = false;
    profile = null;
    purchases.clear();
  }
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
    this.pending = false,
    this.message,
    this.simulated = false,
    this.cloudSynced = false,
    this.diagnostic,
  });

  final bool success;
  final String? sku;
  final String? transactionId;
  final bool cancelled;

  /// Play has the order but not the money yet. Nothing was granted; nothing
  /// else will be charged. Distinct from a failure so the store does not invite
  /// a second purchase.
  final bool pending;
  final String? message;

  /// True when the entitlement came from a simulated purchase (debug builds
  /// without a billing rail available). Never trusted in release.
  final bool simulated;

  /// True once the entitlement is confirmed in `players/{uid}`. The UI must not
  /// tell the player their purchase is saved unless this is true.
  final bool cloudSynced;

  /// The underlying error when a purchase failed, shown in the store's error
  /// dialog under the sentence a player can act on.
  ///
  /// Written for the developer, not the player: it is the only witness left when
  /// a payment completes on Play's side and no grant appears in the app, which is
  /// otherwise indistinguishable from "the receipt was refused" and from "the
  /// database write was refused". Without it that question takes days of guessing.
  final String? diagnostic;

  static PurchaseResult cancelledByUser() =>
      const PurchaseResult(success: false, cancelled: true, message: 'Purchase cancelled');

  static PurchaseResult failure(
    String message, {
    String? sku,
    String? diagnostic,
  }) =>
      PurchaseResult(
        success: false,
        message: message,
        sku: sku,
        diagnostic: diagnostic,
      );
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

  /// Google Play Billing, direct — the only rail.
  ///
  /// [GameStore.buy] asks Play for the product, opens Play's sheet, verifies the
  /// token against Play's own API, grants, and only then finishes the
  /// transaction. Nothing sits between the app and the store.
  late final PlayBilling play = PlayBilling(verify: _verifier.verify);

  final PlayVerifier _verifier;

  /// Rail chosen at compile time. Only the fallback: [storeType] is the
  /// authority once the install source is known.
  final StoreType _compiledStoreType = StoreType.fromEnvironment();

  StoreType _storeType = StoreType.fromEnvironment();

  /// The raw installer package Android reported, when it reported one.
  ///
  /// Null means sideloaded — and Play will not sell to a copy it did not deliver,
  /// which is why this is worth remembering rather than reducing to an enum.
  String? _installerSource;

  /// The installer Android reported: `com.android.vending` for Play, null for a
  /// sideload, another id for a device store. Kept for the diagnostic trace.
  String? get installerSource => _installerSource;

  /// Whether Play delivered this copy.
  ///
  /// A separate question from [StoreType.canCharge], which is about the rail the
  /// build was made for. This is the runtime one: Play serves its product
  /// catalogue only to installs it delivered, so a sideloaded APK gets an empty
  /// catalogue and Play's own "no items found" sheet. The shop says so before a
  /// player is asked to pay, because finding out at checkout is what makes a
  /// working build look broken.
  bool get isPlayInstall => _installerSource == 'com.android.vending';

  /// The rail this install should use.
  ///
  /// On a Galaxy or Amazon device this differs from the compiled value: the
  /// install source is the authority, so one APK reports itself honestly
  /// wherever it lands. Those installs cannot charge — see [StoreType.canCharge]
  /// — and [GameStore.buy] says so before it takes a tap.
  StoreType get storeType => _storeType;
  final _LocalPlayerCache _local = _LocalPlayerCache();

  /// Resolves the rail from the install source. Called once during bootstrap;
  /// safe to call again (the installer never changes for a live install).
  /// Mirrors the device's verified purchases into the cloud account.
  ///
  /// Public because the economy notifier calls it on launch and after sign-in:
  /// the two moments when a purchase made on another device, or one whose cloud
  /// write failed at the time, becomes visible again.
  Future<void> replayVerifiedPurchases() => _syncLedgerToCloud();

  Future<StoreType> resolveStoreType() async {
    final String? installer = await StoreChannel.installerPackage();
    _installerSource = installer;
    _storeType = StoreChannel.resolve(installer, _compiledStoreType);
    _trace(installer == null
        ? 'install: sideload (no installer). Play will not sell to this copy, so '
            'an empty catalogue is expected, not a failure.'
        : 'install: $installer');
    if (_storeType != _compiledStoreType) {
      debugPrint(
        'GameStore: installed by ${installer ?? '(sideload)'} — '
        'using ${_storeType.label}, built for ${_compiledStoreType.label}',
      );
    }
    // Same call the sign-in failure message uses, so the certificate this
    // install carries is in the log even when sign-in succeeds — which is what
    // makes it comparable across a sideload and a Play install.
    unawaited(StoreChannel.logSigningFingerprints());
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
  ///   • `GoogleSignInException` with `clientConfigurationError` or
  ///     `providerConfigurationError` — the signing certificate's SHA-1 is not
  ///     registered for this package in Firebase, or no web OAuth client is
  ///     available to supply `serverClientId`.
  ///   • `GoogleSignInException.canceled` — the player closed the account
  ///     picker. On Android a genuine configuration problem can also arrive as
  ///     "canceled", which is why the advice mentions both.
  ///   • `[cloud_firestore/permission-denied]` — Firestore rules are not
  ///     deployed, so `players/{uid}` cannot be created. Sign-in itself
  ///     succeeded; we keep the session and let the economy fall back to the
  ///     local mirror rather than bouncing the player back to the splash.
  ///
  /// On `google_sign_in` 7: the plugin is a singleton with a mandatory
  /// asynchronous `initialize()`, `authenticate()` replaces `signIn()`,
  /// `GoogleSignInAccount.authentication` is a synchronous getter, and it
  /// carries **only the ID token** — the access token moved to a separate
  /// authorization step. For Firebase an ID token alone is sufficient, so this
  /// does not request scopes: doing so would show a second consent prompt for
  /// permissions the game never uses.
  String? lastAuthError;

  /// The certificate this build was signed with, read from the device.
  ///
  /// Filled in when a sign-in fails for a configuration reason, so the message
  /// can name the SHA-1 Firebase actually needs instead of telling someone to
  /// go and find it. A Play install and a sideload are signed by different keys,
  /// and only the device knows which is running.
  String? lastSigningSha1;

  /// Set once `GoogleSignIn.instance.initialize()` has completed. The plugin
  /// must be initialised before any other call, and initialising twice throws,
  /// so this is the guard rather than a `late` field or a second singleton.
  bool _googleSignInReady = false;

  /// Initialises the plugin exactly once.
  ///
  /// `serverClientId` is omitted on purpose: Play Services' Credential Manager
  /// reads the web OAuth client id from `google-services.json` (the
  /// `oauth_client` entry with `client_type: 3`). Passing it here as well would
  /// mean a second place to keep in step with the Firebase project.
  Future<void> _ensureGoogleSignIn() async {
    if (_googleSignInReady) return;
    await GoogleSignIn.instance.initialize();
    _googleSignInReady = true;
  }

  Future<User?> signInWithGoogle() async {
    lastAuthError = null;

    final GoogleSignInAccount account;
    try {
      await _ensureGoogleSignIn();
      // A previous session in the same process would otherwise make the
      // account picker offer the wrong identity.
      await GoogleSignIn.instance.signOut();
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (error) {
      debugPrint(
        'GameStore.signInWithGoogle: ${error.code} ${error.description}',
      );
      lastAuthError = await _authErrorFor(error);
      rethrow;
    }

    final String? idToken = account.authentication.idToken;
    if (idToken == null) {
      lastAuthError = 'Google did not return an ID token. Check that this '
          'install\'s SHA-1 is registered in Firebase.';
      return null;
    }

    final OAuthCredential credential =
        GoogleAuthProvider.credential(idToken: idToken);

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
    return user;
  }

  /// Turns the plugin's typed failures into something the splash screen can
  /// show. `google_sign_in` 7 replaced platform codes with
  /// [GoogleSignInExceptionCode], so this switches on those instead of parsing
  /// a string for "10".
  Future<String> _authErrorFor(GoogleSignInException error) async {
    final String detail = '${error.description ?? ''}'.toLowerCase();
    switch (error.code) {
      case GoogleSignInExceptionCode.canceled:
        // On Android a misconfiguration surfaces here as well — the plugin
        // cannot tell a real cancel from a configuration refusal — so the
        // advice must not stop at "you cancelled".
        return 'Sign-in cancelled. If this happens every time you tap it, the '
            'SHA-1 of this install is not registered in Firebase.';
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        // Name the certificate instead of asking the player to go and find it.
        // On a Play install this is Play's app-signing key, which appears
        // nowhere in the repository, so guessing is the usual failure.
        final Map<String, Object?>? prints =
            await StoreChannel.signingFingerprints();
        final Object? sha1 = prints?['sha1'];
        lastSigningSha1 = sha1 is String ? sha1 : null;
        // Hybrid signing puts several certificates on one APK, so list them all:
        // the one Firebase is missing is not necessarily the first one.
        final List<String> everySha1 = prints?['sha1All'] is List<Object?>
            ? (prints!['sha1All']! as List<Object?>).whereType<String>().toList()
            : <String>[if (lastSigningSha1 != null) lastSigningSha1!];
        // SHA-256 is printed too because Play's Digital Asset Links snippet on
        // the App signing page contains the app signing key's SHA-256. Comparing
        // the two says which key on that page — current or previous — signed
        // this install, which the install-base percentage cannot when it is 0.
        final List<String> everySha256 = prints?['sha256All'] is List<Object?>
            ? (prints!['sha256All']! as List<Object?>).whereType<String>().toList()
            : const <String>[];
        debugPrint('GameStore: this install is signed with '
            '${everySha1.join(' | ')} (${prints?['installer']}) '
            'sha256 ${everySha256.join(' | ')}');
        if (everySha1.isEmpty) {
          return 'Google rejected this install and its signing certificate '
              'could not be read. Install the build from Play again.';
        }
        return 'Google rejected this install. Certificates on it: '
            '${everySha1.join(' , ')} — installed by '
            '${prints?['installer'] ?? 'unknown'}. Play now signs with up to '
            'three keys, and every SHA-1 that a device verifies with has to be '
            'in Firebase.'
            '${everySha256.isEmpty ? '' : ' (SHA-256 ${everySha256.join(' , ')})'}';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Google sign-in is unavailable on this device right now. '
            'Check that Google Play services is installed and up to date.';
      case GoogleSignInExceptionCode.interrupted:
        return 'Sign-in was interrupted. Try again.';
      case GoogleSignInExceptionCode.userMismatch:
        return 'That Google account does not match the one this game expects.';
      case GoogleSignInExceptionCode.unknownError:
        break;
    }
    if (detail.contains('network')) {
      return 'No network. Play offline — your relay stays on this device.';
    }
    return 'Google sign-in failed (${error.code.name}). Check that the SHA-1 of '
        'this build is registered in Firebase.';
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
      await _ensureGoogleSignIn();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await _auth.signOut();
  }

  /// Deletes the account and everything stored for it — remote and local.
  ///
  /// Order matters, and it is the opposite of what feels natural:
  ///
  ///   1. [AccountDeletion] removes the receipts, the subcollections, the
  ///      account document and the login. That step is the only one that can
  ///      fail on the network.
  ///   2. Only then do we wipe the phone's copy.
  ///
  /// Wiping first would leave a player who lost signal mid-way with an empty
  /// game and an account still holding their coins and their story — the worst
  /// of both. If step 1 throws, nothing local has changed and the screen can say
  /// so truthfully.
  ///
  /// The ledger rows under `players/{uid}/purchases` are removed by
  /// [AccountDeletion] as part of step 1, not here: Firestore rules make them
  /// append-only while the account is alive, so they can only be cleared in the
  /// window before `players/{uid}` itself is deleted.
  Future<void> deleteAccount({AccountDeletion? deletion}) async {
    final AccountDeletion service = deletion ?? AccountDeletion();

    // Remote first. Any failure here is rethrown with the store untouched, so a
    // player who lost signal still has their game.
    await service.deleteAccount();

    // The account is gone, so every read of it is now meaningless. Forget the
    // in-memory cache and end the session before touching storage, or a pending
    // snapshot could write the deleted profile back to disk.
    _local.clear();
    await signOut();

    // Local mirror. Both singletons are nullable before `open()` (tests, very
    // early frames) and none of this can fail in a way the player can act on, so
    // a failure is logged rather than thrown: the account is already deleted.
    try {
      await IsarService.available?.wipe();
    } catch (error) {
      debugPrint('GameStore.deleteAccount: isar wipe failed: $error');
    }
    try {
      await LocalStore.wipeIfReady();
    } catch (error) {
      debugPrint('GameStore.deleteAccount: local wipe failed: $error');
    }

    // The avatar is a file in the support directory — not a SharedPreferences
    // key and not an Isar row — so it survives the two wipes above. Deleting it
    // is what makes "this removes everything" true rather than approximately
    // true: otherwise the player's own photo outlives the account it belonged
    // to, and a fresh sign-in inherits a file it never asked for.
    await ProfilePhoto.purge();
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

  /// The effective account: cloud values raised to whatever this device can prove
  /// was paid for.
  ///
  /// A verified purchase must be visible immediately, even if the cloud write
  /// that mirrors it is still failing — otherwise the app contradicts Play, and
  /// the player sees a zeroed balance while holding a receipt. Cloud and device
  /// are combined with `max` rather than either winning, because neither is
  /// allowed to take away something the other can prove.
  Future<Map<String, dynamic>?> fetchPlayer() async {
    if (uid == null) return null;
    final Map<String, dynamic> local = _localSnapshot();
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _playerDoc.get();
      final Map<String, dynamic> cloud = snap.data() ?? <String, dynamic>{};
      final ({int coins, bool multimedia}) proved = _ledgerTotals();
      final int cloudCoins = (cloud[FirestoreFields.coins] as num?)?.toInt() ?? 0;
      final bool cloudPack =
          (cloud[FirestoreFields.multimediaUnlocked] as bool?) ?? false;
      final int coins = <int>[
        cloudCoins,
        proved.coins,
        (local[FirestoreFields.coins] as num?)?.toInt() ?? 0,
      ].reduce((int a, int b) => a > b ? a : b);
      final bool pack =
          cloudPack || proved.multimedia || local[FirestoreFields.multimediaUnlocked] == true;
      _local
        ..coins = coins
        ..multimediaUnlocked = pack;
      return <String, dynamic>{
        ...local,
        ...cloud,
        FirestoreFields.coins: coins,
        FirestoreFields.multimediaUnlocked: pack,
      };
    } catch (error) {
      debugPrint('GameStore.fetchPlayer: $error');
      return local;
    }
  }

  Map<String, dynamic> _localSnapshot() {
    final ({int coins, bool multimedia}) proved = _ledgerTotals();
    return <String, dynamic>{
        FirestoreFields.coins:
            proved.coins > _local.coins ? proved.coins : _local.coins,
        FirestoreFields.multimediaUnlocked:
            _local.multimediaUnlocked || proved.multimedia,
        if (_local.profile != null) FirestoreFields.profile: _local.profile,
      };
  }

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

  // ------------------------------------------------- verified-purchase ledger
  //
  // ## Why a local ledger exists
  //
  // Everything paid for used to be remembered only in `players/{uid}` in
  // Firestore. That makes the *cloud document* the sole proof that money was
  // taken, so any of these loses the purchase outright: the write is refused by a
  // security rule, the transaction fails, the device is offline, or the account
  // document never existed because the first sign-in write also failed.
  //
  // In every one of those cases Play has the money, Play says the order is
  // PURCHASED, and the app shows zero. The grant is then replayed on the next
  // launch and fails the same way forever.
  //
  // A verified purchase is therefore written to the device *first*, in its own
  // record, and that record is what the UI believes. Firestore becomes a mirror
  // that is retried until it succeeds, instead of a gate that can refuse a sale.

  static const String _ledgerKey = 'purchases.verified';

  /// Everything this device has proven was paid for, order id → record.
  Map<String, Map<String, Object?>> _verifiedLedger() {
    try {
      final Object? raw = LocalStore.instance?.readFlag(_ledgerKey);
      if (raw is Map) {
        return <String, Map<String, Object?>>{
          for (final MapEntry<Object?, Object?> e in raw.entries)
            if (e.value is Map)
              '${e.key}': (e.value as Map)
                  .map((Object? k, Object? v) => MapEntry<String, Object?>('$k', v)),
        };
      }
    } catch (error) {
      debugPrint('GameStore._verifiedLedger: $error');
    }
    return <String, Map<String, Object?>>{};
  }

  /// Totals derived from the local ledger. Pure, and safe to call before any
  /// network call, so the coin counter is right on the first frame.
  ({int coins, bool multimedia}) _ledgerTotals() {
    int coins = 0;
    bool multimedia = false;
    for (final Map<String, Object?> record in _verifiedLedger().values) {
      final int amount = (record['coins'] as num?)?.toInt() ?? 0;
      coins += amount;
      if (record['multimedia'] == true) multimedia = true;
    }
    return (coins: coins, multimedia: multimedia);
  }

  /// Records a purchase that has been verified, before anything else is tried.
  ///
  /// Idempotent by order id: Play re-delivers, and a purchase must never pay out
  /// twice. Returns false when this order was already recorded.
  Future<bool> _recordVerified({
    required String orderId,
    required String sku,
    int coins = 0,
    bool multimedia = false,
    bool simulated = false,
  }) async {
    if (orderId.isEmpty) return false;
    final Map<String, Map<String, Object?>> ledger = _verifiedLedger();
    if (ledger.containsKey(orderId)) return false;
    ledger[orderId] = <String, Object?>{
      'sku': sku,
      'coins': coins,
      'multimedia': multimedia,
      if (simulated) 'simulated': true,
      'at': DateTime.now().toUtc().toIso8601String(),
    };
    await LocalStore.instance?.setFlag(_ledgerKey, ledger);
    return true;
  }

  /// True when Play still has an unconfirmed order for this account.
  ///
  /// A pending order is Play's own state, not the app's: a test licence can sit
  /// in "pending purchase" for a while, and nothing is granted until it clears.
  /// The store used to say nothing about this, so a player who had just paid saw
  /// an untouched balance and assumed the purchase had been stolen.
  Future<bool> hasPendingPlayOrders() async {
    if (storeType != StoreType.googlePlay) return false;
    try {
      final List<PlayPurchase> owned = await play.restore();
      final Set<String> pendingSkus = <String>{
        for (final PlayPurchase purchase in owned)
          if (purchase.purchaseState != 0) ...purchase.productIds,
      };
      _pendingSkus = pendingSkus;
      return pendingSkus.isNotEmpty;
    } catch (error) {
      debugPrint('GameStore.hasPendingPlayOrders: $error');
      return false;
    }
  }

  /// Product ids Play is still holding as unconfirmed, for the store to name.
  Set<String> _pendingSkus = <String>{};
  Set<String> get pendingSkus => Set<String>.unmodifiable(_pendingSkus);

  /// Whether this account already holds the Multimedia Package.
  ///
  /// The in-memory mirror answers for the common case (the player is in the
  /// session that bought it). When it says no, the player document is believed
  /// before a charge is allowed — a reinstall on a new phone has the entitlement
  /// in Firestore and nothing in memory.
  Future<bool> ownsMultimediaPackage() async {
    if (_local.multimediaUnlocked) return true;
    final Map<String, dynamic>? doc = await fetchPlayer();
    final bool owned =
        (doc?[FirestoreFields.multimediaUnlocked] as bool?) ?? false;
    if (owned) _local.multimediaUnlocked = true;
    return owned;
  }

  /// Credits a verified purchase. [orderId] makes the grant idempotent.
  Future<void> grantCoins(
    int amount, {
    required String sku,
    String? orderId,
    bool simulated = false,
  }) async {
    final String? userId = uid;

    // The device record comes first, and it is what the UI reads. A sale that
    // Play approved and this app verified must not depend on a cloud write to be
    // remembered — that dependency is what turned a refused Firestore write into
    // a lost purchase.
    await _recordVerified(
      orderId: orderId ?? '',
      sku: sku,
      coins: amount,
      simulated: simulated,
    );
    _local.coins += amount;

    if (userId == null) {
      // Signed out mid-purchase: Play took the money for a uid we no longer have.
      // The record survives, and `_syncLedgerToCloud` replays it on next sign-in.
      debugPrint('GameStore.grantCoins: no uid; recorded only on the device');
      await _syncLedgerToCloud();
      return;
    }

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
      // The coin has already been recorded on the device, which is why this no
      // longer has to re-add it (that would double it). The cloud copy is a
      // mirror, so a failure here is retried rather than fatal: rethrowing told
      // the store "payment failed" for a purchase that had been granted.
      debugPrint('GameStore.grantCoins: cloud mirror failed, will retry: $error');
    });
    await _syncLedgerToCloud();
  }

  /// Replays every device-verified purchase that the account document does not
  /// yet reflect.
  ///
  /// This is the retry that was missing. Without it, a purchase whose Firestore
  /// write failed at the moment of sale was never mirrored again, so a reinstall
  /// or another device saw an empty account while the money was long gone. The
  /// device record is the source; this copies it up until it lands.
  ///
  /// Safe to call on every launch: the ledger document is keyed by order id, and
  /// the coin total is set to the ledger's own sum rather than incremented, so a
  /// replay cannot double anything.
  Future<void> _syncLedgerToCloud() async {
    final String? userId = uid;
    final Map<String, Map<String, Object?>> ledger = _verifiedLedger();
    if (userId == null || ledger.isEmpty) return;
    try {
      final DocumentReference<Map<String, dynamic>> doc =
          _firestore.collection(StoreSkus.playersCollection).doc(userId);
      final ({int coins, bool multimedia}) totals = _ledgerTotals();
      final DocumentSnapshot<Map<String, dynamic>> snap = await doc.get();
      final int cloudCoins =
          (snap.data()?[FirestoreFields.coins] as num?)?.toInt() ?? 0;
      final bool cloudPack =
          (snap.data()?[FirestoreFields.multimediaUnlocked] as bool?) ?? false;

      // Never lower a balance: another device may have earned more than this
      // ledger knows about.
      final int target = totals.coins > cloudCoins ? totals.coins : cloudCoins;
      await doc.set(<String, dynamic>{
        FirestoreFields.coins: target,
        if (totals.multimedia) FirestoreFields.multimediaUnlocked: true,
        FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // One ledger row per order, written with `set`: replaying is harmless, and
      // a row that already exists simply keeps its values.
      for (final MapEntry<String, Map<String, Object?>> entry in ledger.entries) {
        if (entry.key.isEmpty) continue;
        await doc.collection('purchases').doc(entry.key).set(<String, dynamic>{
          'sku': '${entry.value['sku'] ?? ''}',
          'coins': (entry.value['coins'] as num?)?.toInt() ?? 0,
          'store': storeType.name,
          if (entry.value['simulated'] == true) 'simulated': true,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      if (totals.multimedia && !cloudPack) {
        debugPrint('GameStore._syncLedgerToCloud: restored the package on the account');
      }
    } catch (error) {
      // Rules not deployed, offline, no such document. None of it may throw away
      // a purchase: the device record stays, and the next launch tries again.
      debugPrint('GameStore._syncLedgerToCloud: $error');
    }
  }

  /// Grants the Multimedia Package (permanent, two-way unlock).
  Future<void> grantMultimediaPackage({
    required String sku,
    String? orderId,
    bool simulated = false,
  }) async {
    await _recordVerified(
      orderId: orderId ?? '',
      sku: sku,
      multimedia: true,
      simulated: simulated,
    );
    _local.multimediaUnlocked = true;
    _local.purchases.add(orderId ?? 'local_$sku');
    final String? userId = uid;
    if (userId == null) {
      await _syncLedgerToCloud();
      return;
    }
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
  /// What the store sheet may say about how this build would bill.
  ///
  /// Diagnostic, not decoration: it is shown in debug builds and whenever the
  /// install cannot charge at all, so a support report naming the rail cannot
  /// mean two things. It never names a key, because there are none any more.
  String get railDescription => switch (storeType) {
        StoreType.googlePlay =>
          play.canCharge ? 'PLAY DIRECT' : 'PLAY DIRECT · NO CATALOGUE',
        StoreType.amazon => 'AMAZON · NOT SOLD HERE',
        StoreType.samsung => 'GALAXY · NOT SOLD HERE',
      };

  /// Everything this game sells, in one place.
  static const Set<String> _knownSkus = <String>{
    StoreSkus.multimediaPack,
    StoreSkus.coins100,
    StoreSkus.coins500,
    StoreSkus.coins1500,
  };

  /// True when this install can actually charge, so the sheet can say so before
  /// the player taps BUY instead of failing after.
  bool get hasConfiguredRail => storeType.canCharge && play.canCharge;

  /// Buys a SKU from Google Play and returns the verified result.
  ///
  /// Entitlements are applied by [applyPurchase] only after Play confirms.
  /// There is no second rail to fall through to: a failure here is the answer,
  /// and it carries Play's own reason.
  Future<PurchaseResult> buy(String sku) async {
    // An entitlement is permanent, so asking again is always a mistake. Caught
    // here rather than only in the sheet: this is the one place every purchase
    // funnels through, and being charged twice for a lifetime unlock is the one
    // outcome that cannot be fixed by a refund.
    if (sku == StoreSkus.multimediaPack && await ownsMultimediaPackage()) {
      return PurchaseResult(
        success: false,
        sku: sku,
        message: 'This account already owns the Multimedia Package. Nothing was '
            'charged.',
      );
    }
    if (uid == null) {
      return PurchaseResult.failure(
        'Sign in with Google first — purchases are saved to your account.',
      );
    }

    // A side-load test build grants without Play, and does it here rather than
    // after the catalogue query.
    //
    // Play refuses the purchase flow outright for any copy it did not install, so
    // on a sideloaded APK the catalogue comes back empty and the *only* reachable
    // outcome would be the simulation below anyway. Reaching it before the query
    // means the grant path — Firestore write, coin credit, entitlement unlock,
    // the UI that follows — can be exercised in seconds on a phone with no Play
    // install. It grants `simulated: true` and records that in the ledger, so no
    // real purchase can ever be produced this way, and it is compiled in only for
    // builds that asked for it.
    if (_allowSimulatedPurchases) {
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        simulated: true,
        message: 'Test build: granted without Google Play. Nothing was charged.',
      );
    }

    // A build installed from the Galaxy Store or the Amazon Appstore cannot
    // charge: the only billing client in this app is Play's. Say that plainly
    // rather than opening a sheet that fails.
    if (!storeType.canCharge) {
      return PurchaseResult.failure(
        'This copy came from the ${storeType.label}, where purchases are not '
            'available. Install No Tide Back from Google Play to buy coins.',
      );
    }

    // Without a licensing key a receipt cannot be verified, so a purchase would
    // be charged and then refused. Refuse before Play's sheet opens instead: the
    // player keeps their money and gets a sentence they can act on.
    if (!PlayVerifier.isConfigured && !kDebugMode) {
      return PurchaseResult.failure(
        'This build cannot confirm a purchase yet, so the store is closed. '
        'Nothing was charged. Please update the game when a fixed version is '
        'available.',
      );
    }

    final PurchaseResult? played = await _buyWithPlayBilling(sku);
    if (played != null) return played;

    // A debug build with no Play catalogue still needs to be walkable, and a
    // simulated grant is only ever reachable when nothing could have charged —
    // that is why it is gated on debug and on Play having offered no product.
    // (`_allowSimulatedPurchases` was handled before the Play attempt above.)
    if (kDebugMode) {
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        simulated: true,
        message: 'Sandbox grant (no Play catalogue in this build)',
      );
    }

    return PurchaseResult.failure(
      _lastPurchaseError ??
          'Google Play could not start this purchase. Try again, or check that '
              'this copy was installed from Play.',
    );
  }

  /// The last Play complaint, surfaced in the sheet so a failed purchase names
  /// its cause instead of showing a generic message.
  String? _lastPurchaseError;

  /// Raw notes from the last purchase attempt, for the diagnostics panel.
  ///
  /// Three rounds of fixing this from screenshots failed because every
  /// explanation fit the evidence equally well. This is the evidence: what Play
  /// actually returned, not what the app made of it. Deliberately plain text and
  /// deliberately verbose — it is only ever read when something is already
  /// broken.
  final List<String> _purchaseTrace = <String>[];

  /// The diagnostic lines gathered so far, oldest first.
  List<String> get purchaseTrace => List<String>.unmodifiable(_purchaseTrace);

  void _trace(String line) {
    _purchaseTrace.add(line);
    debugPrint('NTB purchase: $line');
  }

  static const bool _allowSimulatedPurchases =
      bool.fromEnvironment('NTB_ALLOW_SIMULATED_PURCHASES', defaultValue: false);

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
    _purchaseTrace
      ..clear()
      ..add('sku: $sku')
      ..add('rail: ${storeType.name} / canCharge: ${storeType.canCharge}')
      ..add('licensing key present: ${PlayVerifier.isConfigured}')
      ..add('uid: ${uid ?? '(not signed in)'}');

    await play.loadProducts(<String>[sku]);
    final PlayProduct? product = play.product(sku);
    _trace(product == null
        ? 'catalogue: Play did not return $sku'
        : 'catalogue: $sku ${product.price}');
    if (product == null) {
      _lastPurchaseError = 'Google Play does not offer "$sku" for this build '
          'yet. Add it in Play Console → Monetise → Products.';
      return null;
    }

    final PlayOutcome outcome = await play.buy(sku);
    _trace('buy(): status=${outcome.status} count=${outcome.purchases.length} '
        'message=${outcome.message ?? '-'}');
    if (outcome.isCancelled) return PurchaseResult.cancelledByUser();
    if (outcome.isPurchase == false) {
      return PurchaseResult.failure(
        outcome.message ?? 'Play did not complete the purchase.',
        sku: sku,
      );
    }

    final PlayPurchase purchase = outcome.purchases.first;
    _trace('purchase: state=${purchase.purchaseState} '
        'acknowledged=${purchase.acknowledged} '
        'order=${purchase.orderId.isEmpty ? '-' : purchase.orderId} '
        'products=${purchase.productIds.join(",")} '
        'token=${purchase.purchaseToken.isEmpty ? '(empty)' : "${purchase.purchaseToken.substring(0, purchase.purchaseToken.length < 8 ? purchase.purchaseToken.length : 8)}…"} '
        'jsonBytes=${purchase.originalJson.length} '
        'signatureBytes=${purchase.signature.length}');
    if (purchase.purchaseState == 1) {
      // Play says this order was **cancelled** — not pending, cancelled. It is
      // dead: it will never be delivered, and it must never be granted. Saying so
      // plainly matters because the previous wording told the player it was "still
      // processing ... nothing more will be charged", which is false for a
      // cancelled order and reads as a status update rather than an ending.
      return PurchaseResult(
        success: false,
        sku: sku,
        cancelled: true,
        transactionId: purchase.orderId.isNotEmpty
            ? purchase.orderId
            : purchase.purchaseToken,
        message: 'Google Play cancelled this order, so nothing was charged and '
            'nothing was unlocked. Google refunds any purchase the app does not '
            'confirm within three days — if money did leave your account it comes '
            'back on its own. Order ${purchase.orderId}.',
      );
    }
    if (purchase.purchaseState != 0) {
      // Pending: Play has a token but no money yet. Grant nothing, finish
      // nothing — Play re-delivers once the payment clears. This is *not* a
      // failure, and a tester who reads it as one buys again and is charged
      // twice, so it is reported as its own state and the `sku` travels with
      // it (the sheet keys its "watch this product" poll on that).
      return PurchaseResult(
        success: false,
        sku: sku,
        pending: true,
        transactionId: purchase.orderId.isNotEmpty
            ? purchase.orderId
            : purchase.purchaseToken,
        message: 'Google Play is still processing this payment. Nothing has '
            'been unlocked yet, and nothing more will be charged — it appears '
            'on its own once the payment clears.',
      );
    }
    _lastPurchase = purchase;
    final bool signatureOk = PlaySignature.verify(
      originalJson: purchase.originalJson,
      signature: purchase.signature,
    );
    _trace('signature: ${signatureOk ? "verified" : "DID NOT VERIFY"}');
    final bool verified = await _verifyWithPlayCopy(purchase);
    _trace('verify(): ${verified ? "accepted" : "refused"}');
    if (!verified) {
      // Do NOT finish: an unfinished purchase comes back, so the player is not
      // charged for nothing.
      _lastPurchaseError = 'Play accepted the payment but it could not be '
          'verified, so nothing was unlocked. It will re-check next launch — '
          'contact support with order ${purchase.orderId}.';
      return PurchaseResult.failure(
        _lastPurchaseError!,
        sku: sku,
        diagnostic: 'receipt refused by the signature check for $sku '
            '(order ${purchase.orderId}, token ${purchase.purchaseToken})',
      );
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
      final Map<String, dynamic>? after = await fetchPlayer();
      _trace('grant: ok — coins=${after?['coins']} '
          'multimedia=${after?['multimediaUnlocked']}');
    } catch (error) {
      _trace('grant: FAILED — $error');
      debugPrint('GameStore: Play purchase could not be persisted: $error');
      // The player has been charged. Leaving the purchase unfinishable but
      // acknowledged stops Play auto-refunding it out from under them (three
      // days, unacknowledged, is a refund — that is what produced a row of
      // "Canceled" emails), and the failure is recorded so the grant can be
      // completed by hand. A coin pack is still consumed, so the money is not
      // stranded behind an item the account now "owns" but never received.
      await _recordGrantFailure(
        sku: sku,
        orderId: purchase.orderId,
        reason: '$error',
      );
      await play.finish(
        purchase,
        productId: sku,
        consume: StoreSkus.coinsForSku(sku) != null,
      );
      return PurchaseResult(
        success: false,
        sku: sku,
        transactionId: result.transactionId,
        message: 'Google Play took the payment, but saving it to your account '
            'failed. Nothing lost — it is recorded against order '
            '${purchase.orderId} and will be added by support. Do not buy it '
            'again.',
        diagnostic: 'grant failed after payment: $error',
      );
    }

    // A receipt that did not verify locally is a bug in this app, not in the
    // purchase. It is recorded so a run of them is visible, but it never withholds
    // what Play already charged for.
    if (_verifier.signatureFailedFor(sku)) {
      await _recordGrantFailure(
        sku: sku,
        orderId: purchase.orderId,
        reason: "granted on Play's word; the receipt did not verify locally. "
            'Check the licensing key and the signing digest.',
      );
    }

    final bool consumed = await play.finish(
      _lastPurchase ?? purchase,
      productId: sku,
      consume: StoreSkus.coinsForSku(sku) != null,
    );
    _trace('finish(consume=${StoreSkus.coinsForSku(sku) != null}): '
        '${consumed ? "acknowledged" : "PLAY REFUSED - it will re-deliver"}');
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
        if (!await _verifyWithPlayCopy(purchase)) {
          // Deliberately left unfinished: Play will hand it back again, and the
          // player is not charged twice for it.
          debugPrint('GameStore: re-delivered $sku is unverified; left open');
          continue;
        }
        try {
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
        } catch (error) {
          // Money has moved. Record why the grant did not land, then finish the
          // purchase anyway: an unfinished one is auto-refunded after three days,
          // which would take the purchase away from a player who paid.
          debugPrint('GameStore: re-delivered $sku could not be granted: $error');
          await _recordGrantFailure(
            sku: sku,
            orderId: purchase.orderId,
            reason: 're-delivered: $error',
          );
        }
        await play.finish(
          purchase,
          productId: sku,
          consume: StoreSkus.coinsForSku(sku) != null,
        );
      }
    }
  }

  /// Applies a verified purchase to the Firestore economy ledger.
  /// Writes a paid purchase to `players/{uid}`.
  ///
  /// Returns the document snapshot the grant left behind, or null when the sku
  /// is unknown. Throws `PurchasePersistenceException` when the payment went
  /// through but the cloud write did not — the player has been charged, so the
  /// caller must say so rather than pretend it succeeded.
  /// Confirms [purchase] against a copy of itself that Play vouches for.
  ///
  /// Two things can make a perfectly good receipt fail verification, and both
  /// look identical from the outside — "Play accepted the payment and then the
  /// app granted nothing":
  ///
  ///   * **The bytes moved.** A receipt is signed over one exact JSON string. A
  ///     purchase that travelled through a `MethodChannel`, a `Map` and back out
  ///     again can be reserialised with different ordering or escaping, and the
  ///     signature no longer matches anything. So when the copy Play returns
  ///     from `queryPurchases` for the same token carries a receipt that differs,
  ///     that copy is the one to trust: it has not been round-tripped by us.
  ///   * **A second device or a reinstall.** `queryPurchases` is the account's
  ///     own list, so it is also where an unfinished order reappears.
  ///
  /// Billing never asks for consent here — if Play answers with nothing for the
  /// token, the original receipt is still checked on its own merits.
  Future<bool> _verifyWithPlayCopy(PlayPurchase purchase) async {
    if (await play.verifyPurchase(purchase)) return true;

    // Deliberately one retry, not a loop: the second opinion is either different
    // or it is the same receipt checked again.
    try {
      final List<PlayPurchase> owned = await play.restore();
      for (final PlayPurchase candidate in owned) {
        if (candidate.purchaseToken != purchase.purchaseToken) continue;
        if (candidate.originalJson == purchase.originalJson &&
            candidate.signature == purchase.signature) {
          break;
        }
        debugPrint('GameStore: re-checking ${purchase.productIds.first} against '
            'Play\'s own copy of the receipt');
        if (await play.verifyPurchase(candidate)) {
          _lastPurchase = candidate;
          return true;
        }
      }
    } catch (error) {
      debugPrint('GameStore._verifyWithPlayCopy: $error');
    }
    return false;
  }

  /// Play's own copy of the purchase that just verified, when it replaced the
  /// callback's copy. [PlayBilling.finish] takes the token, so only the token and
  /// the acknowledged flag matter — but the flag must not be stale.
  PlayPurchase? _lastPurchase;

  /// Records money that Google Play took and this app did not honour.
  ///
  /// A failed grant used to leave nothing behind but a log line on a device
  /// nobody inspects. Written to `players/{uid}/purchaseFailures/{id}`, it is the
  /// difference between "the store charged me and gave me nothing" being
  /// unanswerable and being a document support can read.
  Future<void> _recordGrantFailure({
    required String sku,
    required String orderId,
    required String reason,
  }) async {
    final String? userId = uid;
    if (userId == null) return;
    try {
      await _firestore
          .collection(StoreSkus.playersCollection)
          .doc(userId)
          .collection('purchaseFailures')
          .add(<String, dynamic>{
        'sku': sku,
        'orderId': orderId,
        'reason': reason,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('GameStore._recordGrantFailure: $error');
    }
  }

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
  /// Play's own purchase list and the `players/{uid}` document written by
  /// [applyPurchase] are the two records; between them a reinstall or a new
  /// device recovers the purchase. There is no third party to consult.
  Future<bool> restorePurchases() async {
    // Play first, when this is a Play install: `queryPurchases` is the account's
    // own list, so a reinstall or a new phone recovers everything without a
    // third party in between.
    if (storeType == StoreType.googlePlay) {
      final List<PlayPurchase> owned = await play.restore();
      // Mirror anything the device has proven but the account does not yet show.
      // This is the retry that makes a long-forgotten failed write heal itself.
      await _syncLedgerToCloud();
      _trace('restore(): Play holds ${owned.length} purchase(s)'
          '${owned.isEmpty ? "" : " — ${owned.map((PlayPurchase p) => "${p.productIds.join("+")}:state${p.purchaseState}").join(", ")}"}');
      bool restoredAny = false;
      for (final PlayPurchase purchase in owned) {
        for (final String sku in purchase.productIds) {
          if (!_knownSkus.contains(sku)) continue;
          final bool verified = await _verifyWithPlayCopy(purchase);
          if (!verified) {
            debugPrint('GameStore: unverified Play purchase $sku — skipped');
            continue;
          }
          try {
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
          } catch (error) {
            // Play has the money and the account now owns the item; acknowledge
            // it so Play does not refund it, and leave the grant to support.
            debugPrint('GameStore: restore grant failed for $sku: $error');
            await _recordGrantFailure(
              sku: sku,
              orderId: purchase.orderId,
              reason: 'restore: $error',
            );
            await play.finish(
              purchase,
              productId: sku,
              consume: StoreSkus.coinsForSku(sku) != null,
            );
            continue;
          }
          // Every restored purchase is finished, coin packs included. The grant
          // above is idempotent per order id, so consuming cannot pay twice —
          // but *not* consuming leaves the pack permanently owned, and Play then
          // refuses the next purchase of it with "you already own this item".
          await play.finish(
            purchase,
            productId: sku,
            consume: StoreSkus.coinsForSku(sku) != null,
          );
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

    // Nothing left to ask. Play's `queryPurchases` above is the account's own
    // list, and the Firestore document above that is where every grant is
    // recorded — a purchase made on another device is recovered from one or the
    // other. This returns false rather than guessing, so the sheet can say
    // "nothing to restore" honestly.
    return false;
  }
}
