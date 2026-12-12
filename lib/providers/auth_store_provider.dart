import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/store_skus.dart';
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
  });

  final User? user;
  final int coins;
  final bool multimediaUnlocked;
  final bool isLoading;
  final bool isSyncing;
  final String? lastError;

  bool get isSignedIn => user != null;

  /// Two-way unlock: free when the Multimedia Package is owned, otherwise the
  /// player needs enough coins.
  bool canUnlockChoice(int coinCost) => multimediaUnlocked || coins >= coinCost;

  PlayerEconomyState copyWith({
    User? user,
    int? coins,
    bool? multimediaUnlocked,
    bool? isLoading,
    bool? isSyncing,
    String? lastError,
  }) =>
      PlayerEconomyState(
        user: user ?? this.user,
        coins: coins ?? this.coins,
        multimediaUnlocked: multimediaUnlocked ?? this.multimediaUnlocked,
        isLoading: isLoading ?? this.isLoading,
        isSyncing: isSyncing ?? this.isSyncing,
        lastError: lastError ?? this.lastError,
      );
}

class EconomyNotifier extends Notifier<PlayerEconomyState> {
  StreamSubscription<Map<String, dynamic>?>? _sub;

  @override
  PlayerEconomyState build() {
    ref.onDispose(() => _sub?.cancel());
    final User? user = _currentUser;
    if (user != null) {
      _listenToPlayerDoc(user.uid);
      // Pull once so the pills and the two-way unlock check are correct on the
      // very first frame, not only when Firestore pushes the first snapshot.
      Future<void>.microtask(refresh);
      // Then settle anything Play is still holding for this account. A purchase
      // whose app was killed mid-flow — or one Play re-delivers — only becomes
      // visible here, and waiting for the player to open the store leaves them
      // staring at a balance that did not move after they paid.
      Future<void>.microtask(recoverPlayPurchases);
    }
    return PlayerEconomyState(user: user);
  }

  /// Grants anything Play reports as purchased that this account does not hold.
  ///
  /// Safe to call repeatedly: `grantSku` is idempotent per order id, so a
  /// purchase that was already granted cannot pay out twice. Failures are
  /// swallowed into [PlayerEconomyState.lastError] rather than thrown — this runs
  /// on a timer nobody is watching, and a network blip must not take the launch
  /// with it.
  Future<void> recoverPlayPurchases() async {
    try {
      // The device ledger is replayed first: it is the only record that survives
      // a cloud write that was refused, and it needs no network to be believed.
      await _store.replayVerifiedPurchases();
      await _store.restorePurchases();
      // Always refresh, whether or not Play had something: the ledger replay
      // above may have changed the balance even when Play had nothing to give.
      await refresh();
    } catch (error) {
      debugPrint('EconomyNotifier.recoverPlayPurchases: $error');
    }
  }

  GameStore get _store => ref.read(gameStoreProvider);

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
        if (data == null) return;
        final bool unlocked = (data['multimediaUnlocked'] as bool?) ?? false;
        if (unlocked) _entitlementsSeen.add('multimedia');
        final int coins = (data['coins'] as num?)?.toInt() ?? 0;
        state = state.copyWith(
          coins: coins,
          multimediaUnlocked: unlocked || _entitlementsSeen.contains('multimedia'),
          isSyncing: false,
        );
      },
      onError: (Object error) {
        state = state.copyWith(lastError: _readable(error), isSyncing: false);
      },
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
    state = state.copyWith(isLoading: true, lastError: null);
    User? user;
    try {
      user = await _store.signInWithGoogle();
    } catch (error) {
      state = state.copyWith(
        isLoading: false,
        lastError: _store.lastAuthError ?? _readable(error),
      );
      return false;
    }
    if (user == null) {
      state = state.copyWith(
        isLoading: false,
        lastError: _store.lastAuthError ?? 'Sign-in cancelled',
      );
      return false;
    }

    // Signed in. From here on nothing may turn this into a failure.
    state = state.copyWith(user: user, isLoading: false, lastError: null);
    _listenToPlayerDoc(user.uid);

    try {
      final cloud = await ref.read(cloudSaveServiceProvider.future);
      await cloud.restoreInto(user.uid);
      // Sign-in can replace the profile, the save *and* the whole chat. Pull
      // that into the running game state now, otherwise the screens keep
      // showing the empty first-launch feed until the app is restarted — which
      // is what made a reinstall look like the progress had not come back.
      await ref.read(gameStateProvider.notifier).reloadFromMirror();
    } catch (error) {
      // Cloud mirror unavailable (rules not deployed / offline). The local
      // relay keeps working; the phone shows CLOUD OFFLINE.
      state = state.copyWith(lastError: _readable(error), isSyncing: false);
    }

    // `build` already ran while signed out, so its recovery pass found nothing
    // to ask Play about. A purchase made before a reinstall belongs to the
    // account, and this is the moment the account becomes known.
    unawaited(recoverPlayPurchases());
    return true;
  }

  /// `[cloud_firestore/permission-denied] The caller does not have permission…`
  /// → "Cloud save is locked…". Keeps the raw code for the log.
  String _readable(Object error) {
    final String raw = error.toString();
    if (raw.contains('permission-denied')) {
      return 'Cloud save is locked — Firestore rules are not deployed. '
          'Local play is unaffected.';
    }
    if (raw.contains('unavailable') || raw.contains('network')) {
      return 'Cloud save unreachable — playing on the local relay.';
    }
    return raw.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');
  }

  Future<void> signOut() async {
    await _sub?.cancel();
    _sub = null;
    await _store.signOut();
    state = const PlayerEconomyState();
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
    await _sub?.cancel();
    _sub = null;
    await _store.deleteAccount();
    state = const PlayerEconomyState();
    ref.read(gameStateProvider.notifier).clearForDeletedAccount();
  }

  /// Refresh from Firestore after a purchase round-trip or a manual sync.
  Future<void> refresh() async {
    state = state.copyWith(isSyncing: true);
    try {
      final Map<String, dynamic>? data = await _store.fetchPlayer();
      if (data != null) {
        final bool unlocked =
            (data['multimediaUnlocked'] as bool?) ?? state.multimediaUnlocked;
        if (unlocked) _entitlementsSeen.add('multimedia');
        state = state.copyWith(
          coins: (data['coins'] as num?)?.toInt() ?? state.coins,
          // A refresh is the *slowest* of the three readers. It must never be
          // the one that relocks something this session already owns.
          multimediaUnlocked:
              unlocked || _entitlementsSeen.contains('multimedia'),
          isSyncing: false,
        );
      } else {
        state = state.copyWith(isSyncing: false);
      }
    } catch (error) {
      state = state.copyWith(isSyncing: false, lastError: error.toString());
    }
  }

  /// Resolves a `@choice_locked` or Hacking Tool boost.
  ///
  /// Returns:
  ///   true  → unlocked (free with the pack, or coins were spent);
  ///   false → not enough coins, the caller must open the store sheet.
  Future<bool> unlockPremiumAction(int coinCost) async {
    if (state.multimediaUnlocked) return true;
    if (state.coins < coinCost) return false;
    final bool spent = await _store.spendCoins(coinCost);
    if (spent) {
      state = state.copyWith(coins: state.coins - coinCost);
    }
    return spent;
  }

  /// Buys a SKU and applies the verified entitlement to Firestore.
  ///
  /// Three things have to happen in a fixed order once money moves, and getting
  /// any of them wrong is a support ticket with a receipt attached:
  ///
  /// 1. **Unlock in Riverpod immediately.** `applyPurchase` already writes the
  ///    local mirror before it touches the network, so the entitlement is known
  ///    the moment Play confirms. Reflecting it on the spot means the package is
  ///    usable even if the cloud write is slow or fails — the player paid for a
  ///    usable item, not for a spinner.
  /// 2. **Write Firestore.** The cloud copy is what survives a reinstall.
  /// 3. **Refresh**, without ever letting the refresh lock the item again.
  Future<PurchaseResult> purchase(String sku) async {
    final PurchaseResult result = await _store.buy(sku);
    if (!result.success) return result;

    // Step 1: instant, local, before any await on the network.
    _applyLocalGrant(result);

    try {
      await _store.applyPurchase(result);
    } on PurchasePersistenceException catch (error) {
      // The charge is real. Keep the local grant (applyPurchase already did)
      // and return a message that never claims the cloud write worked.
      await refresh();
      return PurchaseResult(
        success: true,
        sku: result.sku,
        transactionId: result.transactionId,
        simulated: result.simulated,
        message: error.message,
        cloudSynced: false,
      );
    }
    await refresh();
    return PurchaseResult(
      success: true,
      sku: result.sku,
      transactionId: result.transactionId,
      simulated: result.simulated,
      message: result.message,
      cloudSynced: true,
    );
  }

  /// Reflects a confirmed purchase in Riverpod without waiting for Firestore.
  ///
  /// Read off the SKU rather than off the network: Play already confirmed the
  /// charge, so the mapping from product to effect is known here. The cloud
  /// write that follows is what makes it durable, and [_entitlementsSeen] is
  /// what keeps it from being undone by a stale snapshot.
  void _applyLocalGrant(PurchaseResult result) {
    final String? sku = result.sku;
    if (sku == null) return;
    final int? coins = StoreSkus.coinsForSku(sku);
    if (coins != null) {
      state = state.copyWith(coins: state.coins + coins);
      return;
    }
    if (sku == StoreSkus.multimediaPack) {
      _entitlementsSeen.add('multimedia');
      state = state.copyWith(multimediaUnlocked: true);
    }
  }

  Future<bool> restore() async {
    final bool restored = await _store.restorePurchases();
    await refresh();
    return restored;
  }

  /// Debug-only helper used by the store sheet when no billing rail exists.
  Future<void> devGrant(String sku) async {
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
