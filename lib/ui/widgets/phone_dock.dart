import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

/// The OS dock: a floating frosted-glass bar — 80px tall, 95% of the screen
/// wide, 30px corners, `BackdropFilter` blur 20 over `Color(0x20FFFFFF)`
/// (10% white) — holding exactly two white 1px-stroke glyphs at 24px: Home
/// (a house outline) and Back (a left chevron). No labels, no Material bar;
/// custom-built like the rest of the OS chrome.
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
    final double width = MediaQuery.sizeOf(context).width * 0.95;

    void tap(VoidCallback action) {
      unawaited(ref.read(hapticsServiceProvider).closeThud());
      action();
    }

    return Container(
      height: 92,
      alignment: Alignment.bottomCenter,
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        width: width,
        height: 80,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              color: const Color(0x20FFFFFF),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: <Widget>[
                  _DockButton(
                    buttonKey: const Key('phone-dock-home'),
                    label: 'Home',
                    glyph: const PhoneDockGlyph(
                        home: true, color: Color(0xFFFFFFFF)),
                    onTap: () => tap(onHome),
                  ),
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
