import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';

/// The fake native status bar (master spec §1) — a real phone's bar, not a
/// game HUD.
///
/// Fixed at the top, 44px tall including the safe-area inset, fully
/// transparent so it blends with whatever is behind it (wallpaper on Home,
/// the app canvas elsewhere). Left: the *story* clock from `@environment`
/// in 12px monospace white. Right: four signal bars (heights 4/6/8/10,
/// white; when the relay drops — jammer/lockdown readout, `signalStrength`
/// at 1, or a hallucination — the top two fall to dark grey #4A4A4A) and a
/// hollow battery outline (16×8, 1px white stroke, nub on the right) whose
/// fill drains 1% per 4 real minutes and turns red #FF3B30 below 20%.
///
/// The time is set in Roboto bold — a native sans, not the mono the
/// game HUD used. There is deliberately nothing else here: no back arrow (edge-swipe and
/// the dock own navigation), no coin pill (the economy lives on Home and
/// in the store sheet), no episode text. It replaced the Episode 2 draft
/// bar, which carried all three — a second, wrong device.
class NtbStatusBar extends ConsumerWidget {
  const NtbStatusBar({
    required this.game,
    super.key,
  });

  final GameScreenState game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int battery = ref.watch(
      phoneOsProvider.select((PhoneOsState s) => s.batteryLevel),
    );
    final bool lost = game.signalLost;
    final int litBars = lost ? 2 : game.signalStrength.clamp(1, 4).toInt();

    // 44px including the safe-area inset (spec §1): the inset is paid out
    // of the 44, never added to it, with a floor so the icons stay sane
    // under a tall notch.
    final double topInset = MediaQuery.of(context).viewPadding.top;
    final double contentHeight = math.max(22.0, 44.0 - topInset);

    return Container(
      height: topInset + contentHeight,
      padding: EdgeInsets.only(top: topInset, left: 16, right: 14),
      color: Colors.transparent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            game.environmentTime,
            maxLines: 1,
            style: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Color(0xFFFFFFFF),
            ),
          ),
          const Spacer(),
          _SignalBars(litBars: litBars),
          const SizedBox(width: 8),
          _BatteryReadout(level: battery),
        ],
      ),
    );
  }
}

/// Four ascending bars (heights 4/6/8/10); [litBars] are white, the rest
/// dark grey — the dropped-signal state of spec §1.
class _SignalBars extends StatelessWidget {
  const _SignalBars({required this.litBars});

  final int litBars;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(17, 10),
      painter: _SignalBarsPainter(litBars: litBars),
    );
  }
}

class _SignalBarsPainter extends CustomPainter {
  const _SignalBarsPainter({required this.litBars});

  final int litBars;

  static const List<double> _heights = <double>[4, 6, 8, 10];
  static const Color _lit = Color(0xFFFFFFFF);
  static const Color _unlit = Color(0xFF4A4A4A);

  @override
  void paint(Canvas canvas, Size size) {
    const double barWidth = 2.8;
    const double gap = 1.8;
    for (int i = 0; i < 4; i++) {
      final double h = _heights[i];
      final Rect rect = Rect.fromLTWH(
        i * (barWidth + gap),
        size.height - h,
        barWidth,
        h,
      );
      final Paint paint = Paint()
        ..color = i < litBars ? _lit : _unlit
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(0.8)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalBarsPainter old) => old.litBars != litBars;
}

/// The hollow battery: 16×8 outline, 1px white stroke, nub on the right,
/// fill proportional to [level], red below 20% (spec §1).
class _BatteryReadout extends StatelessWidget {
  const _BatteryReadout({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(19, 10),
      painter: _BatteryPainter(level: level),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({required this.level});

  final int level;

  static const Color _ink = Color(0xFFFFFFFF);
  static const Color _low = Color(0xFFFF3B30);

  @override
  void paint(Canvas canvas, Size size) {
    final Rect body = Rect.fromLTWH(0, 1, 16, 8);
    final Paint outline = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(2)),
      outline,
    );
    // The nub.
    canvas.drawRect(
      Rect.fromLTWH(16.6, 3.8, 1.6, 4.4),
      Paint()..color = _ink,
    );
    final double fraction = (level.clamp(0, 100) / 100).toDouble();
    if (fraction > 0) {
      final double fillWidth = 12.6 * fraction;
      final Paint fill = Paint()
        ..color = level < 20 ? _low : _ink;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(1.7, 2.7, fillWidth, 4.6),
          const Radius.circular(1.2),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_BatteryPainter old) => old.level != level;
}
