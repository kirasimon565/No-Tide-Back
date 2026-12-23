import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'glitch_effects.dart';

/// The dossier masthead used by the player and character profile screens.
///
/// Layout (per the supplied mockup):
///
/// * a dark, micro-dotted band across the top with a soft sinusoidal lower
///   edge;
/// * an avatar circle that overlaps the band's bottom edge, half on the band
///   and half on the page;
/// * the name set in the handwritten voice to the right of the avatar, with
///   pronouns directly beneath.
///
/// Everything is painted in code — there is no bitmap header — so it stays
/// crisp at any width and can be reused by both screens.
class DossierHeader extends StatelessWidget {
  const DossierHeader({
    super.key,
    required this.name,
    required this.pronouns,
    this.photoFile,
    this.avatarAsset,
    this.initials,
    this.accent = AppColors.accentTide,
    this.avatarSize = 118,
    this.bandHeight = 168,
    this.trailing,
    this.onAvatarTap,
    this.avatarCacheKey,
    this.compact = false,
    this.frameInnerColor,
    this.frameGlowColor,
    this.frameRadius = 999,
    this.hallucinating = false,
  });

  /// Tighter for pages that sit under the game's status bar.
  ///
  /// The band was sized for a full-bleed masthead. With the bar above it the
  /// band and the portrait are pure decoration competing for the same 60 dp,
  /// and the dotted band reads as a grey stripe between two pieces of chrome.
  /// Compact halves it: the name and the pronouns are what the masthead is for.
  final bool compact;

  /// Portrait framing (Episode 2 OS): an inner ring colour, an outer glow
  /// colour and a corner radius. Null colours leave the inherited accent
  /// ring / no glow; radius 999 is the circle.
  final Color? frameInnerColor;
  final Color? frameGlowColor;
  final double frameRadius;

  /// Episode 2 hallucination (§4/§7): when this person is the glitching
  /// one, the name splits RGB and the portrait shakes with the 0.1s loop.
  final bool hallucinating;

  /// Display name, e.g. `Chloe`.
  final String name;

  /// Pronouns line, e.g. `she/her`. Hidden when empty.
  final String pronouns;

  /// Cached profile photo on disk; falls back to [initials].
  final String? photoFile;

  /// Bundled character art; used instead of [photoFile] for cast dossiers.
  final String? avatarAsset;

  final String? initials;

  /// Tint for the name underline and the avatar ring.
  final Color accent;

  final double avatarSize;

  /// Height of the dotted band, measured from the top of the widget.
  final double bandHeight;

  /// Optional control pinned to the band's top-right (back, edit, …).
  final Widget? trailing;

  /// Tapping the portrait, if the screen lets the player change it. When set,
  /// a camera badge is drawn on the disc so the affordance is visible rather
  /// than guessed.
  final VoidCallback? onAvatarTap;

  /// Changes whenever the file behind [photoFile] changes. Flutter's image
  /// cache is keyed on path, so a re-picked photo at the same path would keep
  /// showing the old picture without this.
  final Object? avatarCacheKey;

  @override
  Widget build(BuildContext context) {
    // Both the portrait and the type scale with the viewport: a 320dp phone and
    // a tablet must not render the same 118px disc with a clipped name.
    final double width = MediaQuery.sizeOf(context).width;
    final double scale = (width / 390).clamp(0.78, 1.15);
    final double avatar = ((compact ? avatarSize * 0.72 : avatarSize) * scale)
        .clamp(compact ? 56.0 : 72.0, compact ? 92.0 : 132.0);
    final double band = (compact ? bandHeight * 0.34 : bandHeight) * scale;
    final double nameSize = (34 * scale).clamp(24.0, 38.0);
    final double pronounSize = (20 * scale).clamp(15.0, 22.0);

    final double textTop = band + 8;
    // Generous by design: a Stack child positioned by `top` alone overflows if
    // the reserved height is short, and the pronoun line is optional.
    final double textHeight =
        nameSize * 1.35 + (pronouns.isNotEmpty ? pronounSize * 1.6 : 0);

    final Widget avatarDisc = _DossierAvatar(
      size: avatar,
      photoFile: photoFile,
      assetPath: avatarAsset,
      initials: initials ?? _initialsFrom(name),
      accent: accent,
      tint: accent,
      frameInnerColor: frameInnerColor,
      frameGlowColor: frameGlowColor,
      frameRadius: frameRadius,
      cacheKey: avatarCacheKey,
      showEditBadge: onAvatarTap != null,
    );

    return SizedBox(
      height: textTop + textHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: band + 24,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _DottedBandPainter(bandHeight: band, accent: accent),
              ),
            ),
          ),
          if (trailing != null)
            Positioned(top: 6, right: 2, child: trailing!),
          Positioned(
            left: 24 * scale,
            top: band - avatar / 2,
            child: GestureDetector(
              onTap: onAvatarTap,
              behavior: HitTestBehavior.opaque,
              child: hallucinating
                  ? HallucinationShake(child: avatarDisc)
                  : avatarDisc,
            ),
          ),
          Positioned(
            // Fills to the right edge rather than a fixed column, so a long
            // name has every pixel it can get; overflow is handled below.
            left: 24 * scale + avatar + 18,
            right: 16,
            top: textTop,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: hallucinating
                      ? ChromaticText(
                          name,
                          style: AppTypography.scriptName.copyWith(
                            fontSize: nameSize,
                            height: 1.05,
                          ),
                        )
                      : Text(
                          name,
                          maxLines: 1,
                          style: AppTypography.scriptName.copyWith(
                            fontSize: nameSize,
                            height: 1.05,
                          ),
                        ),
                ),
                if (pronouns.isNotEmpty)
                  Text(
                    pronouns,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.scriptPronouns.copyWith(
                      fontSize: pronounSize,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _initialsFrom(String value) {
    final List<String> parts = value
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}


class _DossierAvatar extends StatelessWidget {
  const _DossierAvatar({
    required this.size,
    required this.photoFile,
    required this.assetPath,
    required this.initials,
    required this.accent,
    required this.tint,
    this.frameInnerColor,
    this.frameGlowColor,
    this.frameRadius = 999,
    this.cacheKey,
    this.showEditBadge = false,
  });

  final double size;
  final String? photoFile;
  final String? assetPath;
  final String initials;
  final Color accent;
  final Color tint;
  final Object? cacheKey;
  final bool showEditBadge;
  final Color? frameInnerColor;
  final Color? frameGlowColor;
  final double frameRadius;

  Widget _fallback() => Center(
        child: Text(
          initials,
          style: AppTypography.displayTitle.copyWith(
            fontSize: size * 0.34,
            color: tint.withValues(alpha: 0.9),
            letterSpacing: 2,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final Widget inner;
    if (photoFile != null) {
      // `evict` is what makes a newly picked photo appear immediately: the
      // decoded image for this path is dropped before the new frame decodes it.
      final File file = File(photoFile!);
      if (cacheKey != null) {
        imageCache.evict(FileImage(file));
      }
      inner = Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        gaplessPlayback: true,
        key: ValueKey<Object?>(cacheKey ?? photoFile),
        errorBuilder: (BuildContext _, Object __, StackTrace? ___) => _fallback(),
      );
    } else if (assetPath != null && assetPath!.isNotEmpty) {
      inner = Image.asset(
        assetPath!,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (BuildContext _, Object __, StackTrace? ___) => _fallback(),
      );
    } else {
      inner = _fallback();
    }

    final BorderRadius radius = frameRadius >= 900
        ? BorderRadius.circular(size)
        : BorderRadius.circular(frameRadius.clamp(0, size / 2));
    final Color ringColor = frameInnerColor ?? accent.withValues(alpha: 0.55);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: AppColors.surfaceCard,
        border: Border.all(color: ringColor, width: 3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: (frameGlowColor ?? Colors.black)
                .withValues(alpha: frameGlowColor == null ? 0.45 : 0.55),
            blurRadius: frameGlowColor == null ? 18 : 22,
            offset: const Offset(0, 6),
          ),
          if (frameGlowColor != null)
            BoxShadow(
              color: frameGlowColor!.withValues(alpha: 0.35),
              blurRadius: 26,
              spreadRadius: 2,
            ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ClipRRect(
            borderRadius: radius,
            child: SizedBox.expand(child: inner),
          ),
          if (showEditBadge)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: (size * 0.3).clamp(24.0, 38.0),
                height: (size * 0.3).clamp(24.0, 38.0),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                  border: Border.all(color: AppColors.slateHeader, width: 2),
                ),
                child: Icon(
                  Icons.photo_camera_rounded,
                  size: (size * 0.15).clamp(12.0, 18.0),
                  color: AppColors.slateHeader,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paints the dotted band and its wavy lower edge.
class _DottedBandPainter extends CustomPainter {
  _DottedBandPainter({required this.bandHeight, required this.accent});

  final double bandHeight;
  final Color accent;

  static const double _dotStep = 6.5;
  static const double _dotRadius = 1.05;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;

    // The lower edge is a hand-drawn curve, not a straight cut: two sines of
    // different periods never repeat, so the band looks torn rather than
    // generated. `_edgeAt` is shared with the stroke below so the fill and the
    // line follow exactly the same curve.
    final Path band = Path()..moveTo(0, 0);
    band.lineTo(w, 0);
    band.lineTo(w, _edgeAt(w / w, bandHeight));
    for (double x = w; x >= 0; x -= 3) {
      band.lineTo(x, _edgeAt(x / w, bandHeight));
    }
    band.close();

    canvas.save();
    canvas.clipPath(band);

    // Base slate fill, a shade darker than the page behind it.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, bandHeight + 40),
      Paint()..color = AppColors.slateHeader,
    );

    // Micro dot matrix, offset on every other row so it reads as a printed
    // texture rather than a grid of lines.
    final Paint dot = Paint()..color = Colors.white.withValues(alpha: 0.062);
    for (double y = 3; y < bandHeight + 34; y += _dotStep) {
      final double offset = ((y / _dotStep).round() % 2 == 0) ? 0 : _dotStep / 2;
      for (double x = offset; x < w; x += _dotStep) {
        canvas.drawCircle(Offset(x, y), _dotRadius, dot);
      }
    }
    canvas.restore();

    // A single tide line tracing the torn edge, clipped to the band so it
    // cannot bleed onto the page below.
    final Path edge = Path()..moveTo(0, _edgeAt(0, bandHeight));
    for (double x = 0; x <= w; x += 3) {
      edge.lineTo(x, _edgeAt(x / w, bandHeight));
    }
    canvas.save();
    canvas.clipPath(band);
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: 0.55),
    );
    canvas.restore();
  }

  /// Y position of the band's lower edge at [t] (0..1 across the width).
  ///
  /// Always strictly less than [bandHeight]: the name block starts at
  /// `bandHeight + 8`, so an edge that overshot would run under the type.
  static double _edgeAt(double t, double bandHeight) {
    final double amp = bandHeight * 0.075;
    final double wave = math.sin(t * math.pi * 1.15 + 0.35) * amp +
        math.sin(t * math.pi * 3.3) * amp * 0.22;
    return bandHeight - amp * 1.45 - wave;
  }

  @override
  bool shouldRepaint(_DottedBandPainter old) =>
      old.bandHeight != bandHeight || old.accent != accent;
}
