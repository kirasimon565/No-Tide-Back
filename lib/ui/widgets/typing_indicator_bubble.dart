import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Typing indicator (master prompt §3): NOT three dots, NOT a bubble —
/// three vertical bars (2px wide, up to 12px tall) scaling
/// asynchronously on sine phases, floating with no background shape
/// directly above the reply/input area.
class TypingIndicatorBubble extends StatefulWidget {
  const TypingIndicatorBubble({super.key});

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
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List<Widget>.generate(3, (int index) {
            // Each bar rides its own sine phase, so the trio reads as a
            // waveform rather than a metronome. Height range 3..12px.
            final double phase =
                _controller.value * math.pi * 2 + index * 1.35;
            final double height = 3 + 9 * (0.5 + 0.5 * math.sin(phase));
            return Container(
              width: 2,
              height: height,
              margin: EdgeInsets.only(left: index == 0 ? 0 : 3),
              decoration: BoxDecoration(
                color: const Color(0xFF8E8E93),
                borderRadius: BorderRadius.circular(1),
              ),
            );
          }),
        );
      },
    );
  }
}
