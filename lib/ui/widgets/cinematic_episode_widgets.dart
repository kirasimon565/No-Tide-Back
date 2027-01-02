import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'common_widgets.dart';

/// The one visual language shared by the four episode-transition screens
/// (loader, arrival, end cliffhanger, waiting hub).
///
/// These screens sit *outside* the phone OS: no status bars, no phone chrome,
/// no app-like headers. Pure black, a whisper of film grain, movie-title-card
/// typography (Michroma, never cursive), and three accents with fixed meanings:
/// cyan = new/available, red = offline/lost, green = completed.
abstract final class CinematicEpisode {
  static const Color bg = Color(0xFF000000);
  static const Color panel = Color(0xFF1C1C1E);
  static const Color cyan = Color(0xFF00E5FF);
  static const Color red = Color(0xFFFF3B30);
  static const Color green = Color(0xFF34C759);
  static const Color amber = Color(0xFFFFCC00);
  static const Color grey = Color(0xFF8E8E93);
  static const Color greyLight = Color(0xFFB0B0B0);
  static const Color white = Color(0xFFFFFFFF);

  /// Michroma — the title-card face. [AppTypography.mono] is the same string.
  static const String displayFamily = AppTypography.display;

  /// The machine voice for statuses and counts.
  static const String monoFamily = 'JetBrainsMono';

  static TextStyle display(
    double size,
    Color color, {
    double letterSpacing = 1.2,
    double height = 1.25,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontSize: size,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontWeight: weight,
    );
  }

  static TextStyle body(
    double size,
    Color color, {
    FontWeight weight = FontWeight.w400,
    double height = 1.45,
    FontStyle style = FontStyle.normal,
  }) {
    return TextStyle(
      fontFamily: AppTypography.inter,
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
      fontStyle: style,
    );
  }

  static TextStyle mono(
    double size,
    Color color, {
    double letterSpacing = 0.4,
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontSize: size,
      color: color,
      letterSpacing: letterSpacing,
      fontWeight: weight,
    );
  }
}

/// A seamless dark-noise tile laid over the black, so the four transition
/// screens share one photographic skin instead of four flat fills.
///
/// The tile itself is mostly transparent (white speckle at low alpha), so the
/// [opacity] here is a volume knob, not the final strength.
class FilmGrainOverlay extends StatelessWidget {
  const FilmGrainOverlay({this.opacity = 0.5, super.key});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: AssetImage('assets/images/film_grain.png'),
              repeat: ImageRepeat.repeat,
            ),
          ),
        ),
      ),
    );
  }
}

/// The unified transition button: 1px cyan outline, transparent fill, 4px
/// corners, 18px white uppercase title-card lettering. Full width; the label
/// scales down rather than wrapping on the narrowest phones.
class CinematicOutlineButton extends StatelessWidget {
  const CinematicOutlineButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: CinematicEpisode.white,
          side: const BorderSide(color: CinematicEpisode.cyan, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: CinematicEpisode.display(
              18,
              CinematicEpisode.white,
              letterSpacing: 1.6,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

/// One person's last known whereabouts, after a grouped status
/// (`Beatrice · Abigail · Maya`) has been split into individuals.
class _StatusEntry {
  const _StatusEntry({
    required this.name,
    required this.location,
    required this.characterId,
    required this.threadId,
  });

  final String name;
  final String location;
  final String characterId;
  final String? threadId;
}

/// The clean two-column cast grid used by both the end cliffhanger and the
/// waiting hub: 32px avatar, 14px white name, 12px grey location. Tapping a
/// person with a thread opens their log, read-only, exactly as the old status
/// cards did.
class EpisodeStatusGrid extends StatelessWidget {
  const EpisodeStatusGrid({
    required this.statuses,
    required this.onOpenThread,
    super.key,
  });

  final List<CharacterStatus> statuses;
  final ValueChanged<String> onOpenThread;

  List<_StatusEntry> _expand() {
    final List<_StatusEntry> entries = <_StatusEntry>[];
    for (final CharacterStatus status in statuses) {
      for (final String raw in status.names.split('·')) {
        final String name = raw.trim();
        if (name.isEmpty) continue;
        entries.add(
          _StatusEntry(
            name: name,
            location: status.location,
            characterId: _guessId(name, status.characterId),
            threadId: status.threadId,
          ),
        );
      }
    }
    return entries;
  }

  /// `Captain Kai` files under `kai`; everyone else under their first name,
  /// which is also their id in the cast directory.
  static String _guessId(String name, String fallback) {
    final List<String> tokens = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z ]'), '')
        .split(' ')
        .where((String t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return fallback;
    return tokens.last;
  }

  @override
  Widget build(BuildContext context) {
    final List<_StatusEntry> entries = _expand();
    final List<Widget> rows = <Widget>[];
    for (int i = 0; i < entries.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 20));
      final _StatusEntry left = entries[i];
      final _StatusEntry? right =
          i + 1 < entries.length ? entries[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: _StatusItem(entry: left, onOpenThread: onOpenThread)),
            const SizedBox(width: 14),
            Expanded(
              child: right == null
                  ? const SizedBox.shrink()
                  : _StatusItem(entry: right, onOpenThread: onOpenThread),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows,
    );
  }
}

class _StatusItem extends StatelessWidget {
  const _StatusItem({required this.entry, required this.onOpenThread});

  final _StatusEntry entry;
  final ValueChanged<String> onOpenThread;

  @override
  Widget build(BuildContext context) {
    final String? threadId = entry.threadId;
    return GestureDetector(
      onTap: threadId == null ? null : () => onOpenThread(threadId),
      behavior: HitTestBehavior.opaque,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CharacterAvatar(
            assetPath: AssetCatalog.avatar(entry.characterId),
            size: 32,
            label: entry.name,
            accent: AppColors.forCharacter(entry.characterId),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CinematicEpisode.body(
                    14,
                    CinematicEpisode.white,
                    weight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.location,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: CinematicEpisode.body(
                    12,
                    CinematicEpisode.grey,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
