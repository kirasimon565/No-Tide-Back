/// App-wide identity + episode metadata.
abstract final class AppConfig {
  static const String appName = 'No Tide Back';
  static const String studioName = 'EyesWatching Games';
  static const String packageName = 'com.eyeswatchinggames.no_tide_back';
  static const String tagline = 'HORROR STORY';

  /// DEAD RECKONING (Kai's boat minigame): the bonus chart app on the
  /// phone home catalogue. Default ON; set false to remove the app from
  /// the OS entirely (no drawer entry, no route). The minigame holds no
  /// story flags and writes only its walled `ntb.dead_reckoning.*`
  /// preferences, so hiding it can never strand a save.
  static const bool deadReckoningEnabled = true;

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
  /// 2-5 live here so the UI can name what is coming next; only an episode whose
  /// scripts are in [episodeScripts] is playable, and nothing may offer a chapter
  /// that is not installed yet as if it were.
  ///
  /// Nothing in the UI hardcodes a single episode's title or number: everything
  /// reads from this table.
  static const List<EpisodeInfo> season = <EpisodeInfo>[
    EpisodeInfo(number: 1, title: 'The Contract', achievementId: 'ach_ep1_clear'),
    EpisodeInfo(
      number: 2,
      title: 'Side Effects',
      achievementId: 'ach_ep2_clear',
      // The episode's title card: full-screen cover art for the arrival
      // screen, title and key art baked in. One asset per episode.
      coverAsset: 'assets/images/cover_ep2.jpg',
      // Where Episode 1 left the player, in the arrival card's own voice.
      recap: 'You reached Sector Four just as its relay began to fail. '
          'Beatrice is keeping something about the contract close to her '
          'chest, and whatever she is hiding, the island is already paying '
          'for it.',
    ),
    EpisodeInfo(number: 3, title: 'Low Tide'),
    EpisodeInfo(number: 4, title: 'The Second Body'),
    EpisodeInfo(number: 5, title: 'No Tide Back'),
  ];

  static const int totalEpisodes = 5;

  /// The save slot written when an episode ends, and the one the waiting screen
  /// reads. The name is historical: **every** episode writes here, and the slot's
  /// own `episodeNumber` says which one finished last. Renaming it would orphan
  /// the saves and Firestore documents already under `ep1_complete`, so it is named
  /// once, here, rather than spelled out at each site where it looks episode-1-only.
  static const String completionSlot = 'ep1_complete';
  static const int evidenceGoal = 5;

  /// The newest episode installed in `assets/scripts`.
  ///
  /// **Derived from [episodeScripts], so installing an episode is one edit.**
  /// It used to be a separate constant alongside the file list, which meant two
  /// places to change and a build where the files were there but every screen still
  /// said Episode 1 was the newest thing that exists. The tests fail loudly if the
  /// two ever disagree; this removes the chance.
  static int get currentEpisode =>
      episodeScripts.keys.isEmpty ? 1 : episodeScripts.keys.last;

  /// Whether [episodeNumber]'s scripts are actually installed.
  ///
  /// The gap between "the UI shows this card" and "the files exist" is where an
  /// unopenable chapter would ship, so it is asked as a question rather than
  /// assumed from the season table.
  static bool isInstalled(int episodeNumber) =>
      episodeScripts.containsKey(episodeNumber);

  /// Whether the chapter after the newest installed one is already installed.
  ///
  /// Distinct from [nextEpisode], which answers "what is coming" from the season
  /// table whether or not it exists. This asks the only question the hand-off
  /// cares about: is there somewhere to send the player *now*.
  static bool get hasNextEpisode => hasInstalledAfter(currentEpisode);

  /// Whether anything follows [episodeNumber] ***and*** it is installed.
  static bool hasInstalledAfter(int episodeNumber) =>
      isInstalled(episodeNumber + 1);

  static EpisodeInfo episode(int number) => season.firstWhere(
        (EpisodeInfo e) => e.number == number,
        orElse: () => season.first,
      );

  /// e.g. `Episode 1: The Contract`.
  static String episodeLabel(int number) {
    final EpisodeInfo e = episode(number);
    return 'Episode ${e.number}: ${e.title}';
  }

  /// **The newest installed episode**, not the one the player is in.
  ///
  /// It reads like "the player's episode" and was used as if it were, which would
  /// print the wrong chapter on the waiting screen and the end report the day a
  /// second episode ships. Anything about where the player is reads
  /// `playerEpisode` on the game state.
  /// Whether the player has reached the end of everything that is installed.
  ///
  /// The distinction that matters at the title screen: a save on an episode's
  /// `@end_scene` whose successor is installed is **not** the end of the season — it
  /// is the player's cue to keep going, and the game hands them over. Only when
  /// nothing follows does the ending mean "wait here".
  static bool isEndOfInstalledSeason({
    required int? episodeNumber,
    required bool episodeComplete,
  }) =>
      episodeComplete &&
      episodeNumber == currentEpisode &&
      !hasNextEpisode;

  static String get episodeTitle => episodeLabel(currentEpisode);

  /// The episode after [number]; `null` on the season finale.
  static EpisodeInfo? episodeAfter(int number) =>
      number < totalEpisodes ? episode(number + 1) : null;

  /// The episode after the newest installed one — what is *coming*, from the
  /// player's point of view outside a run.
  static EpisodeInfo? get nextEpisode => episodeAfter(currentEpisode);

  static String get nextEpisodeTitle => titleForAfter(currentEpisode);

  /// The title shown for whatever follows [number], or SEASON FINALE.
  static String titleForAfter(int number) {
    final EpisodeInfo? next = episodeAfter(number);
    return next == null
        ? 'SEASON FINALE'
        : 'Episode ${next.number}: ${next.title}';
  }

  /// Where each installed episode's scripts begin.
  ///
  /// One list, read by the parser and by everything that needs to know whether
  /// another episode exists. Episode 2 means appending its files here and
  /// nothing else — the offset in [episodeStartPart] is what keeps part numbers
  /// honest when a later episode is inserted, rather than shifting every save
  /// made against the earlier ones.
  ///
  /// Part numbers are global across the season (Episode 1 is parts 1-4), which is
  /// what the save, the script's own `@set current_part` and the "Ep 1 • Part 3"
  /// label all assume.
  static const Map<int, List<String>> episodeScripts = <int, List<String>>{
    1: <String>[
      'assets/scripts/episode_01_part_1.ntb',
      'assets/scripts/episode_01_part_2.ntb',
      'assets/scripts/episode_01_part_3.ntb',
      'assets/scripts/episode_01_part_4.ntb',
    ],
    2: <String>[
      'assets/scripts/episode_02_part_1.ntb',
      'assets/scripts/episode_02_part_2.ntb',
      'assets/scripts/episode_02_part_3.ntb',
      'assets/scripts/episode_02_part_4.ntb',
    ],
  };

  /// Global part number of the first file of [episodeNumber].
  static int episodeStartPart(int episodeNumber) =>
      startPartIn(episodeScripts, episodeNumber);

  /// [episodeStartPart] against an arbitrary table.
  ///
  /// The season is a constant, so the only way to exercise the hand-off from one
  /// episode to the next before the next episode exists is to hand it a season
  /// that has two. Same code, fixture table.
  static int startPartIn(Map<int, List<String>> table, int episodeNumber) {
    int start = 1;
    for (final int episode in table.keys) {
      if (episode >= episodeNumber) break;
      start += table[episode]!.length;
    }
    return start;
  }

  /// Every installed script, in play order.
  static List<String> get allScripts => <String>[
        for (final int episode in episodeScripts.keys)
          ...episodeScripts[episode]!,
      ];

  /// Localized script files, keyed by language code then episode number.
  ///
  /// A locale file set is a transcreation of the EN canonical in
  /// [episodeScripts]: identical node ids, order, speakers, delays, choice
  /// graph, costs, trust deltas, flags and media refs — only display text
  /// differs. That structural parity is enforced in CI by
  /// `tool/script_parity.py`. An episode with no entry for a language falls
  /// back to its EN files, so a partial localization is safe to ship.
  static const Map<String, Map<int, List<String>>> localizedEpisodeScripts =
      <String, Map<int, List<String>>>{
    'de': <int, List<String>>{
      1: <String>[
        'assets/scripts/episode_01_part_1.de.ntb',
        'assets/scripts/episode_01_part_2.de.ntb',
        'assets/scripts/episode_01_part_3.de.ntb',
        'assets/scripts/episode_01_part_4.de.ntb',
      ],
      2: <String>[
        'assets/scripts/episode_02_part_1.de.ntb',
        'assets/scripts/episode_02_part_2.de.ntb',
        'assets/scripts/episode_02_part_3.de.ntb',
        'assets/scripts/episode_02_part_4.de.ntb',
      ],
    },
    'fr': <int, List<String>>{
      1: <String>[
        'assets/scripts/episode_01_part_1.fr.ntb',
        'assets/scripts/episode_01_part_2.fr.ntb',
        'assets/scripts/episode_01_part_3.fr.ntb',
        'assets/scripts/episode_01_part_4.fr.ntb',
      ],
      2: <String>[
        'assets/scripts/episode_02_part_1.fr.ntb',
        'assets/scripts/episode_02_part_2.fr.ntb',
        'assets/scripts/episode_02_part_3.fr.ntb',
        'assets/scripts/episode_02_part_4.fr.ntb',
      ],
    },
  };

  /// Every installed script, in play order, for [languageCode]. Episodes
  /// without a localization in that language use the EN canonicals.
  static List<String> allScriptsForLocale(String languageCode) => <String>[
        for (final int episode in episodeScripts.keys)
          ...(localizedEpisodeScripts[languageCode]?[episode] ??
              episodeScripts[episode]!),
      ];

  /// The episode that owns global [partNumber].
  static int episodeForPart(int partNumber) =>
      episodeForPartIn(episodeScripts, partNumber);

  /// [episodeForPart] against an arbitrary table; see [startPartIn].
  static int episodeForPartIn(Map<int, List<String>> table, int partNumber) {
    int start = 1;
    for (final int episode in table.keys) {
      final int end = start + table[episode]!.length - 1;
      if (partNumber >= start && partNumber <= end) return episode;
      start = end + 1;
    }
    return table.keys.isEmpty ? currentEpisode : table.keys.last;
  }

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
    this.coverAsset,
    this.recap,
  });

  final int number;

  /// Cover photograph for the arrival card ("Episode N is here"), or null to
  /// fall back to the title backdrop. One constant per episode, edited in the
  /// same breath as the season table above.
  final String? coverAsset;

  /// The "previously on" paragraph for the arrival card: where the story left
  /// the player at the end of the previous episode. Null gets a generic line
  /// built from the previous episode's label.
  final String? recap;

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
/// an episode, and which thread their last conversation lives in.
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
  /// In-story time each episode ends on, keyed by episode number.
  ///
  /// One constant served every episode, so the screen after Episode 2 would have
  /// said 01:03 AM — the time Episode 1 ended. Adding an episode here is the same
  /// edit as installing it, and a test fails when an installed episode has no
  /// entry.
  static const Map<int, String> lastKnownTimeByEpisode = <int, String>{
    1: '01:03 AM',
    2: '10:15 AM',
  };

  static const String lastKnownCoordinates = '50 MILES OFFSHORE';

  static const String relayBanner = 'SECTOR FOUR RELAY: OFFLINE';
  static const String relayBannerDetail = 'AWAITING SIGNAL RESTORATION';

  /// Studio follow link used by the waiting screen.
  static const String studioFollowUrl = 'https://linktr.ee/eyeswatchinggames';

  /// The time the given episode ended on; Episode 1's time as the fallback so a
  /// save with no episode number still shows a sentence.
  static String lastKnownTimeFor(int episodeNumber) =>
      lastKnownTimeByEpisode[episodeNumber] ?? lastKnownTimeByEpisode[1]!;

  /// Where everyone was left at the end of each episode.
  static const Map<int, List<CharacterStatus>> statusByEpisode =
      <int, List<CharacterStatus>>{
    1: lastKnownStatus,
    2: lastKnownStatusEp2,
  };

  /// The status cards for the given episode, falling back to Episode 1's.
  static List<CharacterStatus> statusFor(int episodeNumber) =>
      statusByEpisode[episodeNumber] ?? lastKnownStatus;

  /// Episode 1's cards, kept as the fallback above.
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

  /// Episode 2's cards: the harbour reached and the signal frozen mid-typing,
  /// Jessica alive but unraised, Kathy still inside Sub-Level B looking for
  /// her, and Chloe at home with someone at the door.
  static const List<CharacterStatus> lastKnownStatusEp2 = <CharacterStatus>[
    CharacterStatus(
      characterId: 'beatrice',
      names: 'Beatrice · Abigail · Maya',
      location: 'THE HARBOUR',
      condition: 'SIGNAL LOST',
      signal: 'lost',
      threadId: 'group_island',
    ),
    CharacterStatus(
      characterId: 'jessica',
      names: 'Jessica',
      location: 'SUB-LEVEL B',
      condition: 'ALIVE — UNREACHABLE',
      signal: 'unreachable',
      threadId: 'dm_jessica',
    ),
    CharacterStatus(
      characterId: 'kathy',
      names: 'Kathy',
      location: 'SUB-LEVEL B',
      condition: 'SIGNAL LOST',
      signal: 'lost',
      threadId: 'dm_kathy',
    ),
    CharacterStatus(
      characterId: 'kai',
      names: 'Captain Kai',
      location: 'THE HARBOUR',
      condition: 'STANDING BY',
      signal: 'standing_by',
      threadId: 'dm_kai',
      isLocked: false,
    ),
    CharacterStatus(
      characterId: 'mom',
      names: 'Mom & Chloe',
      location: 'AT HOME',
      condition: 'UNAWARE',
      signal: 'unreachable',
      threadId: 'dm_mom',
      isLocked: false,
    ),
  ];
}
