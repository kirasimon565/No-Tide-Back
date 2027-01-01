import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/store_skus.dart';
import '../../core/i18n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/backend_api.dart';
import '../../services/game_store.dart';
import '../../services/play_billing.dart';
import '../../services/reward_ad_service.dart';
import '../widgets/common_widgets.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';

/// The Store app (round 13): the player's coin balance, the Multimedia
/// Package and the coin packs — moved out of the profile modal into its
/// own home-screen app.
///
/// Purchases run through the same rail as the store sheet
/// (`economyProvider.purchase`), with Play's real localised prices loaded
/// the same way. No coins are ever invented by this screen. Rewarded ads
/// and restore live here too, on the sheet's exact paths: the Worker mints
/// ad coins (`BackendApi.claimAdReward`, daily cap enforced server-side,
/// `AdRewardLocal` only mirrors it for the button state) and restore
/// settles anything Play still holds (`economyProvider.restore`).
class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key});

  @override
  ConsumerState<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends ConsumerState<StoreScreen> {
  String? _busySku;
  bool _catalogueChecked = false;
  Map<String, PlayProduct> _prices = const <String, PlayProduct>{};
  RewardAdService? _rewardAds;
  int _adsWatchedToday = 0;
  bool _adBusy = false;
  bool _restoreBusy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrices());
    unawaited(_initRewardAds());
    unawaited(_restoreOnOpen());
  }

  @override
  void dispose() {
    _rewardAds?.dispose();
    super.dispose();
  }

  /// Reads the local ad mirror and warms the first rewarded ad (Android
  /// only; elsewhere the service is null and the button stays inert).
  /// Mirrors the store sheet exactly — one service per surface is fine
  /// because `preload`/`showRewarded` are idempotent per instance and the
  /// Worker, not the client, is the grant authority.
  Future<void> _initRewardAds() async {
    final int watched = await AdRewardLocal.watchedToday();
    if (!mounted) return;
    setState(() => _adsWatchedToday = watched);
    _rewardAds = RewardAdService.create();
    unawaited(_rewardAds?.preload());
  }

  /// Opening the Store settles any completed-but-unfinished Play order
  /// (killed mid-purchase, reinstall), the same silent recovery the sheet
  /// runs on open. Failures are swallowed: the manual Restore button
  /// below is the visible retry, and a failed auto-restore must never
  /// break simply opening the store.
  Future<void> _restoreOnOpen() async {
    if (!StoreSkus.paidEconomyEnabled) return;
    try {
      await ref.read(economyProvider.notifier).restore();
    } catch (error) {
      debugPrint('StoreScreen: auto-restore on open failed: $error');
    }
  }

  /// Tap target for the ad button: show one rewarded ad; the reward claim
  /// itself runs through [_claimAdReward] when AdMob reports it earned.
  Future<void> _onWatchAd(String? uid) async {
    final RewardAdService? ads = _rewardAds;
    if (_adBusy || uid == null || ads == null) return;
    setState(() => _adBusy = true);
    try {
      await ads.showRewarded(onReward: () => _claimAdReward(uid));
    } catch (error) {
      debugPrint('StoreScreen: rewarded ad failed: $error');
    } finally {
      if (mounted) setState(() => _adBusy = false);
    }
  }

  /// The ONLY path from a watched ad to coins: the Worker re-checks the
  /// daily cap from Firestore and mints server-side. The economy stream
  /// then shows the new balance; this screen only mirrors the outcome.
  Future<void> _claimAdReward(String uid) async {
    final RewardClaim result = await const BackendApi().claimAdReward(uid);
    if (!mounted) return;
    switch (result) {
      case RewardClaim.granted:
        setState(() => _adsWatchedToday += 1);
        unawaited(AdRewardLocal.record(_adsWatchedToday));
        _say(context.tr('store.watch_ad_granted'));
      case RewardClaim.limitReached:
        setState(() => _adsWatchedToday = BackendApi.adDailyLimit);
        unawaited(AdRewardLocal.record(_adsWatchedToday));
        _say(context.tr('store.watch_ad_limit'));
      case RewardClaim.unavailable:
        _say(context.tr('store.watch_ad_error'));
    }
  }

  /// Manual restore: settles anything Play reports as purchased for this
  /// account, through the same journal -> Worker -> finish path as a
  /// fresh purchase. Idempotent per order, so a second tap grants nothing
  /// twice.
  Future<void> _restorePurchases() async {
    if (_restoreBusy) return;
    setState(() => _restoreBusy = true);
    bool restored = false;
    try {
      restored = await ref.read(economyProvider.notifier).restore();
    } catch (error) {
      debugPrint('StoreScreen: restore failed: $error');
    }
    if (!mounted) return;
    setState(() => _restoreBusy = false);
    _say(context.tr(restored ? 'store.restored_ok' : 'store.restored_none'));
  }

  /// The free-coins rail under the coin packs, as on the sheet. Disabled
  /// while an ad runs, at the daily cap, or signed out; at the cap it
  /// carries the limit as a tooltip and a caption.
  Widget _rewardAdButton(PlayerEconomyState economy) {
    final bool limitReached = _adsWatchedToday >= BackendApi.adDailyLimit;
    final bool disabled = _adBusy || limitReached || !economy.isSignedIn;
    final ConsoleButton button = ConsoleButton(
      label: context.tr('store.watch_ad'),
      icon: Icons.play_circle_outline_rounded,
      muted: disabled,
      busy: _adBusy,
      height: 46,
      onPressed: disabled ? null : () => _onWatchAd(economy.user?.uid),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (limitReached)
          Tooltip(message: context.tr('store.watch_ad_limit'), child: button)
        else
          button,
        if (limitReached) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            context.tr('store.watch_ad_limit'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              color: Color(0xFF8E8E93),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _loadPrices() async {
    if (!StoreSkus.paidEconomyEnabled) {
      if (mounted) setState(() => _catalogueChecked = true);
      return;
    }
    try {
      // Inside the try on purpose: gameStoreProvider constructs GameStore,
      // whose constructor touches FirebaseAuth.instance — without an
      // initialized Firebase app (widget tests, a broken
      // google-services.json) the provider is in error state and reading
      // it throws. Prices then simply stay unloaded.
      final GameStore store = ref.read(gameStoreProvider);
      final List<PlayProduct> loaded = await store.play.loadProducts(<String>[
        StoreSkus.multimediaPack,
        for (final CoinPack pack in StoreSkus.coinPacks) pack.sku,
      ]);
      if (!mounted) return;
      setState(() {
        _catalogueChecked = true;
        _prices = <String, PlayProduct>{
          for (final PlayProduct product in loaded) product.productId: product,
        };
      });
    } catch (error) {
      debugPrint('StoreScreen: price load failed: $error');
      if (mounted) setState(() => _catalogueChecked = true);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF1C1C1E),
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }

  Future<void> _buy(String sku) async {
    if (_busySku != null) return;
    if (!StoreSkus.paidEconomyEnabled) return;
    if (sku == StoreSkus.multimediaPack &&
        ref.read(economyProvider).multimediaUnlocked) {
      _say(context.tr('store.msg_already_own'));
      return;
    }
    final EconomyNotifier notifier = ref.read(economyProvider.notifier);
    if (!ref.read(economyProvider).isSignedIn) {
      _say(context.tr('store.msg_signin_first'));
      return;
    }

    setState(() => _busySku = sku);
    final PurchaseResult result = await notifier.purchase(sku);
    if (!mounted) return;
    setState(() => _busySku = null);

    String resolvedMessage(String fallbackKey) {
      if (result.messageKey != null) {
        return context.l10n.tf(
          result.messageKey!,
          <String, Object?>{...?result.messageArgs},
        );
      }
      return result.message ?? context.tr(fallbackKey);
    }

    if (result.pending) {
      _say(context.tr('store.msg_pending_settle'));
      return;
    }
    if (result.cancelled) {
      _say(context.tr('store.msg_cancelled'));
      return;
    }
    if (result.success) {
      _say(!result.cloudSynced
          ? resolvedMessage('store.msg_cloud_failed_reopen')
          : result.simulated
              ? context.tr('store.msg_sandbox')
              : context.tr('store.msg_confirmed_account'));
      await notifier.refresh();
      return;
    }
    _say(resolvedMessage('store.msg_failed_retry'));
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    final bool owned = economy.multimediaUnlocked;

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: EdgeSwipeBack(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: Column(
                children: <Widget>[
                  NtbStatusBar(game: game),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
                          child: Text(
                            context.tr('store.screen_title'),
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                        // Coin balance.
                        _Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                _CardLabel(context.tr('store.coin_balance')),
                                const SizedBox(height: 8),
                                Row(
                                  children: <Widget>[
                                    const Icon(
                                      Icons.monetization_on_rounded,
                                      size: 26,
                                      color: Color(0xFFFFD60A),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${economy.coins}',
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 28,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFFFFFFF),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  context.tr('store.coins_label'),
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: Color(0xFF8E8E93),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Multimedia Package.
                        _Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                _CardLabel(context.tr('store.multimedia_package')),
                                const SizedBox(height: 8),
                                Text(
                                  context.tr('store.package_line'),
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    color: Color(0xFF8E8E93),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (owned)
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 18,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        context.tr('store.owned_title'),
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                        ),
                                      ),
                                    ],
                                  )
                                else if (!StoreSkus.paidEconomyEnabled)
                                  Text(
                                    context.tr('store.included_title'),
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFFFFFFF),
                                    ),
                                  )
                                else
                                  _BuyButton(
                                    accent: accent,
                                    busy: _busySku == StoreSkus.multimediaPack,
                                    enabled: _busySku == null && _catalogueChecked,
                                    label: _prices[StoreSkus.multimediaPack]?.price ??
                                        context.tr('store.buy_title'),
                                    onPressed: () => _buy(StoreSkus.multimediaPack),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Text(
                            context.tr('store.coin_packs'),
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: Color(0xFF8E8E93),
                            ),
                          ),
                        ),
                        for (final CoinPack pack in StoreSkus.coinPacks) ...<Widget>[
                          _Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          context.tr('sku.${pack.sku}.title'),
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFFFFFFF),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          context.l10n.tf(
                                            'store.pack_line',
                                            <String, Object?>{
                                              'n': pack.coins,
                                              'tag': context.tr(
                                                'sku.${pack.sku}.tag',
                                              ),
                                            },
                                          ),
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 13,
                                            color: Color(0xFF8E8E93),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          context.tr('sku.${pack.sku}.blurb'),
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 12,
                                            fontStyle: FontStyle.italic,
                                            color: Color(0xFF6E6E73),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  _BuyButton(
                                    accent: accent,
                                    busy: _busySku == pack.sku,
                                    enabled: _busySku == null && _catalogueChecked,
                                    label: _prices[pack.sku]?.price ?? context.tr('store.buy_title'),
                                    onPressed: () => _buy(pack.sku),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        // Free coins, honestly slow: three rewarded ads a
                        // day, minted by the Worker only. Below the packs
                        // so paid remains primary — same placement as the
                        // store sheet.
                        if (StoreSkus.paidEconomyEnabled) ...<Widget>[
                          const SizedBox(height: 4),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            child: _rewardAdButton(economy),
                          ),
                          const SizedBox(height: 12),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            child: ConsoleButton(
                              label: context.tr('store.restore_purchases'),
                              icon: Icons.restore_rounded,
                              muted: true,
                              busy: _restoreBusy,
                              height: 46,
                              onPressed:
                                  _restoreBusy ? null : _restorePurchases,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: GestureBar(
                edgeBack: false,
                onHome: () => Navigator.of(context)
                    .popUntil((Route<dynamic> r) => r.isFirst),
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The settings-family card: `#1C1C1E`, 14px radius, 1px `#2C2C2E`,
/// 16px side margins.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2C2C2E)),
      ),
      child: child,
    );
  }
}

class _CardLabel extends StatelessWidget {
  const _CardLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
          color: Color(0xFF8E8E93),
        ),
      );
}

class _BuyButton extends StatelessWidget {
  const _BuyButton({
    required this.accent,
    required this.busy,
    required this.enabled,
    required this.label,
    required this.onPressed,
  });

  final Color accent;
  final bool busy;
  final bool enabled;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: enabled && !busy ? onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: const Color(0xFFFFFFFF),
        disabledBackgroundColor: const Color(0xFF2C2C2E),
        disabledForegroundColor: const Color(0xFF8E8E93),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      ),
      child: busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              label,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}
