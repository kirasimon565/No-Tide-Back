import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Typing indicator (master prompt §3): NOT three dots, NOT a bubble —
/// three vertical bars (2px wide, up to 12px tall) scaling
/// asynchronously on sine phases, floating with no background shape
/// directly above the reply/input area. When [label] is supplied ("Maya
/// is typing…", "Maya and Abigail are typing…" — built by the chat room
/// from live typing state) it rides beside the bars in 12px grey italic;
/// the waveform itself is unchanged.
class TypingIndicatorBubble extends StatefulWidget {
  const TypingIndicatorBubble({super.key, this.label});

  /// Typist name line shown beside the bars, or null for the bare waveform.
  final String? label;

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
    final String? label = widget.label;
    final bool hasLabel = label != null && label.trim().isNotEmpty;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (hasLabel) ...<Widget>[
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Color(0xFF8E8E93),
                ),
              ),
              const SizedBox(width: 8),
            ],
            for (int index = 0; index < 3; index++)
              Container(
                width: 2,
                height: _barHeight(index),
                margin: EdgeInsets.only(left: index == 0 ? 0 : 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF8E8E93),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
          ],
        );
      },
    );
  }

  double _barHeight(int index) {
    // Each bar rides its own sine phase, so the trio reads as a
    // waveform rather than a metronome. Height range 3..12px.
    final double phase = _controller.value * math.pi * 2 + index * 1.35;
    return 3 + 9 * (0.5 + 0.5 * math.sin(phase));
  }
}
