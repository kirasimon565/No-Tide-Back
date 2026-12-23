import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../providers/phone_os_provider.dart';

/// The OS dock (master spec §1): a floating frosted-glass bar — 70px tall,
/// 90% of the screen wide, 24px corners, blur 20 over
/// `Color(0x33FFFFFF)` — holding exactly two ultra-thin 1px-stroke glyphs:
/// Home (a house outline) and Back (a left chevron). No labels, no Material
/// navigation bar; both are custom-built like the rest of the OS chrome.
///
/// The dock watches the accent itself (see `accentColor` in
/// `phone_os_provider.dart`), so a colour picked in Profile repaints every
/// dock on the next frame — the §1 theme-reactivity fix. The current place
/// reads at full accent strength and the other glyph dims to 45%: at home
/// Home is current; inside an app, Back is.
///
/// Taps answer with `closeThud()` — the medium impact of spec §1 — before
/// the caller's navigation runs.
class PhoneDock extends ConsumerWidget {
  const PhoneDock({
    required this.onHome,
    required this.onBack,
    this.homeIsCurrent = false,
    super.key,
  });

  final VoidCallback onHome;
  final VoidCallback onBack;

  /// True only on the Home screen itself (see the class doc).
  final bool homeIsCurrent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent = ref.watch(
      phoneOsProvider.select((PhoneOsState s) => s.accentColor),
    );
    final double width = MediaQuery.sizeOf(context).width * 0.9;
    final Color homeColor =
        homeIsCurrent ? accent : accent.withValues(alpha: 0.45);
    final Color backColor =
        homeIsCurrent ? accent.withValues(alpha: 0.45) : accent;

    void tap(VoidCallback action) {
      unawaited(ref.read(hapticsServiceProvider).closeThud());
      action();
    }

    return Container(
      height: 82,
      alignment: Alignment.bottomCenter,
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        width: width,
        height: 70,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              color: const Color(0x33FFFFFF),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: <Widget>[
                  _DockButton(
                    buttonKey: const Key('phone-dock-home'),
                    label: 'Home',
                    glyph: PhoneDockGlyph(home: true, color: homeColor),
                    onTap: () => tap(onHome),
                  ),
                  _DockButton(
                    buttonKey: const Key('phone-dock-back'),
                    label: 'Back',
                    glyph: PhoneDockGlyph(home: false, color: backColor),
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
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          child: glyph,
        ),
      ),
    );
  }
}

/// One dock glyph: a house outline or a left chevron, drawn with a 1px
/// stroke (spec §1). [color] is the watched accent (or its dimmed
/// not-current variant); it is a public field so a test can prove that
/// changing the accent in Profile repainted the dock.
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
