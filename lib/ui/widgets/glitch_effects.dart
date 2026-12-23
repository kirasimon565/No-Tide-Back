import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Episode 2 glitch vocabulary (spec §3/§7): chromatic text, screen shake,
/// noise, the VHS tear and the decrypting-image resolve. All canvas/opacity
/// work — no shaders to compile, no plugins — so the frame budget stays for
/// the story itself.
abstract final class GlitchEffects {
  /// Red channel +3px, blue −3px (spec §7's exact offsets).
  static const double split = 3;
}

/// Text rendered three times: red shifted right, blue shifted left, the real
/// text on top. Used for a hallucinating character's name (§3) and bubbles.
class ChromaticText extends StatelessWidget {
  const ChromaticText(
    this.text, {
    required this.style,
    super.key,
    this.split = GlitchEffects.split,
  });

  final String text;
  final TextStyle style;
  final double split;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: split,
          top: 0,
          child: Text(
            text,
            style: style.copyWith(color: const Color(0xFFFF2B2B).withValues(alpha: 0.75)),
            maxLines: 1,
          ),
        ),
        Positioned(
          left: -split,
          top: 0,
          child: Text(
            text,
            style: style.copyWith(color: const Color(0xFF2B7CFF).withValues(alpha: 0.75)),
            maxLines: 1,
          ),
        ),
        Text(text, style: style, maxLines: 1),
      ],
    );
  }
}

/// Wraps a bubble's text with the RGB split while its sender hallucinates.
/// The bubble container itself gets offset red/blue glow shadows (see
/// `message_bubble.dart`) — three full copies of a scrolling list would burn
/// the frame budget the spec (§10.2) tells us to protect.
class HallucinationShake extends StatefulWidget {
  const HallucinationShake({required this.child, super.key});

  final Widget child;

  @override
  State<HallucinationShake> createState() => _HallucinationShakeState();
}

class _HallucinationShakeState extends State<HallucinationShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Disabled-motion users get the still frame (the codebase's rule in
    // InboxBackdrop): a 2px high-frequency shake is exactly the motion
    // reduce-motion exists to remove.
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = _controller.value;
        final double dx = 2 * math.sin(t * math.pi * 8) * (t > 0.5 ? 1 : -1);
        return Transform.translate(offset: Offset(dx, dx * 0.4), child: child);
      },
      child: widget.child,
    );
  }
}

/// The faint static/noise wash over the whole screen (alpha 0.15, spec §7),
/// painted procedurally so it costs one draw, not an image decode per frame.
class HallucinationNoise extends StatelessWidget {
  const HallucinationNoise({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: 0.15,
        child: CustomPaint(
          painter: _NoisePainter(seed: 91),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _NoisePainter extends CustomPainter {
  const _NoisePainter({required this.seed});

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random random = math.Random(seed);
    final Paint paint = Paint()..style = PaintingStyle.fill;
    // Sparse 1px specks: dense enough to read as static at 15% alpha, cheap
    // enough to repaint every frame the hallucination lives.
    for (int i = 0; i < 900; i++) {
      final int shade = 120 + random.nextInt(135);
      paint.color = Color.fromARGB(255, shade, shade, shade);
      canvas.drawRect(
        Rect.fromLTWH(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
          1.4,
          1.4,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_NoisePainter oldDelegate) => true;
}

/// The 0.3s VHS tracking tear (spec §7): horizontal bands slide apart while
/// a tear is requested, then the widget removes itself.
class ScreenTearOverlay extends StatefulWidget {
  const ScreenTearOverlay({required this.seq, super.key});

  /// Bumped by the notifier on a group→DM crossing mid-hallucination.
  final int seq;

  @override
  State<ScreenTearOverlay> createState() => _ScreenTearOverlayState();
}

class _ScreenTearOverlayState extends State<ScreenTearOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  Timer? _hideTimer;
  bool _visible = false;

  @override
  void didUpdateWidget(ScreenTearOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seq != widget.seq && widget.seq > 0) {
      _hideTimer?.cancel();
      setState(() => _visible = true);
      _controller.forward(from: 0);
      _hideTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    if (MediaQuery.of(context).disableAnimations) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? child) {
            final double t = _controller.value;
            final double tearY = t * MediaQuery.sizeOf(context).height;
            return Stack(
              children: <Widget>[
                Positioned(
                  top: tearY,
                  left: 0,
                  right: 0,
                  child: Container(height: 34, color: const Color(0x33FFFFFF)),
                ),
                Positioned(
                  top: tearY + 40,
                  left: -14,
                  right: 14,
                  child: Container(height: 10, color: const Color(0x2B7CFF).withValues(alpha: 0.5)),
                ),
                Positioned(
                  top: tearY - 16,
                  left: 20,
                  right: -20,
                  child: Container(height: 8, color: const Color(0xFFFF2B2B).withValues(alpha: 0.5)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A photograph "decrypting" (spec §3): blur + slice jitter resolving to
/// clear over ~0.5s. Pixelation proper wants a shader; a collapsing blur with
/// horizontal slice offsets reads identically at chat-bubble size and stays
/// on the GPU compositor.
class DecryptingImage extends StatefulWidget {
  const DecryptingImage({
    required this.assetPath,
    required this.width,
    required this.height,
    super.key,
  });

  final String assetPath;
  final double width;
  final double height;

  @override
  State<DecryptingImage> createState() => _DecryptingImageState();
}

class _DecryptingImageState extends State<DecryptingImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = 1 - _controller.value; // 1 → 0 (scrambled → clear)
        final double sigma = 10 * t;
        final double dx = 3 * t * math.sin(_controller.value * 40);
        return ClipRect(
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: child,
            ),
          ),
        );
      },
      child: Image.asset(
        widget.assetPath,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
        // The still-under-decryption plate is the card's job (the encrypted
        // overlay); a missing file here degrades to an empty plate.
        errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
            SizedBox(width: widget.width, height: widget.height),
      ),
    );
  }
}

/// Small pulsing dot (unread §2, secret-team lock §2).
class PulseDot extends StatefulWidget {
  const PulseDot({required this.color, this.size = 8, super.key});

  final Color color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double scale = 0.75 + 0.35 * _controller.value;
        return Container(
          width: widget.size * scale,
          height: widget.size * scale,
          decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
        );
      },
    );
  }
}
