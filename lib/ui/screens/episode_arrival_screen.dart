import 'dart:async';

import 'package:flutter/material.dart';
import '../../services/haptics_service.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_typography.dart';

/// "Episode 2 is here." — shown once, to the player who was already waiting.
///
/// The gap this fills is the one nobody tests, because it needs two builds: a
/// player finishes Episode 1 on build N, where Episode 2 does not exist. They sit on
/// the waiting screen, which promises it. Build N+1 installs. If the game simply
/// resumes, that player is dropped into the first line of Episode 2 with no moment
/// where the thing they were waiting for turned out to have arrived — and, worse, no
/// way to tell it apart from a build where nothing changed.
///
/// A player who installed directly into N+1 has no such history, and must not see
/// this: for them there is no news. `EpisodeArrival` is what tells the two apart.
///
/// The screen itself is a movie title card, outside the phone OS: the episode's
/// cover art edge-to-edge (the title and key art are baked into the image), and
/// one button. Nothing else.
class EpisodeArrivalScreen extends StatelessWidget {
  const EpisodeArrivalScreen({
    required this.episodeNumber,
    required this.onBegin,
    this.clearedEpisode,
    super.key,
  });

  final int episodeNumber;

  /// Called when the player taps Start. The caller dismisses the announcement
  /// and the chapter gate takes it from there (assembly, then the phone).
  final VoidCallback onBegin;

  /// The chapter they finished last, if the save knows. Kept for the callers
  /// that pass it; the card itself is art and a button, with nothing to say.
  final int? clearedEpisode;

  @override
  Widget build(BuildContext context) {
    final EpisodeInfo info = AppConfig.episode(episodeNumber);
    final String cover = info.coverAsset ?? AssetCatalog.titleBackground;
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // The whole visual: the episode's cover, edge to edge. No labels,
          // no grain, no chrome over the art.
          Image.asset(
            cover,
            fit: BoxFit.cover,
            errorBuilder:
                (BuildContext _, Object __, StackTrace? ___) =>
                    const ColoredBox(color: Color(0xFF000000)),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 60),
                child: Center(child: _StartButton(onPressed: onBegin)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The one control on the card: a 120x48 white outline that dips to 0.95x
/// under the finger, answers with a medium haptic, and only then proceeds.
class _StartButton extends StatefulWidget {
  const _StartButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_StartButton> createState() => _StartButtonState();
}

class _StartButtonState extends State<_StartButton> {
  bool _pressed = false;
  bool _busy = false;

  Future<void> _handleTap() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pressed = true;
    });
    unawaited(const HapticsService().closeThud());
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (!mounted) return;
    setState(() => _pressed = false);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.95 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      // minWidth/minHeight (Phase 2): a longer translation widens
      // the plate instead of clipping inside a fixed 120x48 box.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 120, minHeight: 48),
        child: OutlinedButton(
          onPressed: _handleTap,
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: const Color(0xFFFFFFFF),
            side: const BorderSide(color: Color(0xFFFFFFFF), width: 1),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Text(
            context.tr('common.start'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: AppTypography.inter,
              fontSize: 16,
              color: Color(0xFFFFFFFF),
            ),
          ),
        ),
      ),
    );
  }
}
