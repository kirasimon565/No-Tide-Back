import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/store_skus.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/game_store.dart';
import '../../services/play_billing.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';

/// The Store app (round 13): the player's coin balance, the Multimedia
/// Package and the coin packs — moved out of the profile modal into its
/// own home-screen app.
///
/// Purchases run through the same rail as the store sheet
/// (`economyProvider.purchase`), with Play's real localised prices loaded
/// the same way. No coins are ever invented by this screen.
class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key});

  @override
  ConsumerState<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends ConsumerState<StoreScreen> {
  String? _busySku;
  bool _catalogueChecked = false;
  Map<String, PlayProduct> _prices = const <String, PlayProduct>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrices());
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
      _say('You already own the Multimedia Package. Nothing was charged.');
      return;
    }
    final EconomyNotifier notifier = ref.read(economyProvider.notifier);
    if (!ref.read(economyProvider).isSignedIn) {
      _say('Sign in with Google first — coins and the package are stored '
          'on your uid so they survive a reinstall.');
      return;
    }

    setState(() => _busySku = sku);
    final PurchaseResult result = await notifier.purchase(sku);
    if (!mounted) return;
    setState(() => _busySku = null);

    if (result.pending) {
      _say('Payment is pending — it will settle by itself. '
          'Nothing was granted yet.');
      return;
    }
    if (result.cancelled) {
      _say('Purchase cancelled. Nothing was charged.');
      return;
    }
    if (result.success) {
      _say(!result.cloudSynced
          ? (result.message ??
              'Payment cleared, but the cloud save failed. '
                  'Reopen the store to sync it.')
          : result.simulated
              ? 'Sandbox purchase applied (no live billing rail in this build).'
              : 'Payment confirmed — coins and entitlements are on your account.');
      await notifier.refresh();
      return;
    }
    _say(result.message ?? 'Purchase failed. Try again.');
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
                        const Padding(
                          padding: EdgeInsets.fromLTRB(24, 10, 24, 4),
                          child: Text(
                            'Store',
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
                                const _CardLabel('COIN BALANCE'),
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
                                const Text(
                                  'coins',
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
                                const _CardLabel('MULTIMEDIA PACKAGE'),
                                const SizedBox(height: 8),
                                const Text(
                                  'Every premium choice and multimedia scene '
                                  'in the season, unlocked on this account.',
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
                                        'Owned',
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
                                  const Text(
                                    'Included',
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
                                    label: _prices[StoreSkus.multimediaPack]?.price ?? 'Buy',
                                    onPressed: () => _buy(StoreSkus.multimediaPack),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Text(
                            'COIN PACKS',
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
                                          pack.title,
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFFFFFFF),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${pack.coins} coins · ${pack.tag}',
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 13,
                                            color: Color(0xFF8E8E93),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          pack.blurb,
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
                                    label: _prices[pack.sku]?.price ?? 'Buy',
                                    onPressed: () => _buy(pack.sku),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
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
