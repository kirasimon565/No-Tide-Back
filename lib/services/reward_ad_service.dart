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
///
/// Consent (UMP) is deferred by design: the Mobile Ads SDK is not
/// initialized at app launch, so the horror intro never opens behind a
/// consent wall. The first [preload]/[showRewarded] runs the UMP flow
/// (consent-info update → consent form when required → `canRequestAds()`)
/// and only then calls `MobileAds.initialize()` — once per process —
/// before any ad is requested.
class RewardAdService {
  RewardAdService._();

  /// Builds a service on Android, null everywhere else.
  static RewardAdService? create() =>
      Platform.isAndroid ? RewardAdService._() : null;

  /// The rewarded unit configured in AdMob for this app.
  static const String adUnitId = 'ca-app-pub-4711204467923680/7572042564';

  /// Whether the Mobile Ads SDK has been initialized this process. UMP
  /// consent gates the one `MobileAds.initialize()` call: nothing is
  /// initialized (and no ad requested) until consent allows it.
  static bool _adsInitialized = false;

  /// The in-flight consent flow, shared so a [preload] racing a tap (or
  /// two sheet opens in quick succession) runs UMP exactly once at a time.
  static Future<bool>? _consentFlowInFlight;

  /// True under `flutter test`, where no Android UMP runtime exists:
  /// plugin callbacks never fire and their internal futures error
  /// unhandled, dangling timers in fake-async widget tests. The
  /// callback-based entry points short-circuit there; the Future-based
  /// SDK calls are already awaited inside try/catch.
  static bool get _hostTest =>
      Platform.environment['FLUTTER_TEST'] == 'true';

  /// Refreshes UMP consent info without showing any UI. The plugin API is
  /// callback-based, so this bridges through a completer bounded by
  /// [timeout]; every failure path (offline first run, plugin missing in
  /// tests) resolves false instead of hanging.
  static Future<bool> _refreshConsentInfo({
    Duration timeout = const Duration(seconds: 10),
  }) {
    if (_hostTest) return Future<bool>.value(false);
    final Completer<bool> done = Completer<bool>();
    void finish(bool ok) {
      if (!done.isCompleted) done.complete(ok);
    }

    final Timer timer = Timer(timeout, () => finish(false));
    // The plugin's callback API launches its own future internally; when
    // the platform side is absent (host tests) that future completes with
    // MissingPluginException and nobody owns it. The zone guard routes it
    // (and any synchronous throw) into the same false result instead of
    // escaping as an unhandled async error.
    runZonedGuarded(() {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => finish(true),
        (FormError error) {
          debugPrint('RewardAdService: consent update failed: $error');
          finish(false);
        },
      );
    }, (Object error, StackTrace stack) {
      debugPrint('RewardAdService: consent update threw: $error');
      finish(false);
    });
    return done.future.whenComplete(timer.cancel);
  }

  /// True when the player's region requires a privacy-options entry point
  /// (EEA/UK once consent info is known), so Settings can show the
  /// "Manage Ad Consent" row. The status is meaningless (`unknown`) until
  /// a consent-info update has run, so this refreshes best-effort first;
  /// any failure resolves false and the row stays hidden.
  static Future<bool> isPrivacyOptionsRequired() async {
    try {
      await _refreshConsentInfo(timeout: const Duration(seconds: 5));
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (error) {
      debugPrint('RewardAdService: privacy options status failed: $error');
      return false;
    }
  }

  /// Shows the UMP privacy-options form so players who must be offered
  /// one can revisit their ad-consent choices at any time. Fire-and-
  /// forget from the caller's side; errors are logged, never thrown
  /// into the settings UI.
  static void showPrivacyOptionsForm() {
    if (_hostTest) return;
    // Zone-guarded for the same reason as _refreshConsentInfo: the
    // plugin's internal future must never surface as an unhandled error.
    runZonedGuarded(() {
      ConsentForm.showPrivacyOptionsForm((FormError? error) {
        if (error != null) {
          debugPrint('RewardAdService: privacy options form error: $error');
        }
      });
    }, (Object error, StackTrace stack) {
      debugPrint('RewardAdService: privacy options form threw: $error');
    });
  }

  /// The deferred-consent gate every ad request passes through: runs the
  /// UMP flow once (shared while in flight), initializes the Mobile Ads
  /// SDK on success, and reports whether ads may be requested. Failures
  /// resolve false without latching — the next tap retries.
  static Future<bool> _ensureConsentAndInitialize() {
    if (_adsInitialized) return Future<bool>.value(true);
    return _consentFlowInFlight ??= _runConsentFlow().whenComplete(() {
      _consentFlowInFlight = null;
    });
  }

  /// requestConsentInfoUpdate → consent form (only when the refresh
  /// succeeded) → canRequestAds → initialize. Offline, a failed refresh
  /// still consults `canRequestAds()`, so a returning EEA player with
  /// cached consent keeps working ads; a first-run offline player simply
  /// gets no ads until a later tap succeeds.
  static Future<bool> _runConsentFlow() async {
    try {
      if (await _refreshConsentInfo()) {
        // Bounded wait: a player reading the form for a long while must
        // not wedge the shop's busy state forever. A timeout falls
        // through to canRequestAds (still false until dismissed), and
        // the next tap re-runs the flow.
        final Completer<void> formDone = Completer<void>();
        void finishForm() {
          if (!formDone.isCompleted) formDone.complete();
        }

        final Timer formTimer =
            Timer(const Duration(seconds: 30), finishForm);
        runZonedGuarded(() {
          ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
            if (error != null) {
              debugPrint('RewardAdService: consent form error: $error');
            }
            finishForm();
          });
        }, (Object error, StackTrace stack) {
          debugPrint('RewardAdService: consent form threw: $error');
          finishForm();
        });
        await formDone.future.whenComplete(formTimer.cancel);
      }
      if (!await ConsentInformation.instance.canRequestAds()) {
        debugPrint('RewardAdService: consent does not allow ads yet');
        return false;
      }
      await MobileAds.instance.initialize();
      _adsInitialized = true;
      return true;
    } catch (error) {
      debugPrint('RewardAdService: consent flow failed: $error');
      return false;
    }
  }

  RewardedAd? _ad;
  bool _loading = false;
  bool _disposed = false;

  /// Warms one ad so the next tap shows instantly. Fire-and-forget:
  /// failures are logged and a later tap simply loads on demand.
  Future<void> preload() async {
    if (_disposed || _ad != null || _loading) return;
    _loading = true;
    try {
      // Deferred UMP: no consent, no SDK init, no ad request. A failed
      // gate simply leaves the preload for a later tap to retry.
      if (!await _ensureConsentAndInitialize()) {
        _loading = false;
        return;
      }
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
    if (!await _ensureConsentAndInitialize()) return;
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
