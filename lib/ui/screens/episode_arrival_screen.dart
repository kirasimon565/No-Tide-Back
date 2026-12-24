import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../widgets/cinematic_episode_widgets.dart';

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
/// Styled as a title card, like the other three transition screens: chapter
/// number in cyan, the episode's name, its cover photograph, and the "previously
/// on" paragraph that puts the player back where the last episode left them.
class EpisodeArrivalScreen extends StatelessWidget {
  const EpisodeArrivalScreen({
    required this.episodeNumber,
    required this.onBegin,
    this.clearedEpisode,
    super.key,
  });

  final int episodeNumber;

  /// Called when the player is done reading. The caller dismisses and continues.
  final VoidCallback onBegin;

  /// The chapter they finished last, if the save knows. Kept for the callers
  /// that pass it; the recap text now comes from the episode's own data
  /// ([EpisodeInfo.recap]) so the card cannot drift from the story.
  final int? clearedEpisode;

  @override
  Widget build(BuildContext context) {
    final EpisodeInfo info = AppConfig.episode(episodeNumber);
    return Scaffold(
      backgroundColor: CinematicEpisode.bg,
      body: Stack(
        children: <Widget>[
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              // The block scrolls and the button does not. At 320x640 a chapter
              // line, a two-line title, a 16:9 cover and a recap paragraph is
              // taller than the screen, and a Column with Spacers overflows
              // instead of shrinking — which the 320dp smoke test catches,
              // correctly. This is the card a player reads once at the start of
              // a chapter; it must survive a small phone.
              child: Column(
                children: <Widget>[
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: <Widget>[
                          const SizedBox(height: 30),
                          Text(
                            'CHAPTER $episodeNumber',
                            textAlign: TextAlign.center,
                            style: CinematicEpisode.display(
                              13,
                              CinematicEpisode.cyan,
                              letterSpacing: 3,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            info.label.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: CinematicEpisode.display(
                              25,
                              CinematicEpisode.white,
                              letterSpacing: 1,
                              height: 1.2,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 24),
                          _cover(info),
                          const SizedBox(height: 26),
                          Text(
                            'PREVIOUSLY ON NO TIDE BACK',
                            style: CinematicEpisode.display(
                              11,
                              CinematicEpisode.greyLight,
                              letterSpacing: 2.6,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _recap(info),
                            style: CinematicEpisode.body(
                              14,
                              CinematicEpisode.greyLight,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CinematicOutlineButton(
                    label: 'CONTINUE THE STORY',
                    onPressed: onBegin,
                  ),
                ],
              ),
            ),
          ),
          const Positioned.fill(child: FilmGrainOverlay()),
        ],
      ),
    );
  }

  /// The episode's cover photograph: 16:9, ninety percent of the card's width,
  /// sitting in a soft drop shadow like a keycard slid onto the table.
  Widget _cover(EpisodeInfo info) {
    final String asset = info.coverAsset ?? AssetCatalog.titleBackground;
    return FractionallySizedBox(
      widthFactor: 0.9,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0xB3000000),
                blurRadius: 28,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset(
              asset,
              fit: BoxFit.cover,
              errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                  const ColoredBox(color: CinematicEpisode.panel),
            ),
          ),
        ),
      ),
    );
  }

  String _recap(EpisodeInfo info) {
    if (info.recap != null) return info.recap!;
    final int previous = episodeNumber - 1;
    if (previous >= 1) {
      return 'When we last left them, at the end of '
          '${AppConfig.episodeLabel(previous)}, the relay was already dark '
          'and everyone on Sector Four was waiting to see what surfaced next.';
    }
    return 'The story begins where the last broadcast left off.';
  }
}
