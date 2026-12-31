import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Loads and shows the store sheet's single rewarded ad unit.
///
/// Flow the sheet drives: [preload] at sheet open (best-effort) → tap →
/// [showRewarded] → AdMob reports the reward → the caller claims the grant
/// from the Worker → ad dismissed → preload the next one. Earned-reward
/// handling itself lives in the sheet/BackendApi; this wrapper only owns
/// the ad lifecycle.
///
/// Non-Android hosts (widget tests, store captures, desktop) never get a
/// service: [create] returns null there, so the sheet's ad button stays
/// inert instead of touching a method channel that does not exist.
class RewardAdService {
  RewardAdService._();

  /// Builds a service on Android, null everywhere else.
  static RewardAdService? create() =>
      Platform.isAndroid ? RewardAdService._() : null;

  /// The rewarded unit configured in AdMob for this app.
  static const String adUnitId = 'ca-app-pub-4711204467923680/7572042564';

  RewardedAd? _ad;
  bool _loading = false;
  bool _disposed = false;

  /// Warms one ad so the next tap shows instantly. Fire-and-forget:
  /// failures are logged and a later tap simply loads on demand.
  Future<void> preload() async {
    if (_disposed || _ad != null || _loading) return;
    _loading = true;
    try {
      await RewardedAd.load(
        adUnitId: adUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (RewardedAd ad) {
            _loading = false;
            if (_disposed) {
              ad.dispose();
              return;
            }
            _ad = ad;
          },
          onAdFailedToLoad: (LoadAdError error) {
            _loading = false;
            debugPrint('RewardAdService: preload failed: $error');
          },
        ),
      );
    } catch (error) {
      _loading = false;
      debugPrint('RewardAdService: preload threw: $error');
    }
  }

  /// Shows one rewarded ad, loading it first when the preload missed.
  /// [onReward] fires when AdMob reports the reward earned (before the
  /// dismissal, while the player still sees the ad's end card). The
  /// returned future completes when the ad leaves the screen; it resolves
  /// silently when no ad could be loaded or shown.
  Future<void> showRewarded({
    required Future<void> Function() onReward,
  }) async {
    if (_disposed) return;
    RewardedAd? ad = _ad;
    _ad = null;
    ad ??= await _loadOnce();
    if (ad == null) return;
    if (_disposed) {
      ad.dispose();
      return;
    }
    final Completer<void> done = Completer<void>();
    void finish(Ad finished) {
      finished.dispose();
      if (!done.isCompleted) done.complete();
      unawaited(preload());
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: finish,
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('RewardAdService: show failed: $error');
        finish(ad);
      },
    );
    try {
      ad.show(
        onUserEarnedReward: (ad, reward) {
          unawaited(onReward());
        },
      );
    } catch (error) {
      debugPrint('RewardAdService: show threw: $error');
      finish(ad);
    }
    await done.future;
  }

  /// One on-demand load for a tap that beat the preload. Completes null on
  /// any failure so the caller can simply reset its busy state.
  Future<RewardedAd?> _loadOnce() async {
    final Completer<RewardedAd?> completer = Completer<RewardedAd?>();
    try {
      await RewardedAd.load(
        adUnitId: adUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (RewardedAd ad) {
            if (!completer.isCompleted) completer.complete(ad);
          },
          onAdFailedToLoad: (LoadAdError error) {
            debugPrint('RewardAdService: load failed: $error');
            if (!completer.isCompleted) completer.complete(null);
          },
        ),
      );
    } catch (error) {
      debugPrint('RewardAdService: load threw: $error');
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }

  /// Releases the loaded ad (if any) and drops late callbacks. Called from
  /// the sheet's dispose.
  void dispose() {
    _disposed = true;
    _ad?.dispose();
    _ad = null;
  }
}
