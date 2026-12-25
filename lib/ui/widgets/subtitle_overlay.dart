import 'package:flutter/material.dart';

/// The phone-style caption pill (Phase 3): a small black rounded box,
/// white 14px text, centred at the bottom of the screen while a voice
/// recording plays with subtitles on.
///
/// The text itself is the active language's line from
/// `assets/translations/*.json` (`subtitle.<file>`), resolved by the
/// caller — this widget is deliberately dumb about where lines come
/// from. The audio underneath stays the original English track.
class SubtitleCaption extends StatelessWidget {
  const SubtitleCaption({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                height: 1.35,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
