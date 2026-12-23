import 'package:flutter/foundation.dart';

import 'app_config.dart';

/// Which episode the player has already been introduced to.
///
/// One number, stored as a device flag, and it is the difference between two very
/// different experiences when an update lands:
///
///  * The player finished Episode 1 **before** Episode 2 existed. They have been
///    sitting on a waiting screen that promised Episode 2 for weeks. When the update
///    installs, they must be told it is here — not dropped straight into the first
///    line of the chapter they have been waiting for, with no moment where the thing
///    they were promised turned out to have arrived.
///  * The player installed the app today. Episode 2 has always existed. There is
///    nothing to announce, and a "new episode" screen would be an advertisement for
///    something they already have.
///
/// The first case is the one that only happens once per episode and is easy to get
/// wrong, because it needs memory that is not in the save: the save records what was
/// *finished*, and the question here is what was *installed* at the time.
class EpisodeArrival {
  const EpisodeArrival({
    required this.installed,
    required this.introduced,
  });

  /// The newest episode this build contains.
  final int installed;

  /// The newest episode this device has already been shown the news about.
  /// Null when nothing has been recorded — a fresh install, which is why the
  /// caller must treat "no record" as "already introduced to everything".
  final int? introduced;

  static const String _flag = 'episode_introduced';

  /// Whether the player should be shown the arrival card before play resumes.
  ///
  /// False on a fresh install: there is no record, so nothing to announce. The news
  /// is only news to someone who was already here.
  bool get hasNews => introduced != null && installed > introduced!;

  /// Whether the news is about the chapter the player is standing at the door of.
  bool get newsIsNext => hasNews && installed == introduced! + 1;

  /// The episode the news is about.
  int get newsEpisode => installed;

  /// What to put on the card's heading.
  String get heading => AppConfig.episodeLabel(installed).toUpperCase();

  static int? readIntroduced(Map<String, dynamic>? flags) {
    final Object? raw = flags?[_flag];
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw);
    return null;
  }

  /// Records that this device has been told about [episodeNumber].
  ///
  /// Written on dismissal as well as on display: a card that reappears after the
  /// player has read it is worse than no card at all.
  static Future<void> markIntroduced(
    Future<void> Function(String key, Object? value) write,
    int episodeNumber,
  ) async {
    try {
      await write(_flag, episodeNumber);
    } catch (error) {
      // A flag that cannot be written means the card comes back next launch. That
      // is a cosmetic failure and must never block the player from playing.
      debugPrint('EpisodeArrival: could not record episode $episodeNumber: $error');
    }
  }

  static String get flagKey => _flag;
}
