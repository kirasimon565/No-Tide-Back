import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Typing bubble (spec §3): not three dots — a waveform of three vertical
/// bars scaling asynchronously, like a voice note being composed.
class TypingIndicatorBubble extends StatefulWidget {
  const TypingIndicatorBubble({
    required this.name,
    this.accent = AppColors.accentTide,
    super.key,
  });

  final String name;
  final Color accent;

  @override
  State<TypingIndicatorBubble> createState() => _TypingIndicatorBubbleState();
}

class _TypingIndicatorBubbleState extends State<TypingIndicatorBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6, right: 60),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.bubbleIncomingEp2,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(12),
            topRight: Radius.circular(12),
            bottomRight: Radius.circular(12),
            bottomLeft: Radius.circular(6),
          ),
          border: Border.all(color: AppColors.divider.withValues(alpha: 0.6), width: 0.6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '${widget.name} is typing',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
                color: widget.accent,
              ),
            ),
            const SizedBox(width: 10),
            AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? child) {
                // Each bar rides its own sine phase, so the trio reads as a
                // waveform rather than a metronome (spec §3).
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: List<Widget>.generate(3, (int index) {
                    final double phase = _controller.value * math.pi * 2 + index * 1.35;
                    final double height = 5 + 8 * (0.5 + 0.5 * math.sin(phase));
                    return Container(
                      width: 3,
                      height: height,
                      margin: const EdgeInsets.only(left: 2.6),
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(alpha: 0.45 + 0.4 * (height / 13)),
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    );
                  }),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
