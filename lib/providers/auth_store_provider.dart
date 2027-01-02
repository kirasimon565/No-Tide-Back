import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/store_skus.dart';
import '../services/account_deletion.dart';
import '../services/game_store.dart';
import 'app_providers.dart';
import 'game_state_provider.dart';

/// Economy snapshot mirrored from players/{uid} in Cloud Firestore.
class PlayerEconomyState {
  const PlayerEconomyState({
    this.user,
    this.coins = 0,
    this.multimediaUnlocked = false,
    this.isLoading = false,
    this.isSyncing = false,
    this.lastError,
    this.lastErrorKey,
  });

  final User? user;
  final int coins;
  final bool multimediaUnlocked;
  final bool isLoading;
  final bool isSyncing;
  final String? lastError;

  /// Localization key for the sentence in [lastError] when the error is
  /// one the app worded itself; null for raw driver text, which the UI
  /// shows as-is. Screens resolve the key when present.
  final String? lastErrorKey;

  bool get isSignedIn => user != null;

  /// Two-way unlock: free when the Multimedia Package is owned, otherwise the
  /// player needs enough coins.
  bool canUnlockChoice(int coinCost) => multimediaUnlocked || coins >= coinCost;

  static const Object _unsetErrorKey = Object();

  PlayerEconomyState copyWith({
    User? user,
    int? coins,
    bool? multimediaUnlocked,
    bool? isLoading,
    bool? isSyncing,
    String? lastError,
    Object? lastErrorKey = _unsetErrorKey,
  }) =>
      PlayerEconomyState(
        user: user ?? this.user,
        coins: coins ?? this.coins,
        multimediaUnlocked: multimediaUnlocked ?? this.multimediaUnlocked,
        isLoading: isLoading ?? this.isLoading,
        isSyncing: isSyncing ?? this.isSyncing,
        lastError: lastError ?? this.lastError,
        lastErrorKey: identical(lastErrorKey, _unsetErrorKey)
            ? this.lastErrorKey
            : lastErrorKey as String?,
      );
}

class EconomyNotifier extends Notifier<PlayerEconomyState> {
  StreamSubscription<Map<String, dynamic>?>? _sub;
  bool _signInInProgress = false;
  bool _signOutInProgress = false;
  bool _deleteAttemptInProgress = false;
  bool _accountDeletionInProgress = false;
  String? _restoringStartupUid;
  Future<void>? _purchaseRecovery;
  final Set<Future<void>> _accountOperations = <Future<void>>{};

  @override
  PlayerEconomyState build() {
    ref.onDispose(() => _sub?.cancel());
    final User? user = _currentUser;
    if (user != null) {
      _listenToPlayerDoc(user.uid);
      // Firebase restores its session across process restarts without running
      // signIn(). Activate the matching local namespace before the game can
      // autosave, then restore the cloud mirror into that account.
      Future<void>.microtask(() => _restoreStartupAccount(user.uid));
      // Pull once so the pills and the two-way unlock check are correct on the
      // very first frame, not only when Firestore pushes the first snapshot.
      Future<void>.microtask(refresh);
      // Then settle anything Play is still holding for this account. A purchase
      // whose app was killed mid-flow — or one Play re-delivers — only becomes
      // visible here, and waiting for the player to open the store leaves them
      // staring at a balance that did not move after they paid.
      Future<void>.microtask(recoverPlayPurchases);
    }
    return _emptyState(user: user, isLoading: user != null);
  }

  PlayerEconomyState _emptyState({User? user, bool isLoading = false}) =>
      PlayerEconomyState(
        user: user,
        isLoading: isLoading,
        multimediaUnlocked: !StoreSkus.paidEconomyEnabled,
      );

  Future<void> _restoreStartupAccount(String expectedUid) {
    if (_restoringStartupUid == expectedUid) return Future<void>.value();
    _restoringStartupUid = expectedUid;
    // Sign-out and deletion drain tracked operations before moving or removing
    // this account's local namespace. Startup restore needs to join that drain
    // just like an explicit sign-in restore.
    return _trackAccountOperation<void>(
      () => _restoreStartupAccountBody(expectedUid),
    );
  }

  Future<void> _restoreStartupAccountBody(String expectedUid) async {
    final GameStateNotifier game = ref.read(gameStateProvider.notifier);
    game.beginAccountRestore(accountUid: expectedUid);
    try {
      // Block new game writes, then let anything already in flight finish in
      // the outgoing local namespace before activation parks or clears it.
      await game.waitForAutosave();
      if (_store.uid != expectedUid) return;
      final cloud = await ref.read(cloudSaveServiceProvider.future);
      if (_store.uid != expectedUid) return;
      await cloud.restoreInto(
        expectedUid,
        restoreCloud: !game.accountDeletionPending,
      );
    } catch (error) {
      if (_store.uid == expectedUid) {
        state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
      }
    } finally {
      if (_store.uid == expectedUid) {
        try {
          await game.reloadFromMirror(accountUid: expectedUid);
        } catch (error) {
          state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
        }
        state = state.copyWith(isLoading: false);
        if (!game.accountDeletionPending && !game.accountSwitchInProgress) {
          unawaited(recoverPlayPurchases());
        }
      } else if (state.user?.uid == expectedUid) {
        // The authenticated user changed while startup restore was waiting.
        // Do not leave the old account's splash action stuck in a loading state.
        state = state.copyWith(isLoading: false);
      }
      if (_restoringStartupUid == expectedUid) _restoringStartupUid = null;
    }
  }

  /// Grants anything Play reports as purchased that this account does not hold.
  ///
  /// Safe to call repeatedly: `grantSku` is idempotent per order id, so a
  /// purchase that was already granted cannot pay out twice. Failures are
  /// swallowed into [PlayerEconomyState.lastError] rather than thrown — this runs
  /// on a timer nobody is watching, and a network blip must not take the launch
  /// with it.
  Future<void> recoverPlayPurchases() {
    if (!StoreSkus.paidEconomyEnabled || _deletionLockIsActive) {
      return Future<void>.value();
    }
    final Future<void>? inFlight = _purchaseRecovery;
    if (inFlight != null) return inFlight;
    final Future<void> operation =
        _trackAccountOperation<void>(_recoverPlayPurchases);
    _purchaseRecovery = operation;
    return operation.whenComplete(() {
      if (identical(_purchaseRecovery, operation)) _purchaseRecovery = null;
    });
  }

  Future<void> _recoverPlayPurchases() async {
    final String? expectedUid = _store.uid;
    if (expectedUid == null) return;
    try {
      // The device ledger is replayed first: it is the only record that survives
      // a cloud write that was refused, and it needs no network to be believed.
      await _store.replayVerifiedPurchases();
      if (_store.uid != expectedUid) return;
      await _store.restorePurchases();
      if (_store.uid != expectedUid) return;
      // Always refresh, whether or not Play had something: the ledger replay
      // above may have changed the balance even when Play had nothing to give.
      await refresh(accountUid: expectedUid);
    } catch (error) {
      debugPrint('EconomyNotifier.recoverPlayPurchases: $error');
    }
  }

  GameStore get _store => ref.read(gameStoreProvider);

  bool get _deletionLockIsActive {
    if (_accountDeletionInProgress) return true;
    try {
      final GameStateNotifier game = ref.read(gameStateProvider.notifier);
      final String? accountUid = _store.uid;
      return game.accountDeletionPending ||
          game.accountSwitchInProgress ||
          (accountUid != null &&
              game.isAccountDeletionPendingFor(accountUid));
    } catch (_) {
      return false;
    }
  }

  Future<T> _trackAccountOperation<T>(Future<T> Function() operation) {
    final Completer<void> completed = Completer<void>();
    final Future<void> token = completed.future;
    _accountOperations.add(token);
    return Future<T>.sync(operation).whenComplete(() {
      _accountOperations.remove(token);
      if (!completed.isCompleted) completed.complete();
    });
  }

  Future<void> _waitForAccountOperations() async {
    while (_accountOperations.isNotEmpty) {
      await Future.wait<void>(_accountOperations.toList());
    }
  }

  /// Firebase is optional: widget tests and a device with a broken
  /// google-services.json run without it. Reading auth must never throw.
  static User? get _currentUser {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Entitlements this session has already paid for.
  ///
  /// Firestore's listener replays the last known document when it resumes, and
  /// a snapshot taken *before* a grant can therefore arrive *after* it. That is
  /// how a successful purchase ended up flipped back to locked: the write
  /// landed, the UI updated, and then a queued snapshot from the connect
  /// sequence said `multimediaUnlocked: false`. A paid entitlement is
  /// permanent, so once this session has seen it, no snapshot may take it back.
  final Set<String> _entitlementsSeen = <String>{};


  void _listenToPlayerDoc(String uid) {
    unawaited(_sub?.cancel());
    _entitlementsSeen.clear();
    _sub = _store.watchPlayer().listen(
      (Map<String, dynamic>? data) {
        if (_store.uid != uid || data == null || _deletionLockIsActive) return;
        // Do not apply a raw Firestore balance here. A stale snapshot can arrive
        // while this device has a verified but not-yet-mirrored Play receipt;
        // fetchPlayer first retries that receipt and then combines only credits
        // that are still absent from the cloud balance.
        unawaited(
          _trackAccountOperation<void>(() => _refreshFromPlayerSnapshot(uid)),
        );
      },
      onError: (Object error) {
        if (_store.uid != uid) return;
        state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
      },
    );
  }

  Future<void> _refreshFromPlayerSnapshot(String uid) async {
    try {
      final Map<String, dynamic>? data = await _store.fetchPlayer();
      if (_store.uid != uid || data == null) return;
      _applyPlayerData(data);
    } catch (error) {
      if (_store.uid != uid) return;
      state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
    }
  }

  void _applyPlayerData(Map<String, dynamic> data) {
    if (!StoreSkus.paidEconomyEnabled) {
      // A build that explicitly disables paid economy includes premium story
      // content and ignores any legacy client-held/cloud economy state.
      state = state.copyWith(
        coins: 0,
        multimediaUnlocked: true,
        isSyncing: false,
      );
      return;
    }
    final bool unlocked =
        (data['multimediaUnlocked'] as bool?) ?? state.multimediaUnlocked;
    if (unlocked) _entitlementsSeen.add('multimedia');
    state = state.copyWith(
      coins: (data['coins'] as num?)?.toInt() ?? state.coins,
      multimediaUnlocked:
          unlocked || _entitlementsSeen.contains('multimedia'),
      isSyncing: false,
    );
  }

  /// Google sign-in. Returns true on success.
  ///
  /// Authentication and cloud sync are two different things. The Firebase
  /// session is what lets purchases and saves follow the player; the
  /// Firestore document is only the sync target. A `permission-denied` here
  /// used to be reported as a failed *login* and bounced the player back to
  /// the splash with an opaque error, when in fact they were signed in and
  /// simply had no cloud mirror yet.
  Future<bool> signIn() async {
    if (_signInInProgress || _signOutInProgress || _deleteAttemptInProgress) {
      return false;
    }
    _signInInProgress = true;
    try {
      return await _performSignIn();
    } finally {
      _signInInProgress = false;
    }
  }

  Future<bool> _performSignIn() async {
    final String? outgoingUid = _store.uid;
    final GameStateNotifier game = ref.read(gameStateProvider.notifier);
    // Pause before Auth can publish a newly selected UID. Let any save already
    // in flight finish under the outgoing account before opening the chooser.
    game.pauseWritesForAccountSwitch();
    await game.waitForAutosave();
    await _waitForAccountOperations();

    state = state.copyWith(isLoading: true, lastError: null, lastErrorKey: null);
    User? user;
    try {
      user = await _store.signInWithGoogle();
    } catch (error) {
      game.cancelAccountRestore(accountUid: _currentUser?.uid);
      state = state.copyWith(
        isLoading: false,
        lastError: _store.lastAuthError ?? _readable(error),
        lastErrorKey:
            _store.lastAuthError == null ? _errorKey(error) : null,
      );
      return false;
    }
    if (user == null) {
      game.cancelAccountRestore(accountUid: _currentUser?.uid);
      state = state.copyWith(
        isLoading: false,
        lastError: _store.lastAuthError ?? 'Sign-in cancelled',
        lastErrorKey:
            _store.lastAuthError == null ? 'economy.signin_cancelled' : null,
      );
      return false;
    }

    // Signed in. From here on nothing may turn this into a failure. Do not let
    // the outgoing account's balance or entitlement survive the UID switch.
    _accountDeletionInProgress = false;
    final String? previousUid = outgoingUid ?? state.user?.uid;
    state = previousUid != null && previousUid != user.uid
        ? _emptyState(user: user)
        : state.copyWith(
            user: user,
            isLoading: false,
            lastError: null,
            lastErrorKey: null,
          );
    _listenToPlayerDoc(user.uid);
    game.beginAccountRestore(accountUid: user.uid);

    try {
      final cloud = await ref.read(cloudSaveServiceProvider.future);
      if (_store.uid == user.uid) {
        await cloud.restoreInto(
          user.uid,
          restoreCloud: !game.accountDeletionPending,
        );
      }
    } catch (error) {
      // Cloud mirror unavailable (rules not deployed / offline). The local
      // relay keeps working; the phone shows CLOUD OFFLINE. Local account
      // activation happens first, so a failed fetch cannot expose the previous
      // account's data or let it be written under this UID.
      state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
    } finally {
      // Sign-in can replace the profile, save and whole chat. Reload even after
      // a network error so the in-memory game never keeps the outgoing account.
      try {
        await game.reloadFromMirror(accountUid: user.uid);
      } catch (error) {
        state = state.copyWith(lastError: _readable(error),
        lastErrorKey: _errorKey(error),
        isSyncing: false);
      }
    }

    // `build` already ran while signed out, so its recovery pass found nothing
    // to ask Play about. A purchase made before a reinstall belongs to the
    // account, and this is the moment the account becomes known.
    unawaited(recoverPlayPurchases());
    return true;
  }

  /// `[cloud_firestore/permission-denied] The caller does not have permission…`
  /// → "Cloud save is locked…". Keeps the raw code for the log.
  /// The localization key for [_readable]'s two worded cases; null when
  /// the error is raw driver text with no sentence of ours behind it.
  String? _errorKey(Object error) {
    final String raw = error.toString();
    if (raw.contains('permission-denied')) return 'economy.cloud_refused';
    if (raw.contains('unavailable') || raw.contains('network')) {
      return 'economy.cloud_unreachable';
    }
    return null;
  }

  String _readable(Object error) {
    final String raw = error.toString();
    if (raw.contains('permission-denied')) {
      return 'Cloud save was refused by this project\'s Firestore rules. '
          'Local play is unaffected; ask the project owner to verify deployment.';
    }
    if (raw.contains('unavailable') || raw.contains('network')) {
      return 'Cloud save unreachable — playing on the local relay.';
    }
    return raw.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');
  }

  Future<bool> signOut() async {
    if (_signInInProgress || _signOutInProgress || _deleteAttemptInProgress) {
      return false;
    }
    _signOutInProgress = true;
    try {
      final GameStateNotifier game = ref.read(gameStateProvider.notifier);
      // Drain saves under the outgoing UID before Auth changes. Then hide the
      // profile/story in memory and keep the old local namespace locked until a
      // later sign-in restores an account explicitly.
      game.pauseWritesForAccountSwitch();
      await game.waitForAutosave();
      await _sub?.cancel();
      _sub = null;
      await _waitForAccountOperations();
      await _store.signOut();
      _accountDeletionInProgress = false;
      state = _emptyState();
      game.clearForSignedOutAccount();
      return true;
    } finally {
      _signOutInProgress = false;
    }
  }

  /// Deletes the account, then clears every trace of it in memory.
  ///
  /// [GameStore.deleteAccount] does the remote deletion and the disk wipe; this
  /// adds the two pieces the screen cannot reach: cancelling the Firestore
  /// listener (or a snapshot already in flight would put the deleted coins back
  /// into the pills) and resetting the game state to a first-launch one, so the
  /// player's name and conversations do not linger on screen after their
  /// account is gone.
  ///
  /// Throws an [AccountDeletionException] when the server did not confirm the
  /// deletion. Nothing is cleared locally in that case — see the order note in
  /// [GameStore.deleteAccount].
  Future<void> deleteAccount() async {
    if (_signInInProgress || _signOutInProgress || _deleteAttemptInProgress) {
      throw const AccountDeletionException(
        'Another account action is in progress. Wait for it to finish, then '
        'try deletion again.',
        key: 'delete.in_progress',
      );
    }
    _deleteAttemptInProgress = true;
    try {
      final GameStateNotifier game = ref.read(gameStateProvider.notifier);
      final String? accountUid = _store.uid;
      if (accountUid == null) {
        throw const AccountDeletionException(
          'You are not signed in, so there is no account to delete.',
          key: 'delete.not_signed_in',
        );
      }
      // Lock every write path before the first remote delete. Otherwise a
      // checkpoint could recreate players/{uid} after the deletion sequence removes it.
      _accountDeletionInProgress = true;
      game.beginAccountDeletion();
      await game.waitForAutosave();
      await _sub?.cancel();
      _sub = null;
      await _waitForAccountOperations();
      if (_store.uid != accountUid) {
        throw const AccountDeletionException(
          'The signed-in account changed before deletion began. No remote '
          'deletion was sent; choose the intended account and try again.',
          key: 'delete.session_changed',
        );
      }
      try {
        // Persist the lock before the first remote mutation. If the process dies
        // after a partial delete, startup restore must not unlock this UID.
        await game.persistAccountDeletionPending(accountUid);
      } catch (error) {
        throw AccountDeletionException(
          'Deletion was not sent because this phone could not save the retry '
          'marker. Your cloud data was not changed. Check storage and try again. '
          '($error)',
          key: 'delete.marker_failed',
          args: <String, String>{'error': '$error'},
        );
      }
      // Keep writes paused if deletion fails: the remote sequence may have
      // removed some documents before the failure. The durable marker keeps that
      // lock across sign-out and process restart until the owner retries deletion.
      if (_store.uid != accountUid) {
        throw const AccountDeletionException(
          'The signed-in account changed before deletion began. No remote '
          'deletion was sent; choose the intended account and try again.',
          key: 'delete.session_changed',
        );
      }
      await _store.deleteAccount(expectedUid: accountUid);
      state = _emptyState();
      game.clearForDeletedAccount();
    } finally {
      _deleteAttemptInProgress = false;
    }
  }

  /// Refresh from Firestore after a purchase round-trip or a manual sync.
  Future<void> refresh({String? accountUid}) {
    if (_deletionLockIsActive) return Future<void>.value();
    return _trackAccountOperation<void>(
      () => _refresh(accountUid: accountUid),
    );
  }

  Future<void> _refresh({String? accountUid}) async {
    final String? expectedUid = accountUid ?? _store.uid;
    if (_store.uid != expectedUid) return;
    state = state.copyWith(isSyncing: true);
    try {
      final Map<String, dynamic>? data = await _store.fetchPlayer();
      if (_store.uid != expectedUid) return;
      if (data != null) {
        _applyPlayerData(data);
      } else {
        state = state.copyWith(isSyncing: false);
      }
    } catch (error) {
      if (_store.uid != expectedUid) return;
      state = state.copyWith(
        isSyncing: false,
        lastError: error.toString(),
        lastErrorKey: null,
      );
    }
  }

  /// Resolves a `@choice_locked` or Hacking Tool boost.
  ///
  /// Returns:
  ///   true  → covered by the package or coins were spent;
  ///   false → not enough coins, the caller may open the store sheet;
  ///   null  → account/balance could not be confirmed.
  Future<bool?> unlockPremiumAction(int coinCost) {
    // An explicitly free build includes every premium action for offline and
    // signed-out players; the production paid-economy switch is enabled.
    if (!StoreSkus.paidEconomyEnabled) return Future<bool?>.value(true);
    // A paid unlock cannot be granted without an account-bound balance. Return
    // before touching account/game providers; the caller can open the store or
    // ask the player to sign in, without initializing cloud state while signed
    // out.
    if (state.user == null) return Future<bool?>.value();
    if (_deletionLockIsActive) return Future<bool?>.value();
    return _trackAccountOperation<bool?>(
      () => _unlockPremiumAction(coinCost),
    );
  }

  Future<bool?> _unlockPremiumAction(int coinCost) async {
    // An explicitly free build includes every premium action; it must work for
    // signed-out/offline players without consulting a balance.
    if (!StoreSkus.paidEconomyEnabled) return true;
    final String? expectedUid = _store.uid;
    if (expectedUid == null || state.user?.uid != expectedUid) return null;
    if (state.multimediaUnlocked) return true;
    if (state.coins < coinCost) return false;

    final CoinSpendResult result = await _store.spendCoins(coinCost);
    if (_store.uid != expectedUid) return null;
    if (result.balance != null) {
      state = state.copyWith(coins: result.balance);
    }

    if (result.status == CoinSpendStatus.unavailable) {
      state = state.copyWith(
        lastError: 'Coin balance could not be confirmed. Connect to the internet '
            'and try again; no coins were spent.',
        lastErrorKey: 'economy.balance_unconfirmed',
      );
      return null;
    }
    return result.status == CoinSpendStatus.spent;
  }

  /// Buys a SKU, applies its account-scoped local receipt, and reports whether
  /// the corresponding Firestore transaction was confirmed.
  ///
  /// A Play success is not proof that Firestore accepted the mirror. The local
  /// ledger keeps an order accepted by local checks usable while sync is pending,
  /// but this method never labels that state as cloud-saved.
  Future<PurchaseResult> purchase(String sku) {
    if (!StoreSkus.paidEconomyEnabled) {
      return Future<PurchaseResult>.value(
        PurchaseResult.failure(
          'Purchases are disabled in this version. All premium story content is '
          'included for free.',
          sku: sku,
          messageKey: 'purchase.disabled',
        ),
      );
    }
    if (_deletionLockIsActive) {
      return Future<PurchaseResult>.value(
        PurchaseResult.failure(
          'Your account is being restored or deleted. Try again shortly.',
          messageKey: 'purchase.account_busy',
        ),
      );
    }
    return _trackAccountOperation<PurchaseResult>(() => _purchase(sku));
  }

  Future<PurchaseResult> _purchase(String sku) async {
    final PurchaseResult result = await _store.buy(sku);
    if (!result.success) return result;
    final String? accountUid = result.accountUid ?? _store.uid;

    bool cloudSynced() {
      final String? transactionId = result.transactionId;
      return accountUid != null &&
          transactionId != null &&
          _store.purchaseIsCloudSynced(
            accountUid: accountUid,
            transactionId: transactionId,
          );
    }

    if (accountUid != null && _store.uid != accountUid) {
      // The Play dialog can outlive the selected Firebase account. GameStore
      // journals against the UID that opened checkout; never paint that grant
      // onto the account that was selected while the sheet was open.
      return PurchaseResult(
        success: true,
        sku: result.sku,
        transactionId: result.transactionId,
        simulated: result.simulated,
        accountUid: accountUid,
        message: 'The purchase was recorded for the account that started '
            'checkout. Sign back into that account to see the grant.',
        messageKey: 'purchase.recorded_other_account',
        cloudSynced: cloudSynced(),
      );
    }

    try {
      // Play-backed results have already been journaled before Play is finished;
      // this idempotent call also handles the debug-only simulated result.
      await _store.applyPurchase(result);
    } on PurchasePersistenceException catch (error) {
      await refresh(accountUid: accountUid);
      return PurchaseResult(
        success: true,
        sku: result.sku,
        transactionId: result.transactionId,
        simulated: result.simulated,
        accountUid: accountUid,
        message: error.message,
        cloudSynced: cloudSynced(),
      );
    }

    await refresh(accountUid: accountUid);
    return PurchaseResult(
      success: true,
      sku: result.sku,
      transactionId: result.transactionId,
      simulated: result.simulated,
      accountUid: accountUid,
      message: result.message,
      messageKey: result.messageKey,
      messageArgs: result.messageArgs,
      cloudSynced: cloudSynced(),
    );
  }

  Future<bool> restore() {
    // The account grant path needs the signed-in UID. Play's pending-order
    // status is checked separately by the store sheet, so don't initialize the
    // game/account providers just to learn that a signed-out restore cannot be
    // applied anywhere.
    if (!StoreSkus.paidEconomyEnabled ||
        state.user == null ||
        _deletionLockIsActive) {
      return Future<bool>.value(false);
    }
    return _trackAccountOperation<bool>(_restorePurchases);
  }

  Future<bool> _restorePurchases() async {
    final String? expectedUid = _store.uid;
    if (expectedUid == null) return false;
    final bool restored = await _store.restorePurchases();
    if (_store.uid != expectedUid) return false;
    await refresh(accountUid: expectedUid);
    return _store.uid == expectedUid && restored;
  }

  /// Debug-only helper used by the store sheet when no billing rail exists.
  Future<void> devGrant(String sku) {
    if (!StoreSkus.paidEconomyEnabled || _deletionLockIsActive) {
      return Future<void>.value();
    }
    return _trackAccountOperation<void>(() => _devGrant(sku));
  }

  Future<void> _devGrant(String sku) async {
    final int? coins = StoreSkus.coinsForSku(sku);
    if (coins != null) {
      await _store.grantCoins(coins, sku: sku);
    } else if (sku == StoreSkus.multimediaPack) {
      await _store.grantMultimediaPackage(sku: sku);
    }
    await refresh();
  }
}

final economyProvider =
    NotifierProvider<EconomyNotifier, PlayerEconomyState>(EconomyNotifier.new);
