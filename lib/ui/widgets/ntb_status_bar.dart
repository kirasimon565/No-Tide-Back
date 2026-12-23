import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import 'common_widgets.dart';

/// The fake native status bar (Episode 2 Phone OS, spec §1).
///
/// Left: back. Centre-left: the *story* clock from `@environment` (never the
/// device clock — the island runs on its own night). Right: signal bars,
/// battery (100% draining 1% per 4 real minutes, see `PhoneOsNotifier`) and
/// the coin pill, which stays because it is the only way to the store.
///
/// When the relay drops — jammer/lockdown readout, `signalStrength <= 1`, or
/// a hallucination — the bars fall to one, "NO SERVICE" replaces them, and
/// the whole readout turns muted red.
///
/// This replaced the earlier bar deliberately: that one hid the battery and
/// signal on purpose ("a second, wrong device"), which was right for the
/// floating-phone composition and wrong for a full-screen OS. Now the phone
/// *is* the screen, so its hardware is the fiction's hardware.
class NtbStatusBar extends ConsumerWidget {
  const NtbStatusBar({
    required this.game,
    required this.coins,
    required this.onStore,
    required this.onClose,
    this.subtitle,
    super.key,
  });

  final GameScreenState game;
  final int coins;

  /// Retained for callers that used it for chat presence; the chat header now
  /// draws presence itself, so this only renders when a caller still passes
  /// one (a small second line under the clock).
  final String? subtitle;

  final VoidCallback onStore;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int battery = ref.watch(phoneOsProvider.select((PhoneOsState s) => s.batteryLevel));
    final bool lost = game.signalLost;
    final Color ink = lost ? const Color(0xFFC65B57) : AppColors.textPrimary;
    final int bars = lost ? 1 : game.signalStrength.clamp(0, 4).toInt();

    return GlassChrome(
      tint: const Color(0xFF0B1116),
      opacity: 0.55,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
        child: Row(
          children: <Widget>[
            InkResponse(
              onTap: onClose,
              radius: 22,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 15,
                  color: ink.withValues(alpha: 0.85),
                ),
              ),
            ),
            const SizedBox(width: 4),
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
                        color: ink,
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
                        color: ink.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ),
            ),
            _SignalReadout(bars: bars, lost: lost, ink: ink),
            const SizedBox(width: 10),
            _BatteryReadout(level: battery, ink: ink),
            const SizedBox(width: 10),
            _CoinsPill(coins: coins, onTap: onStore),
          ],
        ),
      ),
    );
  }
}

class _SignalReadout extends StatelessWidget {
  const _SignalReadout({required this.bars, required this.lost, required this.ink});

  final int bars;
  final bool lost;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    if (lost) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SignalBars(bars: 1, color: ink),
          const SizedBox(width: 5),
          Text(
            'NO SERVICE',
            style: AppTypography.scriptCaption.copyWith(fontSize: 12, color: ink),
          ),
        ],
      );
    }
    return _SignalBars(bars: bars, color: ink);
  }
}

/// Four ascending bars; [bars] are lit.
class _SignalBars extends StatelessWidget {
  const _SignalBars({required this.bars, required this.color});

  final int bars;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(18, 12),
      painter: _SignalBarsPainter(bars: bars, color: color),
    );
  }
}

class _SignalBarsPainter extends CustomPainter {
  const _SignalBarsPainter({required this.bars, required this.color});

  final int bars;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double step = size.width / 4;
    for (int i = 0; i < 4; i++) {
      final double h = 3 + i * 3;
      final Paint paint = Paint()
        ..color = i < bars ? color : color.withValues(alpha: 0.28)
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(i * step, size.height - h, step - 2, h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalBarsPainter old) => old.bars != bars || old.color != color;
}

class _BatteryReadout extends StatelessWidget {
  const _BatteryReadout({required this.level, required this.ink});

  final int level;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '$level%',
          style: AppTypography.scriptCaption.copyWith(fontSize: 13, color: ink),
        ),
        const SizedBox(width: 5),
        CustomPaint(
          size: const Size(24, 12),
          painter: _BatteryPainter(level: level, ink: ink),
        ),
      ],
    );
  }
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({required this.level, required this.ink});

  final int level;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect body = Rect.fromLTWH(0, 1, size.width - 4, size.height - 2);
    final Paint outline = Paint()
      ..color = ink.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(3)),
      outline,
    );
    final double fillWidth = (body.width - 2) * (level.clamp(0, 100) / 100);
    if (fillWidth > 0) {
      final Color fill = level <= 20 ? const Color(0xFFE5484D) : ink;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(1, 2, fillWidth, body.height - 2),
          const Radius.circular(2),
        ),
        Paint()..color = fill,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(size.width - 3, size.height / 2 - 2, 2, 4),
      Paint()..color = ink.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(_BatteryPainter old) => old.level != level || old.ink != ink;
}

/// One icon for the economy.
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
