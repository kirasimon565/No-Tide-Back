import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

/// The OS dock: a floating frosted-glass bar (spec §1, revised).
///
/// Structure, exactly as specced:
/// * **Position** — floats above the wallpaper with a 20px margin on the
///   sides and the bottom; it never touches a screen edge.
/// * **Shape** — a 30px-radius rounded rectangle, 80px tall.
/// * **Glass** — `ClipRRect` (r30) wrapping a `BackdropFilter`
///   (`ImageFilter.blur(sigmaX: 20, sigmaY: 20)`) over a translucent white
///   container (~10% white: a 14%→7% top-light gradient, so the bar reads
///   as lit glass rather than a flat slab over dark wallpapers), finished
///   with a hairline white border and a soft shadow so it lifts off the
///   wallpaper instead of sitting in it.
/// * **Icons** — Home (house outline) and Back (left chevron): white,
///   1px stroke, 24px, centered as a group. No labels.
///
/// Taps answer with `closeThud()` — the medium impact — before the
/// caller's navigation runs.
class PhoneDock extends ConsumerWidget {
  const PhoneDock({
    required this.onHome,
    required this.onBack,
    super.key,
  });

  final VoidCallback onHome;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void tap(VoidCallback action) {
      unawaited(ref.read(hapticsServiceProvider).closeThud());
      action();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: SizedBox(
        height: 80,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // ~10% white overall, brighter at the top so the glass
                    // catches light like a real frosted pane.
                    colors: <Color>[Color(0x24FFFFFF), Color(0x12FFFFFF)],
                  ),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.20),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    _DockButton(
                      buttonKey: const Key('phone-dock-home'),
                      label: 'Home',
                      glyph: const PhoneDockGlyph(
                          home: true, color: Color(0xFFFFFFFF)),
                      onTap: () => tap(onHome),
                    ),
                    const SizedBox(width: 64),
                    _DockButton(
                      buttonKey: const Key('phone-dock-back'),
                      label: 'Back',
                      glyph: const PhoneDockGlyph(
                          home: false, color: Color(0xFFFFFFFF)),
                      onTap: () => tap(onBack),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.buttonKey,
    required this.label,
    required this.glyph,
    required this.onTap,
  });

  final Key buttonKey;
  final String label;
  final Widget glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: buttonKey,
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
          child: glyph,
        ),
      ),
    );
  }
}

/// One dock glyph: a house outline or a left chevron, drawn with a 1px
/// stroke at 24px (spec §1). [color] is a public field so a test can prove
/// what the dock is painting.
class PhoneDockGlyph extends StatelessWidget {
  const PhoneDockGlyph({required this.home, required this.color, super.key});

  /// True for the house, false for the chevron.
  final bool home;

  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(24, 24),
      painter: _DockGlyphPainter(home: home, color: color),
    );
  }
}

class _DockGlyphPainter extends CustomPainter {
  const _DockGlyphPainter({required this.home, required this.color});

  final bool home;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path();
    if (home) {
      // Roof, walls, door — one outlined house on a 24px canvas.
      path.moveTo(12, 4);
      path.lineTo(4, 11.5);
      path.moveTo(20, 11.5);
      path.lineTo(12, 4);
      path.moveTo(6.2, 9.6);
      path.lineTo(6.2, 20);
      path.lineTo(17.8, 20);
      path.lineTo(17.8, 9.6);
      path.moveTo(10, 20);
      path.lineTo(10, 14.6);
      path.lineTo(14, 14.6);
      path.lineTo(14, 20);
    } else {
      path.moveTo(14.5, 5);
      path.lineTo(8, 12);
      path.lineTo(14.5, 19);
    }
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_DockGlyphPainter old) =>
      old.home != home || old.color != color;
}
