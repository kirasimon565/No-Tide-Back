import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/store_skus.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../services/game_store.dart';
import '../../services/play_billing.dart';
import '../../services/backend_api.dart';
import '../../services/play_verifier.dart';
import '../../services/reward_ad_service.dart';
import 'common_widgets.dart';

/// Screen 8 — the relay store surface.
///
/// The active store uses Google Play Billing for product discovery, checkout,
/// purchase acknowledgement, and restore. Client-side receipt checks and the
/// account/local grant path are described in `docs/payments.md`.
Future<void> showStoreModalSheet(
  BuildContext context, {
  bool focusMultimedia = false,
  int? missingCoins,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => StoreModalSheet(
      focusMultimedia: focusMultimedia,
      missingCoins: missingCoins,
    ),
  );
}

class StoreModalSheet extends ConsumerStatefulWidget {
  const StoreModalSheet({this.focusMultimedia = false, this.missingCoins, super.key});

  final bool focusMultimedia;
  final int? missingCoins;

  @override
  ConsumerState<StoreModalSheet> createState() => _StoreModalSheetState();
}

enum _Phase {
  idle,
  opening,
  done,
  failed,

  /// Play is holding the order but has not taken the money. Not a failure and
  /// not a cancellation — the payment is unfinished, and it settles by itself.
  /// It gets its own phase because the header used to read "CANCELLED" over a
  /// body describing a pending payment, which is how a player learns to distrust
  /// the whole screen.
  pending,
}

class _StoreModalSheetState extends ConsumerState<StoreModalSheet> {
  String? _busySku;
  _Phase _phase = _Phase.idle;
  String _status = '';

  /// Play's catalogue for this build, keyed by product id.
  ///
  /// Loaded when the sheet opens, so the sheet shows the price Play will
  /// actually charge (localised, tax included) instead of inventing one — and
  /// says plainly when a product is not for sale yet, because the Play Console
  /// listing may still be in review.
  Map<String, PlayProduct> _prices = const <String, PlayProduct>{};

  /// Whether the catalogue has answered once. Before it does, an empty map means
  /// "still asking"; after, it means "Play has nothing for this build".
  bool _catalogueChecked = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrices());
    unawaited(_checkPendingOrders());
    unawaited(_initRewardAds());
  }

  @override
  void dispose() {
    _rewardAds?.dispose();
    super.dispose();
  }

  /// Ask Play whether a previous payment is still clearing.
  ///
  /// A player who paid, saw nothing unlock and reopened the store needs an
  /// answer that is not "0 coins". This runs on every open because the state
  /// changes on Play's side, not the app's, and there is no callback for it.
  Future<void> _checkPendingOrders() async {
    if (!StoreSkus.paidEconomyEnabled) return;
    try {
      // Inside the try: gameStoreProvider is in error state (and throws
      // on read) when Firebase was never initialized — see StoreScreen.
      final GameStore store = ref.read(gameStoreProvider);
      // A completed-but-unfinished order is settled here as well: restore grants
      // anything Play reports as purchased, which is what recovers a purchase
      // whose app was killed mid-flow.
      final bool restored = await ref.read(economyProvider.notifier).restore();
      if (!mounted) return;
      final bool pending = await store.hasPendingPlayOrders();
      if (!mounted) return;
      if (restored) {
        setState(() {
          _phase = _Phase.done;
          _messageIsError = false;
          _message = context.tr('store.msg_pending_grant');
        });
        return;
      }
      if (!pending) return;
      final Set<String> skus = store.pendingSkus;
      final String names = skus.isEmpty
          ? context.tr('store.msg_a_payment')
          : skus
              .map((String sku) => StoreSkus.displayName(sku, context.l10n))
              .join(', ');
      setState(() {
        _phase = _Phase.idle;
        _messageIsError = false;
        _message = context.l10n.tf(
          'store.msg_confirming',
          <String, Object?>{'names': names},
        );
      });
    } catch (error) {
      debugPrint('StoreModalSheet._checkPendingOrders: $error');
    }
  }

  /// One predicate for the notice and every buy button, so they can never
  /// disagree. Release checkout requires the configured Play licensing key for
  /// the client-side receipt checks used by this purchase flow.
  bool get _canVerifyReceipts =>
      StoreSkus.paidEconomyEnabled && PlayVerifier.isConfigured;

  Future<void> _loadPrices() async {
    if (!StoreSkus.paidEconomyEnabled) {
      _catalogueChecked = true;
      return;
    }
    try {
      // Inside the try: see _checkPendingOrders.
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
      debugPrint('StoreModalSheet: price load failed: $error');
      if (mounted) setState(() => _catalogueChecked = true);
    }
  }

  String? _message;
  bool _messageIsError = false;

  /// The underlying error behind [_message], when there is one.
  ///
  /// Kept separate from the sentence the player reads: the sentence has to stay
  /// short and honest, and this has to stay exact enough to diagnose a charge
  /// with no grant. The last version of this screen showed "Error — You already
  /// own this item" for a payment Play had refused, which named neither cause.
  String? _diagnostic;

  /// Rewarded-ad state.
  ///
  /// The Worker (see worker/) is the authority for the daily cap and for
  /// minting the coins; [_adsWatchedToday] is only the local mirror that
  /// lets the button disable itself without a round trip. A 429 at claim
  /// time pins the mirror back to the cap.
  RewardAdService? _rewardAds;
  int _adsWatchedToday = 0;
  bool _adBusy = false;

  /// Reads the local mirror and warms the first rewarded ad (Android only;
  /// elsewhere the service is null and the button stays inert).
  Future<void> _initRewardAds() async {
    final int watched = await AdRewardLocal.watchedToday();
    if (!mounted) return;
    setState(() => _adsWatchedToday = watched);
    _rewardAds = RewardAdService.create();
    unawaited(_rewardAds?.preload());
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
      debugPrint('StoreModalSheet: rewarded ad failed: $error');
    } finally {
      if (mounted) setState(() => _adBusy = false);
    }
  }

  /// The ONLY path from a watched ad to coins: the Worker re-checks the
  /// daily cap from Firestore and mints server-side. The economy stream
  /// then shows the new balance; this sheet only mirrors the outcome.
  Future<void> _claimAdReward(String uid) async {
    final RewardClaim result = await const BackendApi().claimAdReward(uid);
    if (!mounted) return;
    switch (result) {
      case RewardClaim.granted:
        setState(() {
          _adsWatchedToday += 1;
          _phase = _Phase.done;
          _messageIsError = false;
          _message = context.tr('store.watch_ad_granted');
          _diagnostic = null;
        });
        unawaited(AdRewardLocal.record(_adsWatchedToday));
      case RewardClaim.limitReached:
        setState(() {
          _adsWatchedToday = BackendApi.adDailyLimit;
          _phase = _Phase.done;
          _messageIsError = false;
          _message = context.tr('store.watch_ad_limit');
          _diagnostic = null;
        });
        unawaited(AdRewardLocal.record(_adsWatchedToday));
      case RewardClaim.unavailable:
        setState(() {
          _phase = _Phase.failed;
          _messageIsError = true;
          _message = context.tr('store.watch_ad_error');
          _diagnostic = null;
        });
    }
  }

  /// The free-coins rail under the coin packs. Disabled while an ad, a
  /// claim, or the daily cap says no; at the cap it carries the limit as a
  /// tooltip and a caption (spec wording) so the reason is one long-press
  /// or one glance away.
  Widget _rewardAdButton(BuildContext context, PlayerEconomyState economy) {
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
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 12.5,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }

  /// The purchase sentence in the reader's language: the billing
  /// layer's keyed message when it brought one, else its raw text,
  /// else the sheet's own fallback for this outcome.
  String _resolvedResultMessage(PurchaseResult result, String fallbackKey) {
    if (result.messageKey != null) {
      return context.l10n.tf(
        result.messageKey!,
        <String, Object?>{...?result.messageArgs},
      );
    }
    return result.message ?? context.tr(fallbackKey);
  }

  Future<void> _buy(String sku) async {
    if (_busySku != null) return;
    // Retain a hard guard when a build explicitly disables the paid economy,
    // so stale taps or future callers cannot create purchase state.
    if (!StoreSkus.paidEconomyEnabled) return;
    // Last line of defence. The button is disabled and reads OWNED, but a stored
    // tap, a rebuilt sheet with a stale state, or a future caller must not be
    // able to charge for something the account already owns.
    if (sku == StoreSkus.multimediaPack &&
        ref.read(economyProvider).multimediaUnlocked) {
      setState(() {
        _phase = _Phase.done;
        _messageIsError = false;
        _diagnostic = null;
        _message = context.tr('store.msg_already_own');
      });
      return;
    }
    final EconomyNotifier notifier = ref.read(economyProvider.notifier);

    // Purchases are tied to the Google UID, because that is the document the
    // entitlement is written to. Say so before opening a payment window.
    if (!ref.read(economyProvider).isSignedIn) {
      setState(() {
        _busySku = null;
        _phase = _Phase.failed;
        _messageIsError = true;
        _message = context.tr('store.msg_signin_first');
      });
      return;
    }

    setState(() {
      _busySku = sku;
      _phase = _Phase.opening;
      _message = null;
      _diagnostic = null;
      _status = context.tr('store.status_opening');
    });

    final PurchaseResult result = await notifier.purchase(sku);

    // Whatever happened — success, cancel, failure, or a widget that was
    // unmounted while the player was paying — the busy flag must clear, or every
    // BUY button stays disabled until the app restarts.
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _phase = result.cloudSynced ? _Phase.done : _Phase.failed;
        _status = result.cloudSynced
            ? context.tr('store.status_saved_relay')
            : context.tr('store.status_granted_local');
        _messageIsError = !result.cloudSynced;
        _diagnostic = result.diagnostic;
        _message = !result.cloudSynced
            // Payment cleared, cloud write did not. Say exactly that.
            ? _resolvedResultMessage(result, 'store.msg_cloud_failed_restore')
            : result.simulated
                ? context.tr('store.msg_sandbox')
                : context.tr('store.msg_confirmed_uid');
      });
      await notifier.refresh();
      if (mounted) setState(() => _busySku = null);
      return;
    }
    // Every other exit from this method clears busy below.

    setState(() {
      _busySku = null;
      if (result.cancelled) {
        _phase = _Phase.idle;
        _messageIsError = false;
        _message = context.tr('store.msg_closed');
      } else if (result.pending) {
        // Not an error, and not a reason to try again. Play will hand the
        // purchase back through `redelivered` once the money clears, and the
        // listener above this sheet puts it on screen then.
        _phase = _Phase.pending;
        _messageIsError = false;
        _message = _resolvedResultMessage(result, 'store.msg_processing');
      } else {
        _phase = _Phase.failed;
        _messageIsError = true;
        _message = _resolvedResultMessage(result, 'store.msg_incomplete');
        _diagnostic = result.diagnostic;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);
    // Purchases are written to the signed-in uid, so the sheet blocks them
    // before a payment window opens, not after a charge.
    final bool signedIn = economy.isSignedIn;
    final GameStore store = ref.watch(gameStoreProvider);
    final double bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return DraggableScrollableSheet(
      initialChildSize: widget.focusMultimedia ? 0.88 : 0.8,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      expand: false,
      builder: (BuildContext context, ScrollController controller) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surfacePhone,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
            border: Border(
              top: BorderSide(color: AppColors.divider.withValues(alpha: 0.9), width: 0.8),
            ),
          ),
          child: ListView(
            controller: controller,
            padding: EdgeInsets.fromLTRB(18, 10, 18, 26 + bottomInset),
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 18),
                  color: AppColors.divider,
                ),
              ),

              // A copy Play did not install cannot buy: Play serves products
              // only to installs it delivered. Saying that at the top is the
              // difference between "this build is broken" and "this copy is the
              // wrong copy", and the second one has a one-line fix (install from
              // Play) rather than an investigation.
              if (StoreSkus.paidEconomyEnabled &&
                  !store.isPlayInstall &&
                  store.installerSource != null) ...<Widget>[
                _SideloadNotice(
                  installer: store.installerSource,
                  catalogueError: store.play.lastCatalogueError,
                ),
                const SizedBox(height: 14),
              ],

              // ------------------------------------------------------- header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          context.tr('store.relay_store'),
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 12.5,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          StoreSkus.paidEconomyEnabled
                              ? context.tr('store.tagline_paid')
                              : context.tr('store.tagline_free'),
                          style: AppTypography.scriptHeading.copyWith(
                            fontSize: 31,
                            height: 1.14,
                            color: AppColors.accentPremium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (StoreSkus.paidEconomyEnabled)
                _BalanceStrip(
                  coins: economy.coins,
                  signedIn: signedIn,
                  syncing: economy.isSyncing,
                )
              else
                _Notice(
                  tone: _Tone.success,
                  text: context.tr('store.included_note'),
                ),
              if (StoreSkus.paidEconomyEnabled && !signedIn) ...<Widget>[
                const SizedBox(height: 10),
                _Notice(
                  tone: _Tone.danger,
                  text: context.tr('store.not_signed_in_note'),
                ),
              ],
              if (StoreSkus.paidEconomyEnabled &&
                  _catalogueChecked &&
                  _prices.isEmpty) ...<Widget>[
                const SizedBox(height: 12),
                // True while the Play Console listing is still in review, and
                // true on any non-Play build. Either way the honest thing is to
                // say it before the player taps a button that cannot work,
                // rather than after a payment window fails to open.
                _Notice(
                  tone: _Tone.danger,
                  text: context.tr('store.no_products_note'),
                ),
              ],
              // Products are listed but this build cannot verify a receipt.
              // Showing the prices and letting a payment through would take
              // money for something the app must refuse to grant, so it is said
              // plainly and the buy buttons are disabled below.
              if (StoreSkus.paidEconomyEnabled &&
                  _catalogueChecked &&
                  _prices.isNotEmpty &&
                  !_canVerifyReceipts)
                const SizedBox(height: 12),
              if (StoreSkus.paidEconomyEnabled &&
                  _catalogueChecked &&
                  _prices.isNotEmpty &&
                  !_canVerifyReceipts)
                _Notice(
                  tone: _Tone.danger,
                  text: context.tr('store.unavailable_note'),
                ),
              if (StoreSkus.paidEconomyEnabled && widget.missingCoins != null) ...<Widget>[
                const SizedBox(height: 12),
                _Notice(
                  tone: _Tone.danger,
                  text: context.l10n.tf(
                    'store.needs_coins',
                    <String, Object?>{'n': widget.missingCoins},
                  ),
                ),
              ],
              const SizedBox(height: 26),

              // --------------------------------------------- featured package
              _PackagePanel(
                owned: economy.multimediaUnlocked,
                included: !StoreSkus.paidEconomyEnabled,
                busy: _busySku == StoreSkus.multimediaPack,
                disabled: _busySku != null || !signedIn || !_canVerifyReceipts,
                onBuy: () => _buy(StoreSkus.multimediaPack),
                priceLabel: _prices[StoreSkus.multimediaPack]?.price,
              ),
              const SizedBox(height: 30),

              if (StoreSkus.paidEconomyEnabled) ...<Widget>[
                RuleLabel(context.tr('store.coin_packs')),
                ...StoreSkus.coinPacks.map((CoinPack pack) {
                  final bool featured = pack.sku == StoreSkus.coins500;
                  final Widget card = _CoinPackCard(
                    pack: pack,
                    busy: _busySku == pack.sku,
                    disabled:
                        _busySku != null || !signedIn || !_canVerifyReceipts,
                    onBuy: () => _buy(pack.sku),
                    priceLabel: _prices[pack.sku]?.price,
                  );
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: 14,
                      top: featured ? 12 : 0,
                    ),
                    child: featured
                        ? Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              card,
                              Positioned(
                                top: -11,
                                left: 16,
                                child: _PopularRibbon(
                                  context.tr('sku.${pack.sku}.tag'),
                                ),
                              ),
                            ],
                          )
                        : card,
                  );
                }),
              ],

              // Free coins, honestly slow: three rewarded ads a day, minted
              // by the Worker only. Below the packs so paid remains primary.
              if (StoreSkus.paidEconomyEnabled) ...<Widget>[
                const SizedBox(height: 4),
                _rewardAdButton(context, economy),
              ],

              if (_busySku != null) ...<Widget>[
                const SizedBox(height: 14),
                _PaymentProgress(status: _status),
              ],
              if (_message != null && _busySku == null) ...<Widget>[
                const SizedBox(height: 14),
                _PurchaseResult(
                  phase: _phase,
                  message: _message!,
                  isError: _messageIsError,
                  storeLabel: store.storeType.label,
                  diagnostic: _diagnostic,
                ),
              ],

              const SizedBox(height: 14),
              if (StoreSkus.paidEconomyEnabled)
                ConsoleButton(
                  label: context.tr('store.restore_purchases'),
                  icon: Icons.restore_rounded,
                  muted: true,
                  height: 46,
                  onPressed: () async {
                    final bool ok =
                        await ref.read(economyProvider.notifier).restore();
                    if (!mounted) return;
                    setState(() {
                      _messageIsError = !ok;
                      _phase = ok ? _Phase.done : _Phase.failed;
                      _message = ok
                          ? context.tr('store.restored_ok')
                          : context.tr('store.restored_none');
                    });
                  },
                ),

              if (kDebugMode && StoreSkus.paidEconomyEnabled) ...<Widget>[
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextButton(
                        onPressed: () => ref
                            .read(economyProvider.notifier)
                            .devGrant(StoreSkus.multimediaPack),
                        child: Text(
                          context.tr('store.dev_grant_pack'),
                          style: AppTypography.labelDim.copyWith(fontSize: 9),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () =>
                            ref.read(economyProvider.notifier).devGrant(StoreSkus.coins500),
                        child: Text(
                          context.tr('store.dev_grant_coins'),
                          style: AppTypography.labelDim.copyWith(fontSize: 8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 22),
              Container(height: 1, color: AppColors.divider.withValues(alpha: 0.7)),
              const SizedBox(height: 16),
              Text(
                StoreSkus.paidEconomyEnabled
                    ? economy.isSignedIn
                        ? context.tr('store.coins_follow')
                        : context.tr('store.offline_coins')
                    : context.tr('store.no_economy_note'),
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 8),
              // The rail comes from the install source, so this line tells
              // support which project a payment would bill through. It is
              // diagnostic, not a feature: shown in debug builds and whenever
              // the rail is not the ordinary Play one, never on a clean release
              // where it reads to a player as a leftover debug overlay.
              if (StoreSkus.paidEconomyEnabled &&
                  (kDebugMode || !store.hasConfiguredRail))
                Text(
                  'RAIL: ${store.storeType.label.toUpperCase()}'
                  ' · ${store.storeType == StoreType.googlePlay ? context.tr('store.rail_verified') : context.tr('store.rail_key')}: '
                  '${store.railDescription}'
                  ' · MODE: ${kReleaseMode ? context.tr('store.mode_release') : context.tr('store.mode_debug')}',
                  style: AppTypography.labelDim.copyWith(
                    fontSize: 8,
                    height: 1.6,
                    color: store.hasConfiguredRail
                        ? AppColors.textMuted
                        : AppColors.accentPremium,
                  ),
                ),
              if (StoreSkus.paidEconomyEnabled && !store.hasConfiguredRail) ...<Widget>[
                const SizedBox(height: 6),
                _Notice(
                  tone: _Tone.danger,
                  text: context.tr('store.no_payment_method'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

enum _Tone { info, danger, success }

/// Coin balance + account state, top of the sheet.
class _BalanceStrip extends StatelessWidget {
  const _BalanceStrip({
    required this.coins,
    required this.signedIn,
    this.syncing = false,
  });

  final int coins;
  final bool signedIn;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard.withValues(alpha: 0.55),
        border: Border.all(color: AppColors.divider.withValues(alpha: 0.9), width: 0.7),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.monetization_on_outlined,
            size: 15,
            color: AppColors.accentPremium,
          ),
          const SizedBox(width: 8),
          Text(
            '$coins',
            style: AppTypography.label.copyWith(
              fontSize: 13,
              color: AppColors.accentPremium,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            context.tr('store.coins_label'),
            style: AppTypography.scriptCaption.copyWith(fontSize: 14),
          ),
          const Spacer(),
          if (syncing) ...<Widget>[
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.4,
                valueColor:
                    AlwaysStoppedAnimation<Color>(AppColors.accentPremium),
              ),
            ),
            const SizedBox(width: 8),
          ],
          StatusPill(
            signedIn
                ? context.tr('store.cloud_linked')
                : context.tr('store.offline'),
            color: signedIn
                ? AppColors.textSecondary
                : AppColors.accentPremium.withValues(alpha: 0.8),
            icon: signedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
            compact: true,
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.tone});

  final String text;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (tone) {
      _Tone.danger => AppColors.accentCrimson,
      _Tone.success => AppColors.accentSuccess,
      _Tone.info => AppColors.accentPremium,
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.7),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            tone == _Tone.success ? Icons.check_circle_outline : Icons.info_outline_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                fontSize: 12,
                height: 1.5,
                color: tone == _Tone.danger ? color : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Multimedia Package panel — the only "featured" surface in the app.
class _PackagePanel extends StatelessWidget {
  const _PackagePanel({
    required this.owned,
    this.included = false,
    required this.busy,
    required this.disabled,
    required this.onBuy,
    this.priceLabel,
  });

  final bool owned;
  final bool included;
  final bool busy;
  final bool disabled;
  final VoidCallback onBuy;

  /// What Play will charge, already formatted and localised.
  final String? priceLabel;

  @override
  Widget build(BuildContext context) {
    final Color accent = owned ? AppColors.accentSuccess : AppColors.accentPremium;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF171207),
        border: Border.all(color: accent.withValues(alpha: 0.6), width: 1),
        borderRadius: BorderRadius.circular(3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.accentPremium.withValues(alpha: 0.10),
            blurRadius: 22,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 3,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  accent.withValues(alpha: 0.95),
                  accent.withValues(alpha: 0.25),
                ],
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(3)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Row(
              children: <Widget>[
                Icon(Icons.workspace_premium_outlined, color: accent, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr('store.package_title'),
                    style: AppTypography.label.copyWith(fontSize: 11, color: accent),
                  ),
                ),
                if (owned)
                  StatusPill(
                    included
                        ? context.tr('store.included')
                        : context.tr('store.owned'),
                    color: AppColors.accentSuccess,
                    filled: true,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _Perk(context.tr('store.perk_choices')),
                _Perk(context.tr('store.perk_boosts')),
                _Perk(context.tr('store.perk_rest')),
                _Perk(context.tr('store.perk_casefile')),
                _Perk(context.tr('store.perk_samples')),
                const SizedBox(height: 12),
                // Owned: OWNED, and untappable. There is no path from here to
                // a second charge — not a greyed BUY the player can still press,
                // and not a price they can read as an offer.
                ConsoleButton(
                  label: owned
                      ? (included
                          ? context.tr('store.included')
                          : context.tr('store.owned'))
                      : context.tr('store.unlock_permanently'),
                  icon: owned ? Icons.check_rounded : Icons.lock_open_rounded,
                  busy: busy,
                  height: 50,
                  danger: false,
                  settled: owned,
                  premium: !owned,
                  onPressed: owned || disabled ? null : onBuy,
                ),
                if (owned) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    included
                        ? context.tr('store.included_everyone')
                        : context.tr('store.already_owned_note'),
                    style: AppTypography.bodySmall.copyWith(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.accentSuccess.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Perk extends StatelessWidget {
  const _Perk(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accentPremium,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodySmall.copyWith(
                fontSize: 12.5,
                height: 1.5,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One coin pack row.
///
/// The tag sits with the headline instead of taking its own column: three
/// columns in a 390 dp sheet squeezed the blurb into "Unlock / every /
/// premium / choice / across / a full / episode." over six lines.
class _CoinPackCard extends StatelessWidget {
  const _CoinPackCard({
    required this.pack,
    required this.busy,
    required this.disabled,
    required this.onBuy,
    this.priceLabel,
  });

  final CoinPack pack;
  final bool busy;
  final bool disabled;
  final VoidCallback onBuy;

  /// What Play will charge, already formatted and localised.
  final String? priceLabel;

  @override
  Widget build(BuildContext context) {
    final bool featured = pack.sku == StoreSkus.coins500;
    final Color accent =
        featured ? AppColors.accentPremium : AppColors.divider;
    return Container(
      decoration: BoxDecoration(
        color: featured
            ? const Color(0xFF201A0E)
            : AppColors.surfaceCard.withValues(alpha: 0.6),
        border: Border.all(
          color: featured ? accent.withValues(alpha: 0.55) : accent,
          width: featured ? 1 : 0.7,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        context.l10n.tf(
                          'store.coins_count',
                          <String, Object?>{'n': pack.coins},
                        ),
                        style: AppTypography.label.copyWith(
                          fontSize: 12.5,
                          color: AppColors.accentPremium,
                          letterSpacing: 1.1,
                        ),
                      ),
                      // The featured pack's tag rides on the ribbon above
                      // the card instead of an inline pill.
                      if (pack.tag.isNotEmpty && !featured)
                        StatusPill(
                          context.tr('sku.${pack.sku}.tag'),
                          color: AppColors.textMuted,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    context.tr('sku.${pack.sku}.blurb'),
                    style: AppTypography.bodySmall.copyWith(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 92,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ConsoleButton(
                // Play's own formatted, tax-inclusive price when the rail has
                // served one; plain BUY while the catalogue is still loading.
                label: (priceLabel?.isNotEmpty ?? false)
                    ? priceLabel!
                    : context.tr('store.buy'),
                busy: busy,
                height: 46,
                premium: true,
                onPressed: disabled ? null : onBuy,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The featured pack's ribbon: filled amber with dark ink, sitting on
/// the card's top edge so MOST POPULAR reads before anything else does.
class _PopularRibbon extends StatelessWidget {
  const _PopularRibbon(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.accentPremium,
        borderRadius: BorderRadius.circular(3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label.toUpperCase(),
        style: AppTypography.labelDim.copyWith(
          fontSize: 8.5,
          letterSpacing: 1.4,
          color: const Color(0xFF241A02),
        ),
      ),
    );
  }
}

/// Shown while the payment window is open: tells the player what is happening
/// instead of leaving a dead button.
class _PaymentProgress extends StatelessWidget {
  const _PaymentProgress({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.accentPremium.withValues(alpha: 0.07),
        border: Border.all(
            color: AppColors.accentPremium.withValues(alpha: 0.4), width: 0.7),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              valueColor:
                  AlwaysStoppedAnimation<Color>(AppColors.accentPremium),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              status.isEmpty ? context.tr('store.status_opening') : status,
              style: AppTypography.labelDim.copyWith(
                fontSize: 8,
                color: AppColors.accentPremium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Terminal-style outcome panel: what happened and where it landed.
/// Shown when this APK was not installed by Google Play.
///
/// Play refuses the product catalogue to any install it did not deliver, so the
/// payment sheet says "no items found" — which is Play behaving correctly, not a
/// bug in the shop. The only useful thing to do is name the cause and the fix.
class _SideloadNotice extends StatelessWidget {
  const _SideloadNotice({this.installer, this.catalogueError});

  /// The installer package Android reported, null when there is none.
  final String? installer;

  /// Play's own complaint about the catalogue, when there was one.
  final String? catalogueError;

  @override
  Widget build(BuildContext context) {
    final bool playInstalled =
        installer == 'com.android.vending' || installer == null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentPremium.withValues(alpha: 0.07),
        border: Border.all(
          color: AppColors.accentPremium.withValues(alpha: 0.45),
          width: 0.7,
        ),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: AppColors.accentPremium,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('store.not_from_play'),
                  style: AppTypography.label.copyWith(
                    fontSize: 9,
                    color: AppColors.accentPremium,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            playInstalled
                // No installer at all is also the shape of a Play *internal app
                // sharing* install, so the wording must not accuse the copy of
                // being pirated. It states the consequence.
                ? context.tr('store.not_from_play_body')
                : context.tr('store.sideload_body'),
            style: AppTypography.bodySmall.copyWith(
              fontSize: 11,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (catalogueError != null && catalogueError!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            SelectableText(
              context.l10n.tf(
                'store.play_said',
                <String, Object?>{'error': catalogueError!},
              ),
              style: AppTypography.labelDim.copyWith(
                fontSize: 8.5,
                height: 1.5,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PurchaseResult extends StatelessWidget {
  const _PurchaseResult({
    required this.phase,
    required this.message,
    required this.isError,
    required this.storeLabel,
    this.diagnostic,
  });

  final _Phase phase;
  final String message;
  final bool isError;
  final String storeLabel;

  /// Developer-facing detail under the message. Only rendered when there is an
  /// error to explain.
  final String? diagnostic;

  @override
  Widget build(BuildContext context) {
    final bool success = phase == _Phase.done && !isError;
    final bool pending = phase == _Phase.pending;
    final bool cancelled = phase == _Phase.idle && !isError;
    final Color color = success
        ? AppColors.accentSuccess
        : pending
            // Waiting is neither good news nor bad news; crimson would tell the
            // player something went wrong when Play simply has not finished.
            ? AppColors.accentPremium
            : (isError ? AppColors.accentCrimson : AppColors.textSecondary);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.7),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                success
                    ? Icons.check_circle_outline
                    : cancelled
                        ? Icons.remove_circle_outline
                        : isError
                            ? Icons.error_outline_rounded
                            : Icons.hourglass_empty_rounded,
                size: 14,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  success
                      ? context.tr('store.status_saved_relay')
                      : cancelled
                          ? context.tr('store.status_cancelled')
                          : pending
                              ? context.tr('store.status_processing')
                              : isError
                                  ? context.tr('store.status_not_saved')
                                  : context.tr('store.status_awaiting'),
                  style: AppTypography.label.copyWith(fontSize: 9, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Selectable, because the useful part of a billing error is often a
          // code the player needs to send on, and Text alone cannot be copied.
          SelectableText(
            message,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 11.5,
              height: 1.55,
              color: success ? AppColors.textPrimary : color,
            ),
          ),
          if (success) ...<Widget>[
            const SizedBox(height: 8),
            Container(height: 1, color: color.withValues(alpha: 0.25)),
            const SizedBox(height: 8),
            Text(
              'CLOUD FIRESTORE • PLAYERS/{UID} • VIA $storeLabel'.toUpperCase(),
              style: AppTypography.labelDim.copyWith(fontSize: 7, color: color),
            ),
          ],
          // The exact reason, on the one screen whose whole problem was that
          // nobody could say why a payment produced nothing. Selectable so it
          // can be pasted into a bug report from a phone.
          if (isError && (diagnostic?.trim().isNotEmpty ?? false)) ...<Widget>[
            const SizedBox(height: 10),
            Container(height: 1, color: color.withValues(alpha: 0.2)),
            const SizedBox(height: 8),
            SelectableText(
              'WHY: ${diagnostic!.trim()}',
              style: AppTypography.labelDim.copyWith(
                fontSize: 8.5,
                height: 1.5,
                color: color.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
