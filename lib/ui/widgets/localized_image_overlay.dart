import 'package:flutter/material.dart';

import '../../core/i18n/app_localizations.dart';

/// One baked-text line on one document image: a rectangle in fractions
/// of the image (left/top/width/height, 0–1) that gets covered, and the
/// translation key whose text is drawn over the cover.
class _DocSlot {
  const _DocSlot({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.key,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final String key;
}

/// Phase 4 — translated text over baked-in image text, without
/// redrawing the artwork per language.
///
/// In English the child renders untouched. In German/French the
/// original image shows, each known baked line is covered with a
/// semi-transparent dark rectangle, and the translated line from
/// `assets/translations/*.json` is drawn on top, scaled to fit its
/// cover. Rectangles are fractions of the rendered image, measured
/// off the shipped artwork:
///
/// - `doc_genome_match.jpg` — the header line under the top rule.
/// - `doc_jessica_waveform.jpg` — the footer caption above the
///   transport bar.
///
/// Going forward, new images should be clean plates (no baked text)
/// with their text drawn as UI — this widget is the bridge for the
/// art that already ships with words in it.
class LocalizedImageOverlay extends StatelessWidget {
  const LocalizedImageOverlay({
    required this.imagePath,
    required this.child,
    super.key,
  });

  /// The asset path of [child]; only its basename decides the slots.
  final String imagePath;

  /// The artwork exactly as it would render without localisation.
  final Widget child;

  static const Map<String, _DocSlot> _slots = <String, _DocSlot>{
    'doc_genome_match.jpg': _DocSlot(
      left: 0.028,
      // Covers the baked English header fully: the strip's glyphs sit
      // low in their row, so the band starts a touch lower and runs
      // taller than the text's nominal box (verified on the German
      // proof capture — no English ghosting beneath the band).
      top: 0.090,
      width: 0.944,
      height: 0.062,
      key: 'doc.doc_genome_match.header',
    ),
    'doc_jessica_waveform.jpg': _DocSlot(
      left: 0.028,
      top: 0.826,
      width: 0.800,
      height: 0.042,
      key: 'doc.doc_jessica_waveform.footer',
    ),
  };

  static String _baseName(String path) =>
      path.split('/').last.split('\\').last;

  @override
  Widget build(BuildContext context) {
    final _DocSlot? slot = _slots[_baseName(imagePath)];
    final AppLocalizations? l10n = AppLocalizations.of(context);
    if (slot == null ||
        l10n == null ||
        Localizations.localeOf(context).languageCode == 'en') {
      return child;
    }
    final String text = l10n.t(slot.key);
    return Stack(
      children: <Widget>[
        child,
        // Positioned.fill hands the builder the artwork's own size —
        // the slot fractions are measured against the image, not the
        // viewer, so pan/zoom keeps the cover glued to the line.
        Positioned.fill(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints c) {
              final double w = c.maxWidth;
              final double h = c.maxHeight;
              return Stack(
                children: <Widget>[
                  Positioned(
                    left: slot.left * w,
                    top: slot.top * h,
                    width: slot.width * w,
                    height: slot.height * h,
                    child: Container(
                      // Fully opaque: at 85% the baked English line
                      // ghosts through the band and fights the
                      // localized header instead of being replaced.
                      color: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      alignment: Alignment.center,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          text,
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: slot.height * h * 0.52,
                            fontWeight: FontWeight.w600,
                            height: 1.1,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
