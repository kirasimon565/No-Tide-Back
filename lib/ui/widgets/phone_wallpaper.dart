import 'dart:io';
import 'dart:math' as math;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';

import '../../models/phone_os.dart';
import '../../services/wallpaper_picker.dart';

/// The home-screen wallpaper stack (spec §1).
///
/// * A still default: the bundled photograph under a readability gradient.
/// * A paid animated default: painted moving fog / a breathing neon sign on
///   canvas (no video asset, no decoder) — [AnimatedWallpaperPainter].
/// * A custom gallery image: the photograph under the spec's mandatory 25%
///   black overlay, so icons stay readable over any picture.
class PhoneWallpaper extends StatefulWidget {
  const PhoneWallpaper({
    required this.def,
    this.customPath,
    super.key,
    this.child,
  });

  final WallpaperDef def;
  final String? customPath;
  final Widget? child;

  @override
  State<PhoneWallpaper> createState() => _PhoneWallpaperState();
}

class _PhoneWallpaperState extends State<PhoneWallpaper>
    with SingleTickerProviderStateMixin {
  AnimationController? _ticker;

  @override
  void initState() {
    super.initState();
    _maybeStartTicker();
  }

  @override
  void didUpdateWidget(PhoneWallpaper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.def.id != widget.def.id ||
        oldWidget.customPath != widget.customPath) {
      _maybeStartTicker();
    }
  }

  void _maybeStartTicker() {
    final bool animated =
        widget.customPath == null && widget.def.animatedKind != null;
    if (animated && _ticker == null) {
      _ticker = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 24),
      )..repeat();
    } else if (!animated && _ticker != null) {
      _ticker!.dispose();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool custom = widget.customPath != null &&
        WallpaperPicker.exists(widget.customPath);
    final Widget base;
    if (custom) {
      final String path = widget.customPath!;
      // Animated GIFs go through ExtendedImage, which plays the animation
      // with the decode capped at 1080px wide so a big animation can't blow
      // up memory on a low-end phone. Statics stay on Image.file — crisp,
      // and no animation machinery spent on a still.
      base = path.toLowerCase().endsWith('.gif')
          ? ExtendedImage.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: 1080,
              loadStateChanged: (ExtendedImageState state) =>
                  state.extendedImageInfo == null
                      ? const ColoredBox(color: Color(0xFF161C21))
                      : null,
            )
          : Image.file(
              File(path),
              fit: BoxFit.cover,
              errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                  const ColoredBox(color: Color(0xFF161C21)),
            );
    } else if (widget.def.animatedKind != null && _ticker != null) {
      base = AnimatedBuilder(
        animation: _ticker!,
        builder: (BuildContext context, Widget? child) => CustomPaint(
          painter: AnimatedWallpaperPainter(
            kind: widget.def.animatedKind ?? 'fog',
            t: _ticker!.value,
          ),
          size: Size.infinite,
        ),
      );
    } else if (widget.def.asset != null) {
      base = Image.asset(
        widget.def.asset!,
        fit: BoxFit.cover,
        errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
            const ColoredBox(color: Color(0xFF161C21)),
      );
    } else {
      base = const ColoredBox(color: Color(0xFF161C21));
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        base,
        // Custom uploads get the mandatory 25% black (spec §1). Defaults get
        // a directional scrim instead: enough for white icon labels, without
        // greying a photograph the player paid coins for.
        DecoratedBox(
          decoration: BoxDecoration(
            color: custom ? const Color(0x40000000) : null,
            gradient: custom
                ? null
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0x40000000),
                      Color(0x00000000),
                      Color(0x59000000),
                    ],
                    stops: <double>[0.0, 0.45, 1.0],
                  ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }
}

/// Moving fog / tide-neon, painted (spec §1's two paid defaults).
///
/// Fog: layered sine ridges drifting at different speeds, soft-blurred by
/// drawing low-alpha bands. Neon: a flickering vertical sign glow with an
/// occasional dropout — suble enough to sit under icons.
class AnimatedWallpaperPainter extends CustomPainter {
  const AnimatedWallpaperPainter({required this.kind, required this.t});

  /// 0…1 loop position.
  final double t;
  final String kind;

  @override
  void paint(Canvas canvas, Size size) {
    // Deep island-night base for both.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF0B1219), Color(0xFF18222B)],
        ).createShader(Offset.zero & size),
    );
    if (kind == 'neon') {
      _neon(canvas, size);
    } else {
      _fog(canvas, size);
    }
  }

  void _fog(Canvas canvas, Size size) {
    final Paint fog = Paint()
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    for (int layer = 0; layer < 4; layer++) {
      final double speed = 0.6 + layer * 0.35;
      final double phase = t * math.pi * 2 * speed + layer * 1.7;
      final double baseY = size.height * (0.35 + layer * 0.16);
      final Path path = Path()..moveTo(0, size.height);
      for (double x = 0; x <= size.width; x += 8) {
        final double y = baseY +
            math.sin(x / size.width * 5 + phase) * 26 +
            math.sin(x / size.width * 11 - phase * 1.4) * 12;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      fog.color = Color.fromARGB(42 + layer * 14, 168, 188, 204);
      canvas.drawPath(path, fog);
    }
    // A moon, low and smeared.
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.18),
      26,
      Paint()
        ..color = const Color(0xFFC7D5DE).withValues(alpha: 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  void _neon(Canvas canvas, Size size) {
    final double flicker = 0.75 +
        0.18 * math.sin(t * math.pi * 22) +
        (math.sin(t * math.pi * 90) > 0.97 ? -0.45 : 0);
    final double cx = size.width * 0.78;
    final double top = size.height * 0.12;
    final double bottom = size.height * 0.5;
    final Paint glow = Paint()
      ..color = const Color(0xFFB71C1C).withValues(alpha: 0.35 * flicker)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 26, top, 52, bottom - top),
        const Radius.circular(4),
      ),
      glow,
    );
    final Paint tube = Paint()
      ..color = const Color(0xFFE01414).withValues(alpha: 0.85 * flicker)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 20, top + 6, 40, bottom - top - 12),
        const Radius.circular(3),
      ),
      tube,
    );
    // Water sheen at the foot.
    final Paint sheen = Paint()
      ..color = const Color(0xFFE01414).withValues(alpha: 0.10 * flicker)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawOval(Rect.fromCenter(
      center: Offset(cx, size.height * 0.86),
      width: size.width * 0.5,
      height: 60,
    ), sheen);
  }

  @override
  bool shouldRepaint(AnimatedWallpaperPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.t != t;
}
