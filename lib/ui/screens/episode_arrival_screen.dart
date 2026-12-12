import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_colors.dart';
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

  /// The chapter they finished last, if the save knows. Used for the one line that
  /// makes this feel like a story continuing rather than a patch note.
  final int? clearedEpisode;

  @override
  Widget build(BuildContext context) {
    final EpisodeInfo info = AppConfig.episode(episodeNumber);
    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 0, 30, 26),
          // The block scrolls and the button does not. At 320x640 a 40pt title, a
          // four-line heading and a two-paragraph body is taller than the screen,
          // and a Column with Spacers overflows instead of shrinking - which the
          // 320dp smoke test catches, correctly. This is the card a player reads
          // once at the start of a chapter; it must survive a small phone.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SizedBox(height: 40),
                  Text(
                    'THE NEXT CHAPTER IS HERE',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 13,
                      letterSpacing: 3.6,
                      color: AppColors.accentTide,
                    ),
                  ),
                  const SizedBox(height: 16),
                  // The heading is the season's own name for it, so this screen cannot
                  // promise an episode the build does not contain.
                  Text(
                    'Episode ${info.number}',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 16,
                      letterSpacing: 5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    info.title.toUpperCase(),
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 40,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    height: 1,
                    color: AppColors.accentTide.withValues(alpha: 0.4),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    _body(clearedEpisode),
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 16,
                      height: 1.6,
                      color: AppColors.textSecondary,
                    ),
                  ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onBegin,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accentTide,
                    side: const BorderSide(color: AppColors.accentTide),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  child: Text(
                    'CONTINUE THE STORY',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 15,
                      letterSpacing: 2.6,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _body(int? cleared) {
    final String where = cleared == null || cleared < 1
        ? 'you were'
        : 'you were left at the end of Episode $cleared';
    return 'You are picking up exactly where $where, with everyone still '
        'where you left them, every file you filed still in the case, and '
        'everyone still remembering what you did.\n\n'
        'Nothing you own has changed.';
  }
}
