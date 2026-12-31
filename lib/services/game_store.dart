import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'account_deletion.dart';
import 'backend_api.dart';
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
/// `PlayBilling.kt` and runs client-side checks on the returned purchase data.
/// There is no third-party billing SDK or hosted checkout. Purchase
/// verification and granting are server-side in the Cloudflare Worker
/// (`worker/`), reached through `BackendApi`; the client journals orders
/// locally and never grants a real purchase itself. Galaxy and Amazon installs are
/// recognised and told plainly that purchases are Play-only rather than failing
/// at the payment sheet. See `docs/payments.md` for the security release gate.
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
/// configured Firebase project (or offline). Firestore is the intended
/// cross-device copy; this cache is not an authority and its contents must not
/// be used to authorize a paid unlock or spend.
class _LocalPlayerCache {
  String? accountUid;
  int coins = 0;
  bool coinsLoaded = false;
  bool multimediaUnlocked = false;
  Map<String, dynamic>? profile;
  final Set<String> purchases = <String>{};

  /// Clears all values when Firebase Auth changes accounts. A cache from one UID
  /// must never make another UID appear to hold its balance or entitlements.
  void activate(String? uid) {
    if (accountUid == uid) return;
    clear();
    accountUid = uid;
  }

  /// Forgets the cached profile. Called when the account behind it is deleted,
  /// so nothing can resurrect a deleted player from memory.
  void clear() {
    accountUid = null;
    coins = 0;
    coinsLoaded = false;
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

enum CoinSpendStatus { spent, insufficientFunds, unavailable }

class CoinSpendResult {
  const CoinSpendResult(this.status, {this.balance});

  final CoinSpendStatus status;

  /// Effective balance after the attempted spend, including any device-ledger
  /// credits that have not yet reached Firestore.
  final int? balance;
}

class PurchaseResult {
  const PurchaseResult({
    required this.success,
    this.sku,
    this.transactionId,
    this.purchaseToken,
    this.cancelled = false,
    this.pending = false,
    this.message,
    this.messageKey,
    this.messageArgs,
    this.simulated = false,
    this.cloudSynced = false,
    this.accountUid,
    this.diagnostic,
  });

  final bool success;
  final String? sku;
  final String? transactionId;

  /// The Play purchase token for a real purchase. Carried so the journal can
  /// store it for Worker verification (`POST /verify-purchase` needs the
  /// token, not just the order id). Null for simulated/legacy results, which
  /// have no token to verify with.
  final String? purchaseToken;
  final bool cancelled;

  /// Play reports an order as pending. Nothing was granted yet. Distinct from a
  /// failure so the store does not invite a second purchase while it is open.
  final bool pending;
  final String? message;

  /// Localization key for [message]'s sentence, with [messageArgs] for
  /// its `{placeholders}`. The billing layer has no BuildContext, so it
  /// hands the store sheet the key and the sheet resolves it in the
  /// reader's language; [message] stays as the English/log fallback.
  final String? messageKey;
  final Map<String, String>? messageArgs;

  /// True when the entitlement came from a simulated purchase (debug builds
  /// without a billing rail available). Never trusted in release.
  final bool simulated;

  /// True once the entitlement is confirmed in `players/{uid}`. The UI must not
  /// tell the player their purchase is saved unless this is true.
  final bool cloudSynced;

  /// Firebase account that initiated or restored this purchase. The auth user
  /// may change while Play's sheet is open; never reassign that receipt to the
  /// newly selected Google account.
  final String? accountUid;

  /// The underlying error when a purchase failed, shown in the store's error
  /// dialog under the sentence a player can act on.
  ///
  /// Written for the developer, not the player: it is the only witness left when
  /// a payment completes on Play's side and no grant appears in the app, which is
  /// otherwise indistinguishable from "the receipt was refused" and from "the
  /// database write was refused". Without it that question takes days of guessing.
  final String? diagnostic;

  static PurchaseResult cancelledByUser() =>
      const PurchaseResult(
        success: false,
        cancelled: true,
        message: 'Purchase cancelled',
        messageKey: 'purchase.cancelled_simple',
      );

  static PurchaseResult failure(
    String message, {
    String? sku,
    String? accountUid,
    String? diagnostic,
    String? messageKey,
    Map<String, String>? messageArgs,
  }) =>
      PurchaseResult(
        success: false,
        message: message,
        sku: sku,
        accountUid: accountUid,
        diagnostic: diagnostic,
        messageKey: messageKey,
        messageArgs: messageArgs,
      );
}

/// The single place that talks to Firebase Auth, Firestore (economy +
/// entitlements) and the billing rail.
///
/// Product balances and entitlements are account-scoped and mirrored locally
/// and to Firestore. Play Billing is enabled for the current product SKUs.
/// Real purchase grants are verified and written by the Cloudflare Worker
/// backend (`BackendApi.verifyPurchase`); the client only journals orders
/// locally and finishes Play purchases after the Worker confirms. See
/// `docs/payments.md` for the exact verification and persistence boundaries.
class GameStore {
  GameStore({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    BackendApi? backendApi,
    PlayBilling? playBilling,
    @visibleForTesting bool? paidEconomyEnabledOverride,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _backendApi = backendApi ?? const BackendApi(),
        _playBillingOverride = playBilling,
        _paidEconomyEnabledOverride = paidEconomyEnabledOverride {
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
  /// [GameStore.buy] asks Play for the product, opens Play's sheet, records
  /// the grant locally and confirms it with the Worker backend before
  /// finishing the transaction. The verifier callback is diagnostic only;
  /// the Worker is the grant authority.
  late final PlayBilling play =
      _playBillingOverride ?? PlayBilling(verify: PlayVerifier().verify);

  final BackendApi _backendApi;
  final PlayBilling? _playBillingOverride;
  final bool? _paidEconomyEnabledOverride;

  bool get _paidEconomyEnabled =>
      _paidEconomyEnabledOverride ?? StoreSkus.paidEconomyEnabled;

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
  final Set<String> _cloudConfirmedPurchaseKeys = <String>{};

  String _purchaseReceiptKey(String accountUid, String orderId) =>
      '$accountUid\u0000$orderId';

  /// Replays client-accepted purchase journal entries for the active account.
  ///
  /// Public because the economy notifier calls it on launch and after sign-in:
  /// the two moments when an entry whose cloud mirror failed may be retried.
  /// Entries in this device journal are not trusted payment proof and cannot
  /// restore a purchase on another device by themselves.
  Future<void> replayVerifiedPurchases() => _paidEconomyEnabled
      ? _syncLedgerToCloud()
      : Future<void>.value();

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
  String? get uid {
    final String? current = _auth.currentUser?.uid;
    _local.activate(current);
    return current;
  }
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
  ///   • `[cloud_firestore/permission-denied]` — the deployed rules rejected
  ///     the player bootstrap or another schema write. Sign-in itself succeeded;
  ///     keep the session and local story available, then have the project owner
  ///     verify the rules/deployment rather than bouncing back to the splash.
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
      return 'Cloud save was refused by this project\'s Firestore rules. Sign-in '
          'still works locally; ask the project owner to verify the rules and '
          'deployment for this app.';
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
    _local.activate(null);
  }

  /// Deletes the account and everything stored for it — remote and local.
  ///
  /// Order matters, and it is the opposite of what feels natural:
  ///
  ///   1. [AccountDeletion] removes player content, the account document, its
  ///      restricted ledgers, and the login. Those server steps can fail.
  ///   2. Only then do we wipe the phone's copy.
  ///
  /// Wiping first would leave a player who lost signal mid-way with an empty
  /// game while their cloud account and story were still present — the worst
  /// of both. If any remote step throws, the local copy remains intact; the
  /// error message allows for partial progress on the server.
  ///
  /// The ledger rows under `players/{uid}/purchases` and failed-grant reports
  /// under `purchaseFailures` are removed by [AccountDeletion] after
  /// `players/{uid}` is deleted. Current rules make these ledgers server-owned
  /// and allow client deletion only after that parent is gone.
  Future<void> deleteAccount({
    required String expectedUid,
    AccountDeletion? deletion,
  }) async {
    final AccountDeletion service = deletion ?? AccountDeletion();

    final String? deletedUid = uid;
    if (deletedUid != expectedUid) {
      throw const AccountDeletionException(
        'The signed-in account changed before deletion began. No remote '
        'deletion was sent; choose the intended account and try again.',
      );
    }
    final String? avatarPath = deletedUid == null
        ? null
        : LocalStore.instance
            ?.readProfileForAccount(deletedUid)?['photoPath'] as String?;

    // Remote first. Any failure here is rethrown with the store untouched, so a
    // player who lost signal still has their game.
    // Bind the remote deletion to the UID captured above. The Auth session can
    // change between the provider's guard and this call, so AccountDeletion
    // checks the same target before issuing any Firestore mutation.
    await service.deleteAccount(expectedUid: expectedUid);

    // The account is gone, so every read of it is now meaningless. Forget the
    // in-memory cache and end the session before touching storage, or a pending
    // snapshot could write the deleted profile back to disk.
    _local.clear();
    await signOut();

    // Remove only this UID's local namespace. Other Google accounts and app-wide
    // settings may share the device and must survive this account deletion.
    if (deletedUid != null) {
      try {
        final IsarService? local = IsarService.available;
        if (local != null) {
          await local.clearAccount(deletedUid);
        } else {
          await LocalStore.instance?.clearAccount(deletedUid);
        }
      } catch (error) {
        debugPrint('GameStore.deleteAccount: local account wipe failed: $error');
      }
    }

    // The avatar is a file rather than a SharedPreferences value. Delete the
    // removed account's current path only; clearing the whole directory would
    // destroy photos belonging to other accounts parked on this device.
    await ProfilePhoto.discard(avatarPath);
  }

  // ------------------------------------------------------------------ firestore
  DocumentReference<Map<String, dynamic>> get _playerDoc =>
      _firestore.collection(StoreSkus.playersCollection).doc(uid!);

  /// Creates players/{uid} on first sign-in with the documented defaults.
  ///
  /// A durable local deletion marker takes precedence: after a partial deletion,
  /// recreating this document at sign-in would defeat the retry lock before the
  /// restore path had a chance to notice it. Missing local marker state also
  /// fails closed; the account can still authenticate, but no cloud document is
  /// created until local recovery state is available.
  Future<void> ensurePlayerDocument(User user) async {
    final LocalStore? local = LocalStore.instance;
    if (local == null || local.isAccountDeletionPending(user.uid)) {
      debugPrint(
        'GameStore.ensurePlayerDocument: skipped for ${user.uid}; local '
        'deletion recovery is pending or unavailable',
      );
      return;
    }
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
  /// A purchase that passes the current client checks must be visible locally,
  /// even if the cloud mirror is still failing — otherwise the app contradicts
  /// Play and the player sees a zeroed balance while holding an order. Only unsynchronized
  /// receipts are added to the mutable cloud balance; a receipt already applied
  /// to Firestore is historical evidence and must not restore coins the player
  /// has since spent.
  Future<Map<String, dynamic>?> fetchPlayer() async {
    final String? userId = uid;
    if (userId == null) return null;

    // Paid records are not loaded or replayed in the safe no-backend mode.
    if (_paidEconomyEnabled) {
      await _syncLedgerToCloud(accountUid: userId);
    }
    if (uid != userId) return null;
    final Map<String, dynamic> local = _localSnapshot();
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _playerDoc.get();
      if (uid != userId) return null;
      final Map<String, dynamic> cloud = snap.data() ?? <String, dynamic>{};
      if (!_paidEconomyEnabled) {
        _local
          ..coins = 0
          ..coinsLoaded = true
          ..multimediaUnlocked = true;
        final Map<String, dynamic> storyData = Map<String, dynamic>.from(cloud)
          ..remove(FirestoreFields.coins)
          ..remove(FirestoreFields.multimediaUnlocked)
          ..remove(FirestoreFields.unlockedEntitlements);
        return <String, dynamic>{
          ...local,
          ...storyData,
          FirestoreFields.coins: 0,
          FirestoreFields.multimediaUnlocked: true,
          FirestoreFields.unlockedEntitlements: const <String>[],
        };
      }
      final ({int coins, bool multimedia}) pending =
          await _pendingLedgerTotals(userId);
      if (uid != userId) return null;
      final int cloudCoins =
          (cloud[FirestoreFields.coins] as num?)?.toInt() ?? 0;
      final bool cloudPack =
          (cloud[FirestoreFields.multimediaUnlocked] as bool?) ?? false;
      final int coins = cloudCoins + pending.coins;
      final bool pack = cloudPack || pending.multimedia;
      _local
        ..coins = coins
        ..coinsLoaded = true
        ..multimediaUnlocked = pack;
      await LocalStore.instance?.setAccountFlags(userId, <String, Object?>{
        _balanceCacheKey: cloudCoins,
        _multimediaCacheKey: cloudPack,
      });
      if (uid != userId) return null;
      return <String, dynamic>{
        ...local,
        ...cloud,
        FirestoreFields.coins: coins,
        FirestoreFields.multimediaUnlocked: pack,
      };
    } catch (error) {
      debugPrint('GameStore.fetchPlayer: $error');
      return uid == userId ? local : null;
    }
  }

  Map<String, dynamic> _localSnapshot() {
    if (!_paidEconomyEnabled) {
      return <String, dynamic>{
        FirestoreFields.coins: 0,
        FirestoreFields.multimediaUnlocked: true,
        if (_local.profile != null) FirestoreFields.profile: _local.profile,
      };
    }
    final String? userId = uid;
    final ({int coins, bool multimedia}) pending = _ledgerTotals(userId);
    final int storedBalance = userId == null
        ? 0
        : (LocalStore.instance?.readAccountFlag(userId, _balanceCacheKey) as num?)
                ?.toInt() ??
            0;
    final bool storedPack = userId != null &&
        LocalStore.instance?.readAccountFlag(userId, _multimediaCacheKey) == true;
    final int coins = _local.coinsLoaded
        ? _local.coins
        : storedBalance + pending.coins;
    return <String, dynamic>{
      FirestoreFields.coins: coins,
      FirestoreFields.multimediaUnlocked:
          _local.multimediaUnlocked || storedPack || pending.multimedia,
      if (_local.profile != null) FirestoreFields.profile: _local.profile,
    };
  }

  // ------------------------------------------------------------------- economy
  /// Atomically deducts [cost] coins. Returns false when the balance is short,
  /// which makes the caller open the store sheet instead of unlocking.
  Future<CoinSpendResult> spendCoins(int cost) async {
    if (!_paidEconomyEnabled) {
      return const CoinSpendResult(CoinSpendStatus.unavailable);
    }
    final String? userId = uid;
    if (userId == null || cost <= 0) {
      return const CoinSpendResult(CoinSpendStatus.unavailable);
    }

    // A receipt may be present on this device before Firestore has accepted its
    // grant. Retry it before spending so a verified local credit can become a
    // cloud balance. If the network is still unavailable, the transaction below
    // may spend only what Firestore itself can confirm.
    await _syncLedgerToCloud(accountUid: userId);
    if (uid != userId) {
      return const CoinSpendResult(CoinSpendStatus.unavailable);
    }

    final DocumentReference<Map<String, dynamic>> doc =
        _firestore.collection(StoreSkus.playersCollection).doc(userId);

    try {
      final ({bool spent, int balance}) result =
          await _firestore.runTransaction<({bool spent, int balance})>(
        (Transaction tx) async {
          final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(doc);
          final Map<String, dynamic> data = snap.data() ?? <String, dynamic>{};
          final int coins =
              (data[FirestoreFields.coins] as num?)?.toInt() ?? 0;
          if (coins < cost) return (spent: false, balance: coins);
          final int remaining = coins - cost;
          tx.set(
            doc,
            <String, dynamic>{
              FirestoreFields.coins: remaining,
              FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
          return (spent: true, balance: remaining);
        },
      );

      final ({int coins, bool multimedia}) pending = _ledgerTotals(userId);
      final int effectiveBalance = result.balance + pending.coins;
      if (!result.spent) {
        final bool pendingCreditsWouldCover =
            pending.coins > 0 && effectiveBalance >= cost;
        return CoinSpendResult(
          pendingCreditsWouldCover
              ? CoinSpendStatus.unavailable
              : CoinSpendStatus.insufficientFunds,
          balance: effectiveBalance,
        );
      }

      if (uid == userId) {
        _local
          ..coins = effectiveBalance
          ..coinsLoaded = true;
        try {
          await LocalStore.instance?.setAccountFlags(
            userId,
            <String, Object?>{_balanceCacheKey: result.balance},
          );
        } catch (error) {
          // Firestore is authoritative for this spend. A cache-write failure
          // must not report the successful debit as though it did not happen.
          debugPrint('GameStore.spendCoins: local balance cache failed: $error');
        }
      }
      return CoinSpendResult(
        CoinSpendStatus.spent,
        balance: effectiveBalance,
      );
    } catch (error) {
      debugPrint('GameStore.spendCoins failed; refusing an unpersisted spend: $error');
      return CoinSpendResult(
        CoinSpendStatus.unavailable,
        balance: uid == userId ? _localSnapshot()[FirestoreFields.coins] as int? : null,
      );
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
    String? accountUid,
    bool simulated = false,
    String? purchaseToken,
  }) async {
    if (!_paidEconomyEnabled) return null;
    final String? userId = accountUid ?? uid;
    if (userId == null) return null;
    final int? coins = StoreSkus.coinsForSku(sku);
    if (coins != null) {
      await grantCoins(
        coins,
        sku: sku,
        orderId: orderId,
        accountUid: userId,
        simulated: simulated,
        purchaseToken: purchaseToken,
      );
    } else if (sku == StoreSkus.multimediaPack) {
      await grantMultimediaPackage(
        sku: sku,
        orderId: orderId,
        accountUid: userId,
        simulated: simulated,
        purchaseToken: purchaseToken,
      );
    } else {
      return null;
    }
    if (uid != userId) return null;
    return fetchPlayer();
  }

  // ------------------------------------------------ account-scoped purchase journal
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
  // The client writes each locally accepted purchase to the device journal
  // before attempting a Firestore mirror. This preserves a same-install recovery
  // path after a temporary write failure; it is not independent payment proof,
  // cannot survive uninstall reliably, and must not be treated as server authority.

  static const String _ledgerKey = 'purchases.verified';
  static const String _balanceCacheKey = 'economy.server_balance';
  static const String _multimediaCacheKey = 'economy.multimedia_unlocked';

  /// Orders that passed the current client-side checks, order id → record,
  /// scoped to the authenticated account. A purchase from one Google UID must
  /// not be replayed into another UID on a shared device. This journal is not
  /// trusted payment proof.
  Map<String, Map<String, Object?>> _decodeVerifiedLedger(Object? raw) {
    if (raw is! Map) return <String, Map<String, Object?>>{};
    return <String, Map<String, Object?>>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.value is Map)
          '${entry.key}': (entry.value as Map).map(
            (Object? key, Object? value) =>
                MapEntry<String, Object?>('$key', value),
          ),
    };
  }

  Map<String, Map<String, Object?>> _verifiedLedger([String? accountUid]) {
    final String? owner = accountUid ?? uid;
    if (owner == null) return <String, Map<String, Object?>>{};
    try {
      return _decodeVerifiedLedger(
        LocalStore.instance?.readAccountFlag(owner, _ledgerKey),
      );
    } catch (error) {
      debugPrint('GameStore._verifiedLedger: $error');
      return <String, Map<String, Object?>>{};
    }
  }

  /// Totals for purchase records the Worker has not confirmed yet. Synced
  /// receipts are historical evidence only; their value is already reflected in
  /// the mutable cloud balance and must never be added back after a spend.
  /// Rejected entries (the Worker refused them definitively) are excluded too:
  /// their value must never inflate the displayed balance.
  ({int coins, bool multimedia}) _ledgerTotals([String? accountUid]) {
    int coins = 0;
    bool multimedia = false;
    for (final Map<String, Object?> record
        in _verifiedLedger(accountUid).values) {
      if (record['cloudSynced'] == true || record['rejected'] == true) continue;
      final int amount = (record['coins'] as num?)?.toInt() ?? 0;
      coins += amount;
      if (record['multimedia'] == true) multimedia = true;
    }
    return (coins: coins, multimedia: multimedia);
  }

  /// Whether this exact order has been confirmed granted in Firestore (by the
  /// Worker, or by the legacy simulated local transaction).
  ///
  /// Callers use this after [applyPurchase]; a successful local journal write is
  /// not the same as a successful cloud transaction, and the UI must distinguish
  /// the two.
  bool purchaseIsCloudSynced({
    required String accountUid,
    required String transactionId,
  }) =>
      _verifiedLedger(accountUid)[transactionId]?['cloudSynced'] == true ||
      _cloudConfirmedPurchaseKeys
          .contains(_purchaseReceiptKey(accountUid, transactionId));

  /// Whether the Worker definitively refused this exact order (unknown
  /// product or receipt conflict). Terminal: the journal entry stays
  /// rejected, leaves the pending totals, and the Play purchase may be
  /// finished so Play stops re-delivering it.
  bool purchaseIsRejected({
    required String accountUid,
    required String transactionId,
  }) =>
      _verifiedLedger(accountUid)[transactionId]?['rejected'] == true;

  String _purchaseDocumentId(String orderId) =>
      orderId.contains('/') ? Uri.encodeComponent(orderId) : orderId;

  /// If a Firestore transaction committed but the process died before persisting
  /// its local acknowledgement, confirm the immutable order row before adding
  /// its amount to the displayed cloud balance. The transaction writes the row
  /// and balance atomically, so an existing matching row means that grant is
  /// already in the fetched balance.
  Future<({int coins, bool multimedia})> _pendingLedgerTotals(
    String accountUid,
  ) async {
    final Map<String, Map<String, Object?>> ledger = _verifiedLedger(accountUid);
    final List<String> committedOrders = <String>[];
    final DocumentReference<Map<String, dynamic>> player =
        _firestore.collection(StoreSkus.playersCollection).doc(accountUid);

    for (final MapEntry<String, Map<String, Object?>> entry in ledger.entries) {
      if (entry.value['cloudSynced'] == true ||
          entry.value['rejected'] == true) {
        continue;
      }
      final String sku = '${entry.value['sku'] ?? ''}';
      try {
        final DocumentSnapshot<Map<String, dynamic>> receipt = await player
            .collection('purchases')
            .doc(_purchaseDocumentId(entry.key))
            .get(const GetOptions(source: Source.server));
        if (receipt.exists && receipt.data()?['sku'] == sku) {
          committedOrders.add(entry.key);
          _cloudConfirmedPurchaseKeys.add(
            _purchaseReceiptKey(accountUid, entry.key),
          );
        }
      } catch (_) {
        // The next cloud fetch may be offline or permission-denied. Try the
        // cache only as evidence of an atomic commit; otherwise leave the amount
        // pending rather than silently discarding a verified local receipt.
        try {
          final DocumentSnapshot<Map<String, dynamic>> receipt = await player
              .collection('purchases')
              .doc(_purchaseDocumentId(entry.key))
              .get(const GetOptions(source: Source.cache));
          if (receipt.exists && receipt.data()?['sku'] == sku) {
            committedOrders.add(entry.key);
            _cloudConfirmedPurchaseKeys.add(
              _purchaseReceiptKey(accountUid, entry.key),
            );
          }
        } catch (_) {
          // No cached receipt either: keep this client-accepted order pending.
        }
      }
    }

    if (committedOrders.isNotEmpty) {
      final LocalStore store = LocalStore.instance ?? await LocalStore.open();
      await store.updateAccountFlags<void>(
        accountUid,
        (Map<String, dynamic> flags) {
          final Map<String, Map<String, Object?>> current =
              _decodeVerifiedLedger(flags[_ledgerKey]);
          for (final String orderId in committedOrders) {
            final Map<String, Object?>? record = current[orderId];
            if (record == null) continue;
            record['cloudSynced'] = true;
            current[orderId] = record;
          }
          flags[_ledgerKey] = current;
        },
      );
    }
    return _ledgerTotals(accountUid);
  }

  /// Records a Play order accepted by the current client checks before anything
  /// else is tried. This local record is not trusted payment proof.
  ///
  /// Idempotent by order id: Play re-delivers, and a purchase must never pay out
  /// twice. Returns false when this order was already recorded.
  Future<bool> _recordVerified({
    required String accountUid,
    required String orderId,
    required String sku,
    int coins = 0,
    bool multimedia = false,
    bool simulated = false,
    String? purchaseToken,
  }) async {
    if (orderId.isEmpty) return false;
    final LocalStore store = LocalStore.instance ?? await LocalStore.open();
    return store.updateAccountFlags<bool>(
      accountUid,
      (Map<String, dynamic> flags) {
        final Map<String, Map<String, Object?>> ledger =
            _decodeVerifiedLedger(flags[_ledgerKey]);
        if (ledger.containsKey(orderId)) {
          // A re-delivery may carry the token a pre-cutover journal entry
          // never stored; backfill it so the Worker sync can verify this
          // order without asking Play again.
          final Map<String, Object?>? existing = ledger[orderId];
          if (existing != null &&
              purchaseToken != null &&
              purchaseToken.isNotEmpty &&
              existing['token'] == null) {
            existing['token'] = purchaseToken;
            ledger[orderId] = existing;
            flags[_ledgerKey] = ledger;
          }
          return false;
        }
        ledger[orderId] = <String, Object?>{
          'sku': sku,
          'coins': coins,
          'multimedia': multimedia,
          'cloudSynced': false,
          if (purchaseToken != null && purchaseToken.isNotEmpty)
            'token': purchaseToken,
          if (simulated) 'simulated': true,
          'at': DateTime.now().toUtc().toIso8601String(),
        };
        flags[_ledgerKey] = ledger;
        return true;
      },
    );
  }

  /// True when Play still has an unconfirmed order for this account.
  ///
  /// A pending order is Play's own state, not the app's: a test licence can sit
  /// in "pending purchase" for a while, and nothing is granted until it clears.
  /// The store used to say nothing about this, so a player who had just paid saw
  /// an untouched balance and assumed the purchase had been stolen.
  Future<bool> hasPendingPlayOrders() async {
    if (!_paidEconomyEnabled || storeType != StoreType.googlePlay) {
      return false;
    }
    try {
      final List<PlayPurchase> owned = await play.restore();
      final Set<String> pendingSkus = <String>{
        for (final PlayPurchase purchase in owned)
          if (purchase.isPending) ...purchase.productIds,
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
    if (!_paidEconomyEnabled) return true;
    if (_local.multimediaUnlocked) return true;
    final Map<String, dynamic>? doc = await fetchPlayer();
    final bool owned =
        (doc?[FirestoreFields.multimediaUnlocked] as bool?) ?? false;
    if (owned) _local.multimediaUnlocked = true;
    return owned;
  }

  /// Journals an order for granting. [orderId] makes local/cloud processing
  /// idempotent; the grant itself is confirmed by the Worker from
  /// [purchaseToken] (see `_confirmEntryWithWorker`) — this method alone
  /// proves nothing to a server.
  Future<void> grantCoins(
    int amount, {
    required String sku,
    String? orderId,
    String? accountUid,
    bool simulated = false,
    String? purchaseToken,
  }) async {
    if (!_paidEconomyEnabled) return;
    final String? userId = accountUid ?? uid;
    final int? expectedAmount = StoreSkus.coinsForSku(sku);
    if (userId == null || expectedAmount == null || amount != expectedAmount) {
      debugPrint('GameStore.grantCoins: account or SKU amount mismatch');
      return;
    }
    final String normalizedOrderId = orderId?.trim().isNotEmpty == true
        ? orderId!.trim()
        : 'local_${sku}_${DateTime.now().microsecondsSinceEpoch}';

    // Record the locally accepted order first. A duplicate Play delivery is a
    // no-op locally as well as in Firestore; otherwise the cache could be inflated even
    // though the transaction correctly refused to add coins a second time.
    final bool recorded = await _recordVerified(
      accountUid: userId,
      orderId: normalizedOrderId,
      sku: sku,
      coins: amount,
      simulated: simulated,
      purchaseToken: purchaseToken,
    );
    if (!recorded) {
      await _syncLedgerToCloud(accountUid: userId);
      return;
    }

    if (_local.accountUid == userId) _local.coins += expectedAmount;
    await _syncLedgerToCloud(accountUid: userId);
  }

  /// Mutates one journal record in place, preserving sibling rows recorded
  /// while the mutation was in flight.
  Future<void> _updateLedgerRecord(
    String userId,
    String orderId,
    void Function(Map<String, Object?> record) mutate,
  ) async {
    final LocalStore store = LocalStore.instance ?? await LocalStore.open();
    await store.updateAccountFlags<void>(
      userId,
      (Map<String, dynamic> flags) {
        final Map<String, Map<String, Object?>> ledger =
            _decodeVerifiedLedger(flags[_ledgerKey]);
        final Map<String, Object?>? record = ledger[orderId];
        if (record == null) return;
        mutate(record);
        ledger[orderId] = record;
        flags[_ledgerKey] = ledger;
      },
    );
  }

  /// Finds the Play purchase token for a journaled order that predates token
  /// storage, by matching Play's owned-purchases list on order id.
  Future<String?> _playTokenForOrder(String orderId) async {
    try {
      final List<PlayPurchase> owned = await play.restore();
      for (final PlayPurchase purchase in owned) {
        if (purchase.orderId == orderId && purchase.purchaseToken.isNotEmpty) {
          return purchase.purchaseToken;
        }
      }
    } catch (error) {
      debugPrint('GameStore._playTokenForOrder: $error');
    }
    return null;
  }

  /// Confirms one journaled real order with the Worker backend.
  ///
  /// The Worker is the grant authority: it verifies the purchase token
  /// against the Play Developer API and commits the receipt plus its player
  /// effect atomically in Firestore, then acknowledges the purchase with
  /// Google. This client only learns the verdict:
  ///
  ///  * verified — mark the journal entry synced. The caller may now finish
  ///    (consume/acknowledge) the Play purchase.
  ///  * rejected — the Worker definitively refused (unknown product or
  ///    receipt conflict). Mark the entry rejected so it leaves the pending
  ///    totals and is never retried, record a purchase failure for support,
  ///    and let the caller finish the Play purchase to stop re-delivery.
  ///  * unavailable — network/server failure, or the Worker could not get a
  ///    verdict from Google (its 401 conflates an invalid token with a
  ///    failed lookup). Leave the entry pending untouched: the next launch,
  ///    restore, or Play re-delivery retries. NEVER finish the purchase on
  ///    this outcome — finishing (consuming) before the Worker has granted
  ///    can strand a paid purchase with no recovery path.
  Future<void> _confirmEntryWithWorker(
    String userId,
    MapEntry<String, Map<String, Object?>> entry,
    String orderId,
  ) async {
    final String sku = '${entry.value['sku'] ?? ''}';
    String? token = entry.value['token'] as String?;
    if (token == null || token.isEmpty) {
      // Pre-cutover journal entries never stored the token. Resolve it from
      // Play's own owned-purchases list by order id.
      token = await _playTokenForOrder(orderId);
    }
    if (token == null || token.isEmpty) {
      debugPrint(
        'GameStore._confirmEntryWithWorker($orderId): no purchase token '
        'available; entry stays pending',
      );
      return;
    }

    final PurchaseVerification verdict = await _backendApi.verifyPurchase(
      purchaseToken: token,
      productId: sku,
      userId: userId,
    );
    switch (verdict) {
      case PurchaseVerification.verified:
        _cloudConfirmedPurchaseKeys
            .add(_purchaseReceiptKey(userId, orderId));
        await _updateLedgerRecord(
          userId,
          orderId,
          (Map<String, Object?> record) {
            record['cloudSynced'] = true;
            record['token'] = token;
          },
        );
        // Refresh the cached cloud balance from the document the Worker just
        // wrote, so the offline mirror agrees with the grant.
        try {
          final DocumentSnapshot<Map<String, dynamic>> snap = await _firestore
              .collection(StoreSkus.playersCollection)
              .doc(userId)
              .get(const GetOptions(source: Source.server));
          final Map<String, dynamic>? doc = snap.data();
          if (doc != null) {
            final LocalStore store =
                LocalStore.instance ?? await LocalStore.open();
            final int cloudCoins =
                (doc[FirestoreFields.coins] as num?)?.toInt() ?? 0;
            final bool cloudPack =
                doc[FirestoreFields.multimediaUnlocked] == true;
            await store.updateAccountFlags<void>(
              userId,
              (Map<String, dynamic> flags) {
                flags[_balanceCacheKey] = cloudCoins;
                flags[_multimediaCacheKey] = cloudPack;
              },
            );
          }
        } catch (_) {
          // Cache refresh is best-effort; the live document stream corrects it.
        }
      case PurchaseVerification.rejected:
        await _updateLedgerRecord(
          userId,
          orderId,
          (Map<String, Object?> record) {
            record['rejected'] = true;
            record['token'] = token;
          },
        );
        await _recordGrantFailure(
          accountUid: userId,
          sku: sku,
          orderId: orderId,
          reason: 'worker rejected purchase verification',
        );
      case PurchaseVerification.unavailable:
        debugPrint(
          'GameStore._confirmEntryWithWorker($orderId): worker unavailable; '
          'entry stays pending for retry',
        );
    }
  }

  /// Retries each locally journaled purchase the Worker may not have granted
  /// yet. The journal is recovery state, not trusted purchase proof: real
  /// orders are confirmed by the Worker from their stored purchase token
  /// (`_confirmEntryWithWorker`), and only simulated/debug entries keep the
  /// old client-side transaction below.
  ///
  /// This is the retry that was missing. Without it, a purchase whose grant
  /// failed at the moment of sale was never confirmed again, so a reinstall
  /// or another device saw an empty account while the money was long gone.
  ///
  /// Safe to call on every launch: the Worker grant is idempotent per order
  /// (an existing receipt grants nothing twice), so a replay cannot pay twice.
  Future<void> _syncLedgerToCloud({String? accountUid}) async {
    if (!_paidEconomyEnabled) return;
    final String? userId = accountUid ?? uid;
    if (userId == null || uid != userId) return;

    final LocalStore store = LocalStore.instance ?? await LocalStore.open();
    final Map<String, Map<String, Object?>> ledger =
        _verifiedLedger(userId);
    if (ledger.isEmpty) return;

    final DocumentReference<Map<String, dynamic>> player =
        _firestore.collection(StoreSkus.playersCollection).doc(userId);

    for (final MapEntry<String, Map<String, Object?>> entry in ledger.entries) {
      if (entry.value['cloudSynced'] == true ||
          entry.value['rejected'] == true) {
        continue;
      }
      final String sku = '${entry.value['sku'] ?? ''}';
      final int? grant = StoreSkus.coinsForSku(sku);
      final bool grantsMultimedia = sku == StoreSkus.multimediaPack;
      if (grant == null && !grantsMultimedia) {
        debugPrint('GameStore._syncLedgerToCloud: unknown SKU in local ledger: $sku');
        continue;
      }

      final String orderId = entry.key;

      // Real orders are granted by the Worker, which verifies the purchase
      // token against the Play Developer API and commits receipt + effect
      // atomically server-side. Simulated (debug) entries and pre-cutover
      // `local_`-keyed dev grants carry no Play token to verify and keep the
      // client-side transaction below.
      if (entry.value['simulated'] != true && !orderId.startsWith('local_')) {
        await _confirmEntryWithWorker(userId, entry, orderId);
        continue;
      }

      final DocumentReference<Map<String, dynamic>> purchase =
          player.collection('purchases').doc(_purchaseDocumentId(orderId));

      try {
        // Commit the receipt and its effect atomically. A crash after the cloud
        // transaction but before the local acknowledgement is safe: replay sees
        // the immutable receipt row and does not grant the same order again.
        final int cloudBalance = await _firestore.runTransaction<int>(
          (Transaction tx) async {
            final DocumentSnapshot<Map<String, dynamic>> existing =
                await tx.get(purchase);
            final DocumentSnapshot<Map<String, dynamic>> snapshot =
                await tx.get(player);
            final Map<String, dynamic> data =
                snapshot.data() ?? <String, dynamic>{};
            final int coins =
                (data[FirestoreFields.coins] as num?)?.toInt() ?? 0;

            if (existing.exists) {
              final String? existingSku = existing.data()?['sku'] as String?;
              if (existingSku != null && existingSku != sku) {
                throw StateError(
                  'Purchase order $orderId already belongs to $existingSku.',
                );
              }
              return coins;
            }

            tx.set(
              player,
              <String, dynamic>{
                if (grant != null) FirestoreFields.coins: coins + grant,
                if (grantsMultimedia) ...<String, dynamic>{
                  FirestoreFields.multimediaUnlocked: true,
                  FirestoreFields.unlockedEntitlements:
                      FieldValue.arrayUnion(<String>[sku]),
                },
                FirestoreFields.updatedAt: FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
            tx.set(purchase, <String, dynamic>{
              'sku': sku,
              if (grant != null) 'coins': grant,
              'store': storeType.name,
              if (entry.value['simulated'] == true) 'simulated': true,
              'createdAt': FieldValue.serverTimestamp(),
            });
            return coins + (grant ?? 0);
          },
        );
        _cloudConfirmedPurchaseKeys.add(_purchaseReceiptKey(userId, orderId));

        // Preserve other ledger rows recorded while the transaction was in
        // flight, and acknowledge only the specific order just committed.
        await store.updateAccountFlags<void>(
          userId,
          (Map<String, dynamic> flags) {
            final Map<String, Map<String, Object?>> current =
                _decodeVerifiedLedger(flags[_ledgerKey]);
            final Map<String, Object?>? record = current[orderId];
            if (record == null) return;
            record['cloudSynced'] = true;
            current[orderId] = record;
            flags[_ledgerKey] = current;
            flags[_balanceCacheKey] = cloudBalance;
            if (grantsMultimedia) flags[_multimediaCacheKey] = true;
          },
        );
      } catch (error) {
        // Rules not deployed, offline, or a conflicting receipt. The device
        // record stays pending; the next launch retries without changing the
        // cloud balance twice.
        debugPrint('GameStore._syncLedgerToCloud($orderId): $error');
      }
    }
  }

  /// Grants the Multimedia Package (permanent, two-way unlock).
  Future<void> grantMultimediaPackage({
    required String sku,
    String? orderId,
    String? accountUid,
    bool simulated = false,
    String? purchaseToken,
  }) async {
    if (!_paidEconomyEnabled) return;
    final String? userId = accountUid ?? uid;
    if (userId == null || sku != StoreSkus.multimediaPack) return;
    final String normalizedOrderId = orderId?.trim().isNotEmpty == true
        ? orderId!.trim()
        : 'local_${sku}_${DateTime.now().microsecondsSinceEpoch}';
    final bool recorded = await _recordVerified(
      accountUid: userId,
      orderId: normalizedOrderId,
      sku: sku,
      multimedia: true,
      simulated: simulated,
      purchaseToken: purchaseToken,
    );
    if (!recorded) {
      await _syncLedgerToCloud(accountUid: userId);
      return;
    }
    if (_local.accountUid == userId) {
      _local
        ..multimediaUnlocked = true
        ..purchases.add(normalizedOrderId);
    }
    await _syncLedgerToCloud(accountUid: userId);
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
  bool get hasConfiguredRail =>
      _paidEconomyEnabled && storeType.canCharge && play.canCharge;

  /// Buys a SKU through Google Play and returns the result.
  ///
  /// The method journals accepted orders locally (with their purchase token),
  /// attempts Worker confirmation, and returns `cloudSynced` separately.
  /// Verification and granting happen server-side in the Worker; see
  /// `docs/payments.md` for the boundaries.
  Future<PurchaseResult> buy(String sku) async {
    final String? accountUid = uid;
    if (accountUid == null) {
      return PurchaseResult.failure(
        'Sign in with Google first — purchases are saved to your account.',
      );
    }
    if (!_paidEconomyEnabled) {
      return PurchaseResult.failure(
        'Purchases are disabled in this version. All premium story content is '
        'included for free.',
        sku: sku,
        accountUid: accountUid,
      );
    }

    // An entitlement is permanent, so asking again is always a mistake. Caught
    // here rather than only in the sheet: every purchase funnels through this
    // point, where we can avoid opening checkout for an account that already owns it.
    if (sku == StoreSkus.multimediaPack && await ownsMultimediaPackage()) {
      return PurchaseResult(
        success: false,
        sku: sku,
        accountUid: accountUid,
        message: 'This account already owns the Multimedia Package. Nothing was '
            'charged.',
        messageKey: 'purchase.already_owns',
      );
    }
    if (uid != accountUid) {
      return PurchaseResult.failure(
        'The signed-in account changed. Choose the account to use and try again.',
        sku: sku,
        messageKey: 'purchase.account_changed',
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

    // A release build without the licensing key disables checkout because the
    // local signature diagnostic is not configured. A key's presence does not
    // provide trusted server verification or secure Firestore economy writes.
    if (!PlayVerifier.isConfigured && !kDebugMode) {
      return PurchaseResult.failure(
        'This build cannot confirm a purchase yet, so the store is closed. '
        'Nothing was charged. Please update the game when a fixed version is '
        'available.',
      );
    }

    final PurchaseResult? played =
        await _buyWithPlayBilling(sku, accountUid: accountUid);
    if (played != null) return played;

    // A debug build with no Play catalogue still needs to be walkable, and a
    // simulated grant is only ever reachable when nothing could have charged —
    // that is why it is gated on debug and on Play having offered no product.
    if (kDebugMode) {
      return PurchaseResult(
        success: true,
        sku: sku,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        simulated: true,
        accountUid: accountUid,
        message: 'Sandbox grant (no Play catalogue in this build)',
        messageKey: 'purchase.sandbox_grant',
      );
    }

    return PurchaseResult.failure(
      _lastPurchaseError ??
          'Google Play could not start this purchase. Try again, or check that '
              'this copy was installed from Play.',
      messageKey: _lastPurchaseErrorKey ?? 'purchase.start_failed',
      messageArgs: _lastPurchaseErrorArgs,
    );
  }

  /// The last Play complaint, surfaced in the sheet so a failed purchase names
  /// its cause instead of showing a generic message.
  String? _lastPurchaseError;

  /// The localization key (and args) for [_lastPurchaseError]'s sentence,
  /// set everywhere the string is, so the sheet can resolve it.
  String? _lastPurchaseErrorKey;
  Map<String, String>? _lastPurchaseErrorArgs;

  /// The purchase path's own account of what happened, in order.
  ///
  /// It no longer reaches the player: the store showed it behind a "WHAT PLAY
  /// SAID" button while a wrong state constant was refusing every genuine
  /// purchase, and that button is gone now that purchases work. The lines remain
  /// because they are what made the bug findable at all — a fresh report of
  /// "I paid and got nothing" should be answerable from `adb logcat`, not from
  /// five rounds of guessing.
  final List<String> _purchaseTrace = <String>[];

  void _trace(String line) {
    // Bounded: this runs for the life of the process, and a player can open the
    // store many times. Only the tail of the last attempt is ever interesting.
    if (_purchaseTrace.length >= 200) _purchaseTrace.removeAt(0);
    _purchaseTrace.add(line);
    debugPrint('NTB purchase: $line');
  }


  /// The direct Google Play rail.
  ///
  /// Returns null when Play could not offer the product (so the caller can say
  /// why), and a result once Play's sheet has returned. The current sequence is:
  ///
  ///   buy → local receipt journal (with purchase token) → Worker verification
  ///   + grant → finish (consume or acknowledge) ONLY after the Worker
  ///   confirms, or definitively rejects
  ///
  /// Finishing before the journal is recorded risks losing a paid grant after
  /// a crash; finishing before the Worker confirms risks stranding it forever
  /// (a consumed token can no longer be verified). When the Worker is
  /// unreachable the result therefore reports success with
  /// `cloudSynced == false` and the purchase stays unfinished for replay.
  Future<PurchaseResult?> _buyWithPlayBilling(
    String sku, {
    required String accountUid,
  }) async {
    _purchaseTrace
      ..clear()
      ..add('sku: $sku')
      ..add('rail: ${storeType.name} / canCharge: ${storeType.canCharge}')
      ..add('licensing key present: ${PlayVerifier.isConfigured}')
      ..add('uid: $accountUid');

    await play.loadProducts(<String>[sku]);
    if (uid != accountUid) {
      return PurchaseResult.failure(
        'The signed-in account changed before checkout started. Nothing was '
        'charged.',
        sku: sku,
        accountUid: accountUid,
      );
    }
    final PlayProduct? product = play.product(sku);
    _trace(product == null
        ? 'catalogue: Play did not return $sku'
        : 'catalogue: $sku ${product.price}');
    if (product == null) {
      _lastPurchaseError = 'Google Play does not offer "$sku" for this build '
          'yet. Add it in Play Console → Monetise → Products.';
      _lastPurchaseErrorKey = 'purchase.not_offered';
      _lastPurchaseErrorArgs = <String, String>{'sku': sku};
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
        messageKey: outcome.message == null ? 'purchase.play_incomplete' : null,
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
    if (purchase.isPending) {
      // Pending is a specific Play state, not a catch-all for a missing or
      // unreadable state. Grant nothing and leave it unfinished for Play to
      // deliver again if/when payment clears.
      return PurchaseResult(
        success: false,
        sku: sku,
        accountUid: accountUid,
        pending: true,
        transactionId: purchase.orderId.isNotEmpty
            ? purchase.orderId
            : purchase.purchaseToken,
        message: 'Google Play is still processing this order. Nothing has been '
            'unlocked yet. Check back after the order updates, and do not start '
            'another purchase while it is pending.',
        messageKey: 'purchase.processing_order',
      );
    }
    if (!purchase.isPurchased) {
      final String orderReference = purchase.orderId.isNotEmpty
          ? purchase.orderId
          : '(not provided)';
      final String message = purchase.isUnspecified
          ? 'Google Play did not confirm that this order completed. Nothing was '
              'unlocked. Check the order in Google Play; if a charge appears, '
              'contact support with order $orderReference.'
          : 'Google Play returned an unreadable order status. Nothing was '
              'unlocked or finished; check again later or contact support with '
              'order $orderReference.';
      return PurchaseResult.failure(
        message,
        sku: sku,
        accountUid: accountUid,
        diagnostic: 'purchase state ${purchase.purchaseState} is not purchased',
        messageKey: purchase.isUnspecified
            ? 'purchase.unconfirmed_order'
            : 'purchase.unreadable_order',
        messageArgs: <String, String>{'order': orderReference},
      );
    }
    if (!purchase.productIds.contains(sku)) {
      return PurchaseResult.failure(
        'Google Play returned a different product than the one selected. The '
        'order was not applied; contact support with order ${purchase.orderId}.',
        sku: sku,
        accountUid: accountUid,
        messageKey: 'purchase.wrong_product',
        messageArgs: <String, String>{'order': purchase.orderId},
        diagnostic: 'checkout requested $sku but Play returned '
            '${purchase.productIds.join(', ')}',
      );
    }
    final bool signatureOk = PlaySignature.verify(
      originalJson: purchase.originalJson,
      signature: purchase.signature,
    );
    _trace('local signature diagnostic: '
        '${signatureOk ? "valid" : "mismatch"}');
    // No local verdict gates the grant: the Worker verifies the purchase
    // token against the Play Developer API and is the only grant authority.
    // The signature check above stays a diagnostic trace only — a local
    // refusal must never veto a purchase the Worker would accept.
    _trace('verify: delegated to Worker backend');

    final PurchaseResult result = PurchaseResult(
      success: true,
      sku: sku,
      accountUid: accountUid,
      transactionId: purchase.orderId.isNotEmpty
          ? purchase.orderId
          : purchase.purchaseToken,
      purchaseToken: purchase.purchaseToken,
      message: 'Paid with Google Play (${product.price}).',
      messageKey: 'purchase.paid_play',
      messageArgs: <String, String>{'price': product.price},
    );

    // Journal first, attempt the cloud mirror, then finish. `applyPurchase` is
    // idempotent per order id, so a re-delivery cannot grant the order twice.
    bool cloudSynced = false;
    try {
      await applyPurchase(result);
      final Map<String, dynamic>? after = await fetchPlayer();
      final String? transactionId = result.transactionId;
      cloudSynced = transactionId != null &&
          purchaseIsCloudSynced(
            accountUid: accountUid,
            transactionId: transactionId,
          );
      _trace('grant: ${cloudSynced ? "worker confirmed" : "pending worker confirmation"} '
          '— coins=${after?['coins']} '
          'multimedia=${after?['multimediaUnlocked']}');
    } catch (error) {
      _trace('grant: FAILED — $error');
      debugPrint('GameStore: Play purchase could not be persisted: $error');
      // The player has been charged. Record the grant failure, but do NOT
      // finish the Play order: `applyPurchase` threw before the journal could
      // be trusted, and Play re-delivery is the recovery path. Finishing
      // (consuming) now could strand a paid purchase with no token left to
      // verify and no journal entry to replay.
      await _recordGrantFailure(
        accountUid: accountUid,
        sku: sku,
        orderId: purchase.orderId,
        reason: '$error',
      );
      return PurchaseResult(
        success: false,
        sku: sku,
        accountUid: accountUid,
        transactionId: result.transactionId,
        message: 'Google Play reports a completed order, but the app could not '
            'save the grant to your account. Do not buy it again. Contact support '
            'with order ${purchase.orderId}.',
        messageKey: 'purchase.order_unconfirmed',
        messageArgs: <String, String>{'order': purchase.orderId},
        diagnostic: 'grant failed after payment: $error',
      );
    }

    final bool rejected = result.transactionId != null &&
        purchaseIsRejected(
          accountUid: accountUid,
          transactionId: result.transactionId!,
        );

    if (rejected) {
      // The Worker definitively refused this order (the failure record was
      // written during sync). Finish it so Play stops re-delivering a
      // purchase that can never grant; nothing was unlocked.
      await play.finish(
        purchase,
        productId: sku,
        consume: StoreSkus.coinsForSku(sku) != null,
      );
      return PurchaseResult.failure(
        'Google Play reports a completed order, but the purchase could not '
        'be verified. Nothing was unlocked. Contact support with order '
        '${purchase.orderId}.',
        sku: sku,
        accountUid: accountUid,
        messageKey: 'purchase.unverified_order',
        messageArgs: <String, String>{'order': purchase.orderId},
        diagnostic:
            'worker rejected purchase verification for $sku (order ${purchase.orderId})',
      );
    }

    if (!cloudSynced) {
      // Worker unavailable: the journal holds the order (with its token) as
      // pending credit, and launch/restore replay will confirm it. Do NOT
      // finish — consuming before the Worker grants can strand the purchase.
      _trace('grant: worker unavailable — left unfinished for retry');
      return PurchaseResult(
        success: true,
        sku: result.sku,
        accountUid: result.accountUid,
        transactionId: result.transactionId,
        message: result.message,
        messageKey: result.messageKey,
        messageArgs: result.messageArgs,
        cloudSynced: false,
      );
    }

    final bool consumed = await play.finish(
      purchase,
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
      accountUid: result.accountUid,
      transactionId: result.transactionId,
      message: result.message,
      messageKey: result.messageKey,
      messageArgs: result.messageArgs,
      cloudSynced: cloudSynced,
    );
  }

  /// Finishes purchases Play handed back that were never completed.
  ///
  /// Without this, a player who paid and then lost the app to a crash may not
  /// see the grant until Play reports the order again. This recovery path handles
  /// only purchased orders returned by BillingClient.
  Future<void> _recoverDelivered(List<PlayPurchase> purchases) async {
    if (!_paidEconomyEnabled) return;
    final String? accountUid = uid;
    if (accountUid == null) return;
    for (final PlayPurchase purchase in purchases) {
      if (!purchase.isPurchased) continue;
      for (final String sku in purchase.productIds) {
        if (!_knownSkus.contains(sku)) continue;
        final PurchaseResult result = PurchaseResult(
          success: true,
          sku: sku,
          accountUid: accountUid,
          transactionId: purchase.orderId.isNotEmpty
              ? purchase.orderId
              : purchase.purchaseToken,
          purchaseToken: purchase.purchaseToken,
          message: 'Recovered a purchase Play re-delivered.',
          messageKey: 'purchase.recovered_redelivered',
        );
        try {
          await applyPurchase(result);
        } catch (error) {
          // Money has moved. Record why the grant did not land, but leave the
          // purchase unfinished: Play re-delivers it, and finishing
          // (consuming) before the Worker has granted can strand it.
          debugPrint('GameStore: re-delivered $sku could not be granted: $error');
          await _recordGrantFailure(
            accountUid: accountUid,
            sku: sku,
            orderId: purchase.orderId,
            reason: 're-delivered: $error',
          );
          continue;
        }
        final String? transactionId = result.transactionId;
        final bool settled = transactionId != null &&
            (purchaseIsCloudSynced(
                  accountUid: accountUid,
                  transactionId: transactionId,
                ) ||
                purchaseIsRejected(
                  accountUid: accountUid,
                  transactionId: transactionId,
                ));
        if (!settled) {
          // Worker unavailable: the journal holds the order pending; Play
          // re-delivers and the replay confirms it. Finishing now could
          // strand a paid purchase.
          continue;
        }
        await play.finish(
          purchase,
          productId: sku,
          consume: StoreSkus.coinsForSku(sku) != null,
        );
      }
    }
  }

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
    String? accountUid,
  }) async {
    final String? userId = accountUid ?? uid;
    if (userId == null || uid != userId) return;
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

  /// Applies a purchase result to the UID-scoped device journal and attempts
  /// its Worker confirmation. Returns the fetched player document, or null for
  /// an unsuccessful/unknown result. Worker confirmation failures are normally
  /// kept pending for retry; a local journal write failure can still throw.
  Future<Map<String, dynamic>?> applyPurchase(PurchaseResult result) async {
    if (!_paidEconomyEnabled) return null;
    final String? sku = result.sku;
    if (!result.success || sku == null) return null;
    try {
      final String? userId = result.accountUid ?? uid;
      if (userId == null) return null;
      final Map<String, dynamic>? doc = await grantSku(
        sku,
        orderId: result.transactionId,
        accountUid: userId,
        simulated: result.simulated,
        purchaseToken: result.purchaseToken,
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
    if (!_paidEconomyEnabled) return false;
    final String? accountUid = uid;
    if (accountUid == null) return false;
    // Play first, when this is a Play install: `queryPurchases` is the account's
    // own list, so a reinstall or a new phone recovers everything without a
    // third party in between.
    if (storeType == StoreType.googlePlay) {
      final List<PlayPurchase> owned = await play.restore();
      // Mirror anything the device has proven but the account does not yet show.
      // This is the retry that makes a long-forgotten failed write heal itself.
      await _syncLedgerToCloud(accountUid: accountUid);
      _trace('restore(): Play holds ${owned.length} purchase(s)'
          '${owned.isEmpty ? "" : " — ${owned.map((PlayPurchase p) => "${p.productIds.join("+")}:state${p.purchaseState}").join(", ")}"}');
      bool restoredAny = false;
      for (final PlayPurchase purchase in owned) {
        for (final String sku in purchase.productIds) {
          if (!_knownSkus.contains(sku)) continue;
          final PurchaseResult result = PurchaseResult(
            success: true,
            sku: sku,
            accountUid: accountUid,
            transactionId: purchase.orderId.isNotEmpty
                ? purchase.orderId
                : purchase.purchaseToken,
            purchaseToken: purchase.purchaseToken,
            message: 'Restored from Google Play.',
            messageKey: 'purchase.restored_play',
          );
          try {
            await applyPurchase(result);
          } catch (error) {
            // Play reports the order as purchased. Record the failed grant
            // and leave the purchase unfinished: the journal entry (if
            // written) replays the Worker confirmation on the next launch,
            // and Play re-delivery is the other recovery path. Finishing
            // here could strand a paid purchase.
            debugPrint('GameStore: restore grant failed for $sku: $error');
            await _recordGrantFailure(
              accountUid: accountUid,
              sku: sku,
              orderId: purchase.orderId,
              reason: 'restore: $error',
            );
            continue;
          }
          final String? transactionId = result.transactionId;
          final bool synced = transactionId != null &&
              purchaseIsCloudSynced(
                accountUid: accountUid,
                transactionId: transactionId,
              );
          final bool rejected = transactionId != null &&
              purchaseIsRejected(
                accountUid: accountUid,
                transactionId: transactionId,
              );
          if (!synced && !rejected) {
            // Worker unavailable: the order stays journaled pending and a
            // later restore/launch replay confirms it. Finishing now could
            // strand a paid purchase.
            continue;
          }
          // Every settled purchase is finished, coin packs included. The
          // Worker grant is idempotent per order, so consuming cannot pay
          // twice — but *not* consuming leaves the pack permanently owned,
          // and Play then refuses the next purchase of it with "you already
          // own this item". Rejected orders are finished too: they can never
          // grant, and leaving them would re-deliver on every restore.
          await play.finish(
            purchase,
            productId: sku,
            consume: StoreSkus.coinsForSku(sku) != null,
          );
          if (synced) restoredAny = true;
        }
      }
      if (restoredAny) return true;
    }

    if (uid != accountUid) return false;
    final String userId = accountUid;

    // 1) Cloud Firestore — the source of truth.
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _firestore
          .collection(StoreSkus.playersCollection)
          .doc(userId)
          .get();
      if (uid != userId) return false;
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
