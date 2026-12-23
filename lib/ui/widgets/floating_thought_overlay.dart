import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import '../../models/phone_os.dart';

/// `@thought floating="true"` (spec §9): soft glowing text centred on
/// whatever screen is showing — Home, Notes, Inbox — fading in over 1.5s,
/// holding 3s, fading out over 1.5s. Keyed on [FloatingThought.seq] so the
/// same sentence twice replays instead of being deduped.
class FloatingThoughtOverlay extends StatefulWidget {
  const FloatingThoughtOverlay({required this.thought, super.key});

  final FloatingThought thought;

  @override
  State<FloatingThoughtOverlay> createState() => _FloatingThoughtOverlayState();
}

class _FloatingThoughtOverlayState extends State<FloatingThoughtOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didUpdateWidget(FloatingThoughtOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thought.seq != widget.thought.seq) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _opacity(double t) {
    if (t < 0.25) return t / 0.25; // 0 → 1.5s fade-in
    if (t < 0.75) return 1; // 3s hold
    return 1 - (t - 0.75) / 0.25; // 1.5s fade-out
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? child) {
                return Opacity(
                  opacity: _opacity(_controller.value).clamp(0.0, 1.0),
                  child: child,
                );
              },
              child: Text(
                widget.thought.text,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(
                  fontSize: 19,
                  height: 1.5,
                  fontStyle: FontStyle.italic,
                  color: Colors.white,
                  shadows: const <Shadow>[
                    Shadow(color: Color(0x99FFFFFF), blurRadius: 4),
                    Shadow(color: Color(0x66FFFFFF), blurRadius: 14),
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
