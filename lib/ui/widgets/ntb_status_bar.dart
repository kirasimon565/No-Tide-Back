import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/game_state_provider.dart';
import 'common_widgets.dart';

/// The bar: back, the in-game clock, the coin balance.
///
/// Public, and used by every screen that has a back arrow, because it is the
/// game's status bar rather than the inbox's: the same clock in the same place
/// on the same glass, whichever screen the player is on. It is hidden with the
/// phone's own bars, so without it a player has no idea what time it is in the
/// story — and the environment clock is a story fact (`@environment` moves it).
///
/// It used to carry the location ("Home - Bedroom"), the network state and a
/// phone-shaped signal meter and battery. Three of those were the *simulated
/// phone's* hardware, and with the real system bar hidden they read as the
/// game drawing a second, wrong device. The location went too: it truncates to
/// "Home - Be..." at any real width, and every conversation already says where
/// the player is.
///
/// One piece of that readout is not decoration, so it is kept in a smaller
/// form: `@network response="TIMEOUT_504_JAMMER_ACTIVE"` drops the signal to 1
/// mid-scene, and the jammer is a story beat. When the relay is down the bar
/// says so; when it is up, there is nothing to say.
class NtbStatusBar extends StatelessWidget {
  const NtbStatusBar({
    required this.game,
    required this.coins,
    required this.onStore,
    required this.onClose,
    this.subtitle,
  });

  final GameScreenState game;
  final int coins;

  /// The screen's own one-line state, under the clock: "maya is typing",
  /// "archive", "missing". Optional, because the inbox has nothing to add and
  /// a conversation has someone to name.
  final String? subtitle;

  /// The coins pill opens the store: that is the only place the balance and
  /// the Multimedia Package can actually be changed.
  final VoidCallback onStore;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bool interfering = game.signalStrength <= 2;
    return GlassChrome(
      // The chrome used to sit on a solid slate header, where 92% slate was
      // invisible. Over the cliff it is a flat grey band across the top of a
      // cinematic screen, so the tint is thin enough for the fog to pass.
      tint: const Color(0xFF0B1116),
      opacity: 0.55,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
        child: Row(
          children: <Widget>[
            InkResponse(
              onTap: onClose,
              radius: 22,
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 15,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            // The clock takes whatever is left and scales down inside it: the
            // back button and the balance have fixed jobs on the row's two
            // edges. Expanded rather than Flexible on purpose — a Flexible with
            // a flex factor reserves its share of the free space even when the
            // text does not need it, which left the pill floating mid-header.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      game.environmentTime,
                      maxLines: 1,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 16,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            if (interfering) ...<Widget>[
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: StatusPill(
                    'relay down',
                    color: AppColors.accentCrimson,
                    filled: true,
                    icon: Icons.wifi_off_rounded,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            _CoinsPill(coins: coins, onTap: onStore),
          ],
        ),
      ),
    );
  }
}

/// One icon for the economy.
///
/// The bar used to carry two: a coin for the balance and a folder for the
/// pack. They opened the same sheet, so they are now a single pill — the
/// balance is a read-out inside it, not a second button.
class _CoinsPill extends StatelessWidget {
  const _CoinsPill({required this.coins, required this.onTap});

  final int coins;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: onTap,
      radius: 24,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.accentPremium.withValues(alpha: 0.10),
          border: Border.all(
            color: AppColors.accentPremium.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.toll_rounded,
              size: 14,
              color: AppColors.accentPremium.withValues(alpha: 0.95),
            ),
            const SizedBox(width: 5),
            Text(
              '$coins',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 14,
                color: AppColors.accentPremium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
