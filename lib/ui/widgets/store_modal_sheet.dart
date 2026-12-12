import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../services/game_store.dart';
import '../../services/play_billing.dart';
import '../../services/play_verifier.dart';
import 'common_widgets.dart';

/// Screen 8 — the relay store.
///
/// Opened from the coins pill, from a locked choice without enough coins, or from the
/// hacking tool's auto-decrypt.
///
/// Purchase pipeline:
///   1. `GameStore.buy(sku)` opens Google Play's own purchase sheet, directly.
///      It returns only once that window is closed.
///   2. On success the entitlement is written to `players/{uid}` in Firestore
///      by `EconomyNotifier.purchase` → `applyPurchase` → `grantCoins` /
///      `grantMultimediaPackage`, which are transactional and idempotent on the
///      order id.
///   3. The panel then reports *where* the entitlement landed, so the player is
///      never left guessing whether it "saved".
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
  }

  /// Ask Play whether a previous payment is still clearing.
  ///
  /// A player who paid, saw nothing unlock and reopened the store needs an
  /// answer that is not "0 coins". This runs on every open because the state
  /// changes on Play's side, not the app's, and there is no callback for it.
  /// Every line the purchase path recorded, selectable, with a copy button.
  ///
  /// Kept out of the way on purpose: it is not an apology, it is a recording.
  void _showTrace(GameStore store) {
    final String text = store.purchaseTrace.join('\n');
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: Text(
          'What Play said',
          style: AppTypography.scriptHeading.copyWith(fontSize: 20),
        ),
        content: SingleChildScrollView(
          child: SelectableText(
            text.isEmpty ? '(nothing recorded yet)' : text,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 11,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.of(context).pop();
            },
            child: const Text('COPY'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }

  Future<void> _checkPendingOrders() async {
    final GameStore store = ref.read(gameStoreProvider);
    try {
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
          _message = 'A previous purchase was confirmed by Google Play and has '
              'been added to your account.';
        });
        return;
      }
      if (!pending) return;
      final Set<String> skus = store.pendingSkus;
      final String names = skus.isEmpty
          ? 'A payment'
          : skus.map((String sku) => StoreSkus.displayName(sku)).join(', ');
      setState(() {
        _phase = _Phase.idle;
        _messageIsError = false;
        _message = '$names is still being confirmed by Google Play. Nothing was '
            'lost and nothing more will be charged — it is added automatically '
            'once the payment clears, usually within minutes. Reopen this store '
            'to check again.';
      });
    } catch (error) {
      debugPrint('StoreModalSheet._checkPendingOrders: $error');
    }
  }

  /// False when this build has no licensing key, which means a receipt could
  /// not be verified and a purchase must not be offered. One predicate for the
  /// notice and for every buy button, so they can never disagree.
  bool get _canVerifyReceipts => PlayVerifier.isConfigured;

  Future<void> _loadPrices() async {
    final GameStore store = ref.read(gameStoreProvider);
    try {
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

  Future<void> _buy(String sku) async {
    if (_busySku != null) return;
    // Last line of defence. The button is disabled and reads OWNED, but a stored
    // tap, a rebuilt sheet with a stale state, or a future caller must not be
    // able to charge for something the account already owns.
    if (sku == StoreSkus.multimediaPack &&
        ref.read(economyProvider).multimediaUnlocked) {
      setState(() {
        _phase = _Phase.done;
        _messageIsError = false;
        _diagnostic = null;
        _message = 'You already own the Multimedia Package. Nothing was charged.';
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
        _message = 'Sign in with Google first — coins and the package are stored '
            'on your uid so they survive a reinstall.';
      });
      return;
    }

    setState(() {
      _busySku = sku;
      _phase = _Phase.opening;
      _message = null;
      _diagnostic = null;
      _status = 'OPENING STORE CHECKOUT...';
    });

    final PurchaseResult result = await notifier.purchase(sku);

    // Whatever happened — success, cancel, failure, or a widget that was
    // unmounted while the player was paying — the busy flag must clear, or every
    // BUY button stays disabled until the app restarts.
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _phase = result.cloudSynced ? _Phase.done : _Phase.failed;
        _status = result.cloudSynced ? 'SAVED TO YOUR RELAY' : 'GRANTED LOCALLY';
        _messageIsError = !result.cloudSynced;
        _diagnostic = result.diagnostic;
        _message = !result.cloudSynced
            // Payment cleared, cloud write did not. Say exactly that.
            ? (result.message ??
                'Payment cleared, but the cloud save failed. Use RESTORE to sync it.')
            : result.simulated
                ? 'Sandbox purchase applied (no live billing rail in this build).'
                : 'Payment confirmed — coins and entitlements are on players/{uid}.';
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
        _message = 'Payment window closed — nothing was charged.';
      } else if (result.pending) {
        // Not an error, and not a reason to try again. Play will hand the
        // purchase back through `redelivered` once the money clears, and the
        // listener above this sheet puts it on screen then.
        _phase = _Phase.pending;
        _messageIsError = false;
        _message = result.message ??
            'Google Play is still processing this payment.';
      } else {
        _phase = _Phase.failed;
        _messageIsError = true;
        _message = result.message ?? 'The payment did not complete.';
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
              if (!store.storeType.isPlayInstall &&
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
                          'the relay store',
                          style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Spend once.\nKeep it forever.',
                          style: AppTypography.scriptHeading.copyWith(
                            fontSize: 26,
                            height: 1.18,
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
              const SizedBox(height: 14),
              _BalanceStrip(
                coins: economy.coins,
                signedIn: signedIn,
                syncing: economy.isSyncing,
              ),
              if (!signedIn) ...<Widget>[
                const SizedBox(height: 10),
                const _Notice(
                  tone: _Tone.danger,
                  text: 'Not signed in. Coins and the package are stored on your Google '
                      'uid so they survive a reinstall — go back to the title screen and sign in '
                      'there first.',
                ),
              ],
              if (_catalogueChecked && _prices.isEmpty) ...<Widget>[
                const SizedBox(height: 12),
                // True while the Play Console listing is still in review, and
                // true on any non-Play build. Either way the honest thing is to
                // say it before the player taps a button that cannot work,
                // rather than after a payment window fails to open.
                const _Notice(
                  tone: _Tone.danger,
                  text: 'This build has no products on Google Play yet, so nothing '
                      'can be bought. The game is fully playable without them: the '
                      'Multimedia Package is not needed to finish the episode.',
                ),
              ],
              // Products are listed but this build cannot verify a receipt.
              // Showing the prices and letting a payment through would take
              // money for something the app must refuse to grant, so it is said
              // plainly and the buy buttons are disabled below.
              if (_catalogueChecked && _prices.isNotEmpty && !PlayVerifier.isConfigured)
                const SizedBox(height: 12),
              if (_catalogueChecked && _prices.isNotEmpty && !PlayVerifier.isConfigured)
                const _Notice(
                  tone: _Tone.danger,
                  text: 'This build cannot confirm a purchase yet, so the store is '
                      'closed. Nothing will be charged. Please update the game when '
                      'a fixed version is available.',
                ),
              if (widget.missingCoins != null) ...<Widget>[
                const SizedBox(height: 12),
                _Notice(
                  tone: _Tone.danger,
                  text: 'This choice needs ${widget.missingCoins} more coins. Owning the '
                      'Multimedia Package makes every premium choice free instead.',
                ),
              ],
              const SizedBox(height: 20),

              // --------------------------------------------- featured package
              _PackagePanel(
                owned: economy.multimediaUnlocked,
                busy: _busySku == StoreSkus.multimediaPack,
                disabled: _busySku != null || !signedIn || !_canVerifyReceipts,
                onBuy: () => _buy(StoreSkus.multimediaPack),
                priceLabel: _prices[StoreSkus.multimediaPack]?.price,
              ),
              const SizedBox(height: 24),

              RuleLabel('COIN PACKS'),
              ...StoreSkus.coinPacks.map(
                (CoinPack pack) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CoinPackCard(
                    pack: pack,
                    busy: _busySku == pack.sku,
                    disabled: _busySku != null || !signedIn || !_canVerifyReceipts,
                    onBuy: () => _buy(pack.sku),
                    priceLabel: _prices[pack.sku]?.price,
                  ),
                ),
              ),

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

              // The evidence, on the screen where the failure happened. There is
              // no computer and no log viewer in the loop — this is the only way
              // the exact Play response reaches someone who can act on it.
              if (store.purchaseTrace.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TextButton(
                    onPressed: () => _showTrace(store),
                    child: Text(
                      'WHAT PLAY SAID',
                      style: AppTypography.label.copyWith(
                        fontSize: 9,
                        letterSpacing: 1.4,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ),

              const SizedBox(height: 10),
              ConsoleButton(
                label: 'Restore purchases',
                icon: Icons.restore_rounded,
                height: 46,
                onPressed: () async {
                  final bool ok =
                      await ref.read(economyProvider.notifier).restore();
                  if (!mounted) return;
                  setState(() {
                    _messageIsError = !ok;
                    _phase = ok ? _Phase.done : _Phase.failed;
                    _message = ok
                        ? 'Entitlements restored from your account.'
                        : 'Nothing to restore on this account yet. Purchases '
                            'are tied to the store account you bought them with.';
                  });
                },
              ),

              if (kDebugMode) ...<Widget>[
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextButton(
                        onPressed: () => ref
                            .read(economyProvider.notifier)
                            .devGrant(StoreSkus.multimediaPack),
                        child: Text(
                          'DEV: GRANT PACK',
                          style: AppTypography.labelDim.copyWith(fontSize: 9),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () =>
                            ref.read(economyProvider.notifier).devGrant(StoreSkus.coins500),
                        child: Text(
                          'DEV: +500 COINS',
                          style: AppTypography.labelDim.copyWith(fontSize: 8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 18),
              Container(height: 1, color: AppColors.divider.withValues(alpha: 0.7)),
              const SizedBox(height: 14),
              Text(
                economy.isSignedIn
                    ? 'Your coins live on your Google account, so they follow you '
                        'to any device.'
                    : 'Not signed in — coins stay on this phone only.',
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
              if (kDebugMode || !store.hasConfiguredRail)
                Text(
                  'RAIL: ${store.storeType.label.toUpperCase()}'
                  ' · ${store.storeType == StoreType.googlePlay ? 'VERIFIED BY' : 'KEY'}: '
                  '${store.railDescription}'
                  ' · MODE: ${kReleaseMode ? 'RELEASE' : 'DEBUG'}',
                  style: AppTypography.labelDim.copyWith(
                    fontSize: 8,
                    height: 1.6,
                    color: store.hasConfiguredRail
                        ? AppColors.textMuted
                        : AppColors.accentPremium,
                  ),
                ),
              if (!store.hasConfiguredRail) ...<Widget>[
                const SizedBox(height: 6),
                const _Notice(
                  tone: _Tone.danger,
                  text: 'No payment method is configured for this store build. '
                      'Install from Google Play, the Galaxy Store or the Amazon '
                      'Appstore to buy coins.',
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
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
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
            'coins',
            style: AppTypography.scriptCaption.copyWith(fontSize: 14),
          ),
          const Spacer(),
          if (syncing) ...<Widget>[
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(strokeWidth: 1.4),
            ),
            const SizedBox(width: 8),
          ],
          StatusPill(
            signedIn ? 'CLOUD LINKED' : 'OFFLINE',
            color: signedIn ? AppColors.accentTide : AppColors.accentPremium,
            icon: signedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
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
      _Tone.info => AppColors.accentTide,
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
    required this.busy,
    required this.disabled,
    required this.onBuy,
    this.priceLabel,
  });

  final bool owned;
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
        color: AppColors.surfaceCard,
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 0.9),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(height: 2, color: accent.withValues(alpha: 0.8)),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 4),
            child: Row(
              children: <Widget>[
                Icon(Icons.workspace_premium_outlined, color: accent, size: 17),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'THE MULTIMEDIA PACKAGE',
                    style: AppTypography.label.copyWith(fontSize: 10, color: accent),
                  ),
                ),
                if (owned)
                  StatusPill('OWNED', color: AppColors.accentSuccess, filled: true),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 6, 15, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const _Perk('Every premium dialogue choice, in every episode, free.'),
                const _Perk('Unlimited auto-decrypt boosts in the Hacking Tool.'),
                const _Perk('The rest of every Multimedia Package part: 3 more '
                    'file notes and 5 private DMs per part, 32 finds in all.'),
                const _Perk('The first two finds of every part are free, so you '
                    'can read one before you decide.'),
                const SizedBox(height: 12),
                // Owned: OWNED, and untappable. There is no path from here to
                // a second charge — not a greyed BUY the player can still press,
                // and not a price they can read as an offer.
                ConsoleButton(
                  label: owned ? 'OWNED' : 'Unlock permanently',
                  icon: owned ? Icons.check_rounded : Icons.lock_open_rounded,
                  busy: busy,
                  height: 50,
                  danger: false,
                  settled: owned,
                  onPressed: owned || disabled ? null : onBuy,
                ),
                if (owned) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    'This package is already on your account. Nothing more to buy.',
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
      padding: const EdgeInsets.only(bottom: 8),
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
    final bool featured = pack.tag == 'MOST POPULAR';
    final Color accent = featured ? AppColors.accentTide : AppColors.divider;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCard.withValues(alpha: featured ? 1 : 0.6),
        border: Border.all(
          color: featured ? accent.withValues(alpha: 0.6) : accent,
          width: featured ? 0.9 : 0.7,
        ),
        borderRadius: BorderRadius.circular(2),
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
                        '${pack.coins} COINS',
                        style: AppTypography.label.copyWith(
                          fontSize: 12.5,
                          color: AppColors.accentPremium,
                          letterSpacing: 1.1,
                        ),
                      ),
                      if (pack.tag.isNotEmpty)
                        StatusPill(
                          pack.tag,
                          color: featured ? AppColors.accentTide : AppColors.textMuted,
                          filled: featured,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    pack.blurb,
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
            width: 84,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ConsoleButton(
                // Play's own formatted, tax-inclusive price when the rail has
                // served one; plain BUY while the catalogue is still loading.
                label: (priceLabel?.isNotEmpty ?? false) ? priceLabel! : 'BUY',
                busy: busy,
                height: 40,
                onPressed: disabled ? null : onBuy,
              ),
            ),
          ),
        ],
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
        color: AppColors.accentTide.withValues(alpha: 0.07),
        border: Border.all(color: AppColors.accentTide.withValues(alpha: 0.4), width: 0.7),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              status.isEmpty ? 'OPENING STORE CHECKOUT...' : status,
              style: AppTypography.labelDim.copyWith(
                fontSize: 8,
                color: AppColors.accentTide,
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
                  'THIS COPY WAS NOT INSTALLED BY GOOGLE PLAY',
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
                ? 'Google Play only sells in-app items to copies it installed '
                    'itself. If this came from a Play testing link, the purchase '
                    'will still fail here — install it from Play first.'
                : 'Google Play only sells in-app items to copies it installed '
                    'itself. Installing this APK directly is fine for reading '
                    'the story and testing the UI, but the store cannot charge '
                    'from it — Play answers "no items found".',
            style: AppTypography.bodySmall.copyWith(
              fontSize: 11,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (catalogueError != null && catalogueError!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            SelectableText(
              'PLAY SAID: ${catalogueError!}',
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
            ? AppColors.accentTide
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
                      ? 'SAVED TO YOUR RELAY'
                      : cancelled
                          ? 'CANCELLED'
                          : pending
                              ? 'PAYMENT STILL PROCESSING'
                              : isError
                              ? 'NOT SAVED TO THE CLOUD'
                              : 'AWAITING PAYMENT',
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
