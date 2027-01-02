import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The bespoke app glyphs of the phone OS (spec §1): flat line-work
/// painters drawn in the tile's own bounds (fractional coordinates), so
/// one painter serves the home grid, the dock and the app drawer.
/// Silver/white line-work with a single colour note each — Messages
/// (secure-comms bubble + keyhole), Terminal (the glitchy `>_` the
/// hacking tools live behind), Notes (a notepad), Files (folder +
/// magnifier), Blue (flask), Profile (person), Settings (gear).

/// Messages: an angular secure-comms bubble with a keyhole — deliberately
/// not the stock chat bubble (§1).
class SecureCommsPainter extends CustomPainter {
  const SecureCommsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final Path bubble = Path()
      ..moveTo(w * 0.20, h * 0.22)
      ..lineTo(w * 0.80, h * 0.22)
      ..lineTo(w * 0.80, h * 0.62)
      ..lineTo(w * 0.46, h * 0.62)
      ..lineTo(w * 0.30, h * 0.80)
      ..lineTo(w * 0.30, h * 0.62)
      ..lineTo(w * 0.20, h * 0.62)
      ..close();
    canvas.drawPath(bubble, stroke);
    // Keyhole.
    canvas.drawCircle(Offset(w * 0.5, h * 0.38), 4.2, Paint()..color = const Color(0xFF4D7CFE));
    final Path stem = Path()
      ..moveTo(w * 0.5, h * 0.42)
      ..lineTo(w * 0.5, h * 0.54);
    canvas.drawPath(
      stem,
      Paint()
        ..color = const Color(0xFF4D7CFE)
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(SecureCommsPainter old) => false;
}

/// Hacking tool: glitchy corrupted terminal — `>_` split red/green (§1).
class GlitchTerminalPainter extends CustomPainter {
  const GlitchTerminalPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final TextPainter base = TextPainter(
      text: TextSpan(
        text: '>_',
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontWeight: FontWeight.w700,
          fontSize: size.width * 0.36,
          color: const Color(0xFF3FB96B),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final Offset at = Offset(
      (size.width - base.width) / 2,
      (size.height - base.height) / 2,
    );
    final TextStyle baseStyle = (base.text as TextSpan).style!;
    for (final (Offset shift, Color color) in <(Offset, Color)>[
      (const Offset(2, 0), const Color(0xFFE5484D).withValues(alpha: 0.75)),
      (const Offset(-2, 0), const Color(0xFF39C2D7).withValues(alpha: 0.75)),
      (Offset.zero, const Color(0xFF3FB96B)),
    ]) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: '>_', style: baseStyle.copyWith(color: color)),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(at.dx + shift.dx, at.dy + shift.dy);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }
    // Scanline tears.
    final Paint tear = Paint()..color = const Color(0xFF3FB96B).withValues(alpha: 0.5);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.16, size.height * 0.34, size.width * 0.68, 1.6), tear);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.22, size.height * 0.66, size.width * 0.5, 1.4), tear);
  }

  @override
  bool shouldRepaint(GlitchTerminalPainter old) => false;
}

/// Notes: Maya's minimalist notepad — sheet, ring holes, three rules (§1).
class NotepadPainter extends CustomPainter {
  const NotepadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final RRect sheet = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.26, h * 0.16, w * 0.48, h * 0.68),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.94)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(Offset(w * 0.5, h * 0.16), 3.4, Paint()..color = const Color(0xFF8FA3B0));
    final Paint line = Paint()
      ..color = const Color(0xFF9FB2BE)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final double y = h * (0.36 + i * 0.14);
      canvas.drawLine(Offset(w * 0.34, y), Offset(w * (i == 1 ? 0.60 : 0.66), y), line);
    }
  }

  @override
  bool shouldRepaint(NotepadPainter old) => false;
}

/// Evidence: locked folder with a magnifier (§1).
class EvidenceFolderPainter extends CustomPainter {
  const EvidenceFolderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    const Color amber = Color(0xFFF0B93E);
    final Path folder = Path()
      ..moveTo(w * 0.18, h * 0.30)
      ..lineTo(w * 0.42, h * 0.30)
      ..lineTo(w * 0.50, h * 0.38)
      ..lineTo(w * 0.82, h * 0.38)
      ..lineTo(w * 0.82, h * 0.78)
      ..lineTo(w * 0.18, h * 0.78)
      ..close();
    canvas.drawPath(
      folder,
      Paint()
        ..color = amber.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    // Magnifier.
    final Offset lens = Offset(w * 0.62, h * 0.58);
    canvas.drawCircle(
      lens,
      w * 0.13,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawLine(
      Offset(lens.dx + w * 0.09, lens.dy + w * 0.09),
      Offset(w * 0.80, h * 0.78),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(EvidenceFolderPainter old) => false;
}

/// Blue: ultra-thin silver flask outline (§8's glassware language).
class FlaskPainter extends CustomPainter {
  const FlaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final Path flask = Path()
      ..moveTo(w * 0.38, h * 0.18)
      ..lineTo(w * 0.62, h * 0.18)
      ..moveTo(w * 0.44, h * 0.18)
      ..lineTo(w * 0.44, h * 0.44)
      ..lineTo(w * 0.26, h * 0.78)
      ..quadraticBezierTo(w * 0.5, h * 0.86, w * 0.74, h * 0.78)
      ..lineTo(w * 0.56, h * 0.44)
      ..lineTo(w * 0.56, h * 0.18);
    canvas.drawPath(flask, stroke);
    // Bioluminescent fill, low in the flask.
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.70),
      w * 0.10,
      Paint()..color = const Color(0xFF3FA9F5).withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(FlaskPainter old) => false;
}

/// Dead Reckoning (Kai's chart): an amber dashed course over silver
/// water, the boat at the far end and the light beyond it.
class ChartWakePainter extends CustomPainter {
  const ChartWakePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint silver = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final double fy in <double>[0.72, 0.84]) {
      final Path wave = Path()..moveTo(w * 0.12, h * fy);
      wave.quadraticBezierTo(w * 0.30, h * (fy - 0.08), w * 0.48, h * fy);
      wave.quadraticBezierTo(w * 0.66, h * (fy + 0.08), w * 0.88, h * fy);
      canvas.drawPath(wave, silver);
    }
    final Paint amber = Paint()
      ..color = const Color(0xFFF0A92E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final Offset a = Offset(w * 0.18, h * 0.62);
    final Offset b = Offset(w * 0.78, h * 0.24);
    final Offset dir = b - a;
    final double len = dir.distance;
    final Offset unit = dir / len;
    for (double d = 0; d < len; d += w * 0.09) {
      final double end = math.min(d + w * 0.045, len);
      canvas.drawLine(a + unit * d, a + unit * end, amber);
    }
    canvas.drawCircle(b, w * 0.045, Paint()..color = const Color(0xFFF0A92E));
    canvas.drawCircle(
      Offset(w * 0.86, h * 0.16),
      w * 0.035,
      Paint()..color = const Color(0xFFFFE9B0).withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(ChartWakePainter old) => false;
}

/// Settings (the wallpaper picker door): a gear in the same silver
/// line-work as the flask — ring, eight teeth, hub.
class GearPainter extends CustomPainter {
  const GearPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Offset c = Offset(w * 0.5, h * 0.5);
    final Paint teeth = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 8; i++) {
      final double a = (i * 45 - 90) * math.pi / 180;
      final Offset dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * (w * 0.20), c + dir * (w * 0.31), teeth);
    }
    final Paint ring = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(c, w * 0.225, ring);
    canvas.drawCircle(c, w * 0.09, ring);
  }

  @override
  bool shouldRepaint(GearPainter old) => false;
}

/// Profile: a minimal person — head circle over a shoulders arc, in the
/// same silver line-work as the flask.
class ProfileGlyphPainter extends CustomPainter {
  const ProfileGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * 0.5, h * 0.36), w * 0.13, stroke);
    final Path shoulders = Path()
      ..moveTo(w * 0.26, h * 0.80)
      ..quadraticBezierTo(w * 0.5, h * 0.52, w * 0.74, h * 0.80);
    canvas.drawPath(shoulders, stroke);
  }

  @override
  bool shouldRepaint(ProfileGlyphPainter old) => false;
}

/// Store: a shopping bag with a coin at its heart — the multimedia/coins
/// shop. Silver line-work like the rest of the set, gold coin as the
/// single colour note.
class StoreBagPainter extends CustomPainter {
  const StoreBagPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Bag body: slightly tapered, rounded bottom corners.
    final Path bag = Path()
      ..moveTo(w * 0.24, h * 0.34)
      ..lineTo(w * 0.76, h * 0.34)
      ..lineTo(w * 0.81, h * 0.82)
      ..quadraticBezierTo(w * 0.81, h * 0.88, w * 0.74, h * 0.88)
      ..lineTo(w * 0.26, h * 0.88)
      ..quadraticBezierTo(w * 0.19, h * 0.88, w * 0.19, h * 0.82)
      ..close();
    canvas.drawPath(bag, stroke);
    // Handle: a half-loop rising from the bag's top edge.
    final Path handle = Path()
      ..moveTo(w * 0.38, h * 0.34)
      ..quadraticBezierTo(w * 0.5, h * 0.14, w * 0.62, h * 0.34);
    canvas.drawPath(handle, stroke);
    // The coin.
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.62),
      w * 0.11,
      Paint()..color = const Color(0xFFFFD60A),
    );
  }

  @override
  bool shouldRepaint(StoreBagPainter old) => false;
}
