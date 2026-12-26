import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'gesture_bar.dart';

/// The phone-style caption pill (Phase 3): the current timed cue of
/// a playing voice recording, bottom-centre above the gesture pill.
///
/// Sizing follows the cue, not the line: the box shrinks to the
/// active cue only (max 2 typeset lines, ~42 characters per line at
/// 14px), capped at 90% of the screen width. The text is the active
/// language's cue from `assets/translations/*.json`
/// (`subtitle.<file>`), resolved by the caller — this widget is
/// deliberately dumb about where cues come from. The audio
/// underneath stays the original English track.
class SubtitleCaption extends StatelessWidget {
  const SubtitleCaption({
    required this.text,
    this.speaker,
    this.accent,
    super.key,
  });

  /// The active cue's spoken line.
  final String text;

  /// Optional speaker prefix for multi-voice scenes, rendered
  /// uppercase in [accent] before the line (`JESSICA: …`).
  final String? speaker;

  /// Speaker-tag colour; defaults to the tide accent.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        // ~64px above the gesture pill: the pill graphic occupies
        // the bottom pillBottom + pillHeight strip of the bar.
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          GestureBar.pillBottom + GestureBar.pillHeight + 64,
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(constraints.maxWidth * 0.9, 560),
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      if (speaker != null && speaker!.isNotEmpty)
                        TextSpan(
                          text: '${speaker!.toUpperCase()}: ',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: accent ?? AppColors.accentTide,
                          ),
                        ),
                      TextSpan(
                        text: text,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          height: 1.35,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
