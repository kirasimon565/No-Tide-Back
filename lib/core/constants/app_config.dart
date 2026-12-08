/// App-wide identity + episode metadata.
abstract final class AppConfig {
  static const String appName = 'No Tide Back';
  static const String studioName = 'EyesWatching Games';
  static const String packageName = 'com.eyeswatchinggames.no_tide_back';
  static const String tagline = 'HORROR STORY';

  /// The one version string the UI displays.
  ///
  /// Baked in at build time from the repository-root `VERSION` file by
  /// `tool/build.sh` (`--dart-define=NTB_VERSION=…`), so publishing a release
  /// means editing `VERSION` and nothing else. Falls back to the pubspec
  /// version so a plain `flutter run` is never blank.
  static const String version = String.fromEnvironment(
    'NTB_VERSION',
    defaultValue: '1.0.0',
  );

  /// The season. This is an episodic game: five episodes are the format, not a
  /// backlog, and each one is a finished chapter that ends on its own turn.
  ///
  /// Episode 1 ships today and the rest arrive as updates. Titles for episodes
  /// 2-5 live here so the UI can name what is coming next; `currentEpisode`
  /// below is the only one the UI may treat as playable, and nothing may offer
  /// a chapter that is not installed yet as if it were.
  ///
  /// Nothing in the UI hardcodes a single episode's title or number: everything
  /// reads from this table.
  static const List<EpisodeInfo> season = <EpisodeInfo>[
    EpisodeInfo(number: 1, title: 'The Contract', achievementId: 'ach_ep1_clear'),
    EpisodeInfo(number: 2, title: 'Side Effects'),
    EpisodeInfo(number: 3, title: 'Low Tide'),
    EpisodeInfo(number: 4, title: 'The Second Body'),
    EpisodeInfo(number: 5, title: 'No Tide Back'),
  ];

  static const int totalEpisodes = 5;
  static const int evidenceGoal = 5;

  /// Episode currently installed in `assets/scripts` (Episode 1 is the only
  /// one shipped so far). Used for end-of-episode copy and achievements.
  static const int currentEpisode = 1;

  static EpisodeInfo episode(int number) => season.firstWhere(
        (EpisodeInfo e) => e.number == number,
        orElse: () => season.first,
      );

  /// e.g. `Episode 1: The Contract`.
  static String episodeLabel(int number) {
    final EpisodeInfo e = episode(number);
    return 'Episode ${e.number}: ${e.title}';
  }

  static String get episodeTitle => episodeLabel(currentEpisode);

  /// The episode after the one just finished; `null` on the season finale.
  static EpisodeInfo? get nextEpisode =>
      currentEpisode < totalEpisodes ? episode(currentEpisode + 1) : null;

  static String get nextEpisodeTitle =>
      nextEpisode == null
          ? 'SEASON FINALE'
          : 'Episode ${nextEpisode!.number}: ${nextEpisode!.title}';

  /// Character trust bars shown on the episode end screen.
  static const List<String> trustCharacters = <String>[
    'jessica',
    'beatrice',
    'abigail',
    'maya',
    'kathy',
    'kai',
  ];

  static const Map<String, String> characterNames = <String, String>{
    'jessica': 'Jessica',
    'beatrice': 'Beatrice',
    'abigail': 'Abigail',
    'maya': 'Maya',
    'kathy': 'Kathy',
    'kai': 'Captain Kai',
  };

  /// Trust scale for the end-of-episode bars.
  static const int maxTrust = 12;
}

/// One entry in the season table.
final class EpisodeInfo {
  const EpisodeInfo({
    required this.number,
    required this.title,
    this.achievementId,
  });

  final int number;

  /// Episode title without the "Episode N:" prefix.
  final String title;

  /// Achievement unlocked when this episode is cleared, if one exists.
  final String? achievementId;

  bool get isShipped => true;

  /// e.g. `Episode 3: Low Tide`.
  String get label => 'Episode $number: $title';
}

/// Firestore field names — single source of truth for the cloud schema.
abstract final class FirestoreFields {
  static const String coins = 'coins';
  static const String multimediaUnlocked = 'multimediaUnlocked';
  static const String profile = 'profile';
  static const String activeSave = 'activeSave';
  static const String saves = 'saves';
  /// players/{uid}/messages/{threadId} — the chat the player has already seen.
  ///
  /// The save carries the script pointer, but not the conversation: without
  /// this, a reinstall restored the position and replayed the episode from
  /// there instead of showing the history. Deliberately a subcollection, not a
  /// field on the player document (1 MiB limit, and the island group alone is
  /// ~160 KiB).
  static const String messages = 'messages';
  static const String achievements = 'achievements';
  static const String updatedAt = 'updatedAt';
  static const String createdAt = 'createdAt';
  static const String hasSeenIntro = 'hasSeenIntro';
  /// Array of purchased skus, appended on every successful payment so an
  /// entitlement survives even if the boolean/coin fields are reset.
  static const String unlockedEntitlements = 'unlockedEntitlements';
}

/// Screen 9 (waiting screen) content: where each character was left at the end of
/// Episode 1, and which thread their last conversation lives in.
///
/// Kept in one place so Episode 2 can replace it without touching the UI.
class CharacterStatus {
  const CharacterStatus({
    required this.characterId,
    required this.names,
    required this.location,
    required this.condition,
    required this.signal,
    this.threadId,
    this.isLocked = true,
  });

  /// Matches the `character=` ids in the scripts (`kai`, `mom`, ...).
  final String characterId;

  /// Grouped cast that shares a location (e.g. the three locked in Suite A-2).
  final String names;

  /// Where they were left.
  final String location;

  /// One short line of state, e.g. `SIGNAL LOST`.
  final String condition;

  /// Signal glyph shown on the card: `lost`, `severed`, `unreachable`,
  /// `standing_by`, `safe`.
  final String signal;

  /// Thread that still holds their Episode 1 conversation, if any.
  final String? threadId;

  /// True when the player cannot reach them (drives the crimson treatment).
  final bool isLocked;

  String get initial => names.substring(0, 1).toUpperCase();
}

abstract final class EpisodeWaitConfig {
  /// In-story time the episode ended on.
  static const String lastKnownTime = '01:03 AM';
  static const String lastKnownCoordinates = '50 MILES OFFSHORE';

  static const String relayBanner = 'SECTOR FOUR RELAY: OFFLINE';
  static const String relayBannerDetail = 'AWAITING SIGNAL RESTORATION';

  /// Studio follow link used by the waiting screen.
  static const String studioFollowUrl = 'https://linktr.ee/eyeswatchinggames';

  static const List<CharacterStatus> lastKnownStatus = <CharacterStatus>[
    CharacterStatus(
      characterId: 'beatrice',
      names: 'Beatrice · Abigail · Maya',
      location: 'LOCKED IN SUITE A-2',
      condition: 'SIGNAL LOST',
      signal: 'lost',
      threadId: 'group_island',
    ),
    CharacterStatus(
      characterId: 'jessica',
      names: 'Jessica',
      location: 'SUB-LEVEL B',
      condition: 'CONNECTION SEVERED',
      signal: 'severed',
      threadId: 'dm_jessica',
    ),
    CharacterStatus(
      characterId: 'kathy',
      names: 'Kathy',
      location: 'SUB-LEVEL B ELEVATOR',
      condition: 'UNREACHABLE',
      signal: 'unreachable',
      threadId: 'dm_kathy',
    ),
    CharacterStatus(
      characterId: 'kai',
      names: 'Captain Kai',
      location: 'ANCHORED OFF SOUTH COVE',
      condition: 'STANDING BY',
      signal: 'standing_by',
      threadId: 'dm_kai',
      isLocked: false,
    ),
    CharacterStatus(
      characterId: 'mom',
      names: 'Mom & Chloe',
      location: 'SAFE AT HOME',
      condition: 'UNAWARE',
      signal: 'safe',
      threadId: 'dm_mom',
      isLocked: false,
    ),
  ];
}
