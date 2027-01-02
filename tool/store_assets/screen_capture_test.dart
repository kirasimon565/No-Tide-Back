// Captures the REAL screens for the Google Play listing.
//
// Not a test: a renderer, run from .github/workflows/store-assets.yml. It mounts
// the actual screens the player gets - ChatRoomScreen, PhoneInboxScreen,
// EvidenceVaultScreen, TerminalScreen, CharacterProfileScreen - against a
// seeded local mirror, so the store shows the app rather than a mockup of it.
//
// Everything here exists to get round one fact of the Flutter test host: async
// work never completes inside testWidgets. Fonts, image art and rasterisation
// therefore all run through tester.runAsync.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/app.dart' show buildNoTideBackTheme;
import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/phone_os.dart' show HsvAccent;
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/providers/app_providers.dart'
    show AuthUserInfo, NtbParserResult, authUserProvider, gameStoreProvider, ntbProgramProvider;
import 'package:no_tide_back/providers/auth_store_provider.dart' show EconomyNotifier, PlayerEconomyState, economyProvider;
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/ui/widgets/notification_banner.dart'
    show NotificationBannerHost;
import 'package:no_tide_back/providers/interests_provider.dart';
import 'package:no_tide_back/providers/episode_wait_provider.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/providers/language_provider.dart';
import 'package:no_tide_back/providers/phone_os_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/ui/screens/blue_lab_screen.dart';
import 'package:no_tide_back/ui/screens/notes_screen.dart';
import 'package:no_tide_back/ui/screens/splash_auth_screen.dart';
import 'package:no_tide_back/ui/screens/character_profile_screen.dart';
import 'package:no_tide_back/ui/screens/chat_room_screen.dart';
import 'package:no_tide_back/ui/screens/dead_reckoning_screen.dart';
import 'package:no_tide_back/ui/screens/evidence_vault_screen.dart';
import 'package:no_tide_back/ui/screens/terminal_screen.dart';
import 'package:no_tide_back/ui/screens/phone_home_screen.dart';
import 'package:no_tide_back/ui/screens/phone_inbox_screen.dart';
import 'package:no_tide_back/ui/screens/player_setup_screen.dart';
import 'package:no_tide_back/ui/screens/episode_arrival_screen.dart';
import 'package:no_tide_back/services/game_store.dart';
import 'package:no_tide_back/ui/widgets/store_modal_sheet.dart';
import 'package:no_tide_back/ui/widgets/localized_image_overlay.dart';
import '../../test/stub_firebase.dart';
import 'package:no_tide_back/ui/widgets/subtitle_overlay.dart';
import 'package:no_tide_back/ui/widgets/media_viewer_overlay.dart'
    show AudioWaveformBubble;
import 'package:no_tide_back/ui/screens/episode_download_screen.dart';
import 'package:no_tide_back/ui/screens/language_picker_screen.dart';
import 'package:no_tide_back/ui/screens/episode_end_screen.dart';
import 'package:no_tide_back/ui/screens/episode_waiting_screen.dart';
import 'package:no_tide_back/ui/screens/customize_screen.dart';
import 'package:no_tide_back/ui/screens/player_profile_screen.dart';
import 'package:no_tide_back/ui/screens/settings_screen.dart';
import 'package:no_tide_back/ui/screens/store_screen.dart';

const Size _logical = Size(360, 640);
const double _pixelRatio = 3.0;
const Size _raster = Size(1080, 1920);
const String _outDir = 'store_assets/generated';

// ---------------------------------------------------------------------------
// Host
// ---------------------------------------------------------------------------

Future<void> _loadFonts() async {
  const Map<String, List<String>> families = <String, List<String>>{
    'Michroma': <String>['assets/fonts/Michroma-Regular.ttf'],
    'Inter': <String>[
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
      'assets/fonts/Inter-Bold.ttf',
      'assets/fonts/Inter-Italic.ttf',
    ],
    'Caveat': <String>['assets/fonts/Caveat-Variable.ttf'],
    'JetBrainsMono': <String>[
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Bold.ttf',
    ],
    'Merriweather': <String>[
      'assets/fonts/Merriweather-Regular.ttf',
      'assets/fonts/Merriweather-Bold.ttf',
      'assets/fonts/Merriweather-Italic.ttf',
      'assets/fonts/Merriweather-BoldItalic.ttf',
    ],
  };
  // The icon font matters more than it sounds: every bit of real chrome - the
  // bottom navigator, the back arrow, the coin badge - is an Icons.* glyph, and
  // the test host substitutes a placeholder that draws an empty square. The
  // workflow copies MaterialIcons out of the Flutter SDK to this path first.
  const String iconFont = 'build/material_fonts/MaterialIcons-Regular.otf';
  if (!File(iconFont).existsSync()) {
    fail('$iconFont is missing - every icon would render as a box');
  }
  final FontLoader icons = FontLoader('MaterialIcons')
    ..addFont(
      Future<ByteData>.value(
        ByteData.sublistView(File(iconFont).readAsBytesSync()),
      ),
    );
  await icons.load();

  for (final MapEntry<String, List<String>> entry in families.entries) {
    final FontLoader loader = FontLoader(entry.key);
    for (final String path in entry.value) {
      final File file = File(path);
      if (!file.existsSync()) fail('missing bundled font $path');
      loader.addFont(
        Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  }
}

/// The app's real theme, so screens wear the same shape in the store as on the
/// phone. No MaterialApp: each capture is the screen itself, edge to edge.
Widget _host(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

/// Forces the multimedia pack locked, so a capture can show a genuinely
/// empty Case File: the harness economy otherwise owns the pack and the
/// bonus archive fills the board before any seeding happens.
class _LockedEconomyNotifier extends EconomyNotifier {
  @override
  PlayerEconomyState build() =>
      const PlayerEconomyState(multimediaUnlocked: false);
}

/// Signed-in economy for the splash captures: the splash primary reads
/// "Continue" only once a uid is known, the account has restored and the
/// story has begun (see the splash capture block in main()).
class _SignedInEconomyNotifier extends EconomyNotifier {
  @override
  PlayerEconomyState build() => const _SignedInEconomyState();
}

class _SignedInEconomyState extends PlayerEconomyState {
  const _SignedInEconomyState() : super(multimediaUnlocked: true);

  @override
  bool get isSignedIn => true;
}

/// Signed-in but package-locked economy for the store-sheet captures:
/// the sheet then shows the featured panel's buy state over a real
/// balance, as a player without the pack meets it.
class _StoreSheetEconomyState extends PlayerEconomyState {
  const _StoreSheetEconomyState()
      : super(coins: 120, multimediaUnlocked: false);

  @override
  bool get isSignedIn => true;
}

class _StoreSheetEconomyNotifier extends EconomyNotifier {
  @override
  PlayerEconomyState build() => const _StoreSheetEconomyState();
}

/// Offline GameStore for the store-sheet captures: the sheet watches
/// gameStoreProvider in build, and the real one's constructor touches
/// Firebase, which a widget test cannot provide (same workaround as
/// test/widget_smoke_test.dart's _OfflineGameStore).
class _CaptureGameStore extends GameStore {
  _CaptureGameStore()
      : super(auth: StubFirebaseAuth(), firestore: StubFirestore());

  @override
  Stream<Map<String, dynamic>?> watchPlayer() =>
      Stream<Map<String, dynamic>?>.value(<String, dynamic>{
        'coins': 120,
        'multimediaUnlocked': false,
      });

  @override
  Future<Map<String, dynamic>?> fetchPlayer() async => <String, dynamic>{
        'coins': 120,
        'multimediaUnlocked': false,
      };
}

/// The modal store sheet over a dark backdrop, signed in with coins
/// and the package locked. Locale pinned per capture.
Widget Function(Widget) _storeSheetHost(Locale locale) {
  return (Widget child) => ProviderScope(
        overrides: [
          gameStoreProvider.overrideWithValue(_CaptureGameStore()),
          economyProvider.overrideWith(() => _StoreSheetEconomyNotifier()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildNoTideBackTheme(),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.delegates,
          ],
          home: ColoredBox(color: const Color(0xFF0B0F12), child: child),
        ),
      );
}

/// [_host] with the economy pinned locked (see [_LockedEconomyNotifier]).
Widget _lockedHost(Widget child) {
  return ProviderScope(
    // No explicit type annotation: Riverpod 3 renamed the override type.
    overrides: [
      economyProvider.overrideWith(() => _LockedEconomyNotifier()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

/// Phase 1–2 proof host: the store captures in German, whatever the
/// device locale says. Language and subtitles are pinned by override
/// and the MaterialApp locale follows, exactly as app.dart wires it.
class _GermanLanguage extends LanguageNotifier {
  @override
  Locale build() => const Locale('de');
}

class _SubtitlesOn extends SubtitlesNotifier {
  @override
  bool build() => true;
}

Widget _hostGerman(Widget child) {
  return ProviderScope(
    overrides: [
      languageProvider.overrideWith(() => _GermanLanguage()),
      subtitlesEnabledProvider.overrideWith(() => _SubtitlesOn()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

/// QA pass 3 (French): the same proof host in French, plus locked
/// economy variants so DE/FR Case File empties can be shown.
class _FrenchLanguage extends LanguageNotifier {
  @override
  Locale build() => const Locale('fr');
}

Widget _hostFrench(Widget child) {
  return ProviderScope(
    overrides: [
      languageProvider.overrideWith(() => _FrenchLanguage()),
      subtitlesEnabledProvider.overrideWith(() => _SubtitlesOn()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

/// A host whose MaterialApp locale follows `languageProvider` in real
/// time, mirroring app.dart — the pinned-locale hosts cannot show a
/// mid-session switch, because their chrome was never going to move.
Widget _hostLiveLocale(Widget child) {
  return ProviderScope(
    child: Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildNoTideBackTheme(),
          locale: ref.watch(languageProvider),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.delegates,
          ],
          home: child,
        );
      },
    ),
  );
}

Widget _lockedHostGerman(Widget child) {
  return ProviderScope(
    overrides: [
      economyProvider.overrideWith(() => _LockedEconomyNotifier()),
      languageProvider.overrideWith(() => _GermanLanguage()),
      subtitlesEnabledProvider.overrideWith(() => _SubtitlesOn()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

Widget _lockedHostFrench(Widget child) {
  return ProviderScope(
    overrides: [
      economyProvider.overrideWith(() => _LockedEconomyNotifier()),
      languageProvider.overrideWith(() => _FrenchLanguage()),
      subtitlesEnabledProvider.overrideWith(() => _SubtitlesOn()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

/// Phase 4 proof screen: one shipped document, full-bleed, so the
/// overlay slots can be eyeballed against the baked lines.
class _DocOverlayDemo extends StatelessWidget {
  const _DocOverlayDemo({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: LocalizedImageOverlay(
          imagePath: path,
          child: Image.asset(path, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

/// Phase 3 proof screen: a German voicemail playing low-left in a
/// chat-like frame, its timed captions advancing cue-by-cue beneath
/// it exactly as the bubble + overlay host resolve them. The prepare
/// closures tap play and pump the fake clock to each cue boundary.
class _VoicemailDemo extends ConsumerWidget {
  const _VoicemailDemo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SubtitleFrame? frame = ref.watch(subtitleCaptionProvider);
    final SubtitleCue? cue = frame?.active;
    return Scaffold(
      backgroundColor: const Color(0xFF0D0F12),
      body: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: ColoredBox(color: Color(0xFF0D0F12)),
          ),
          const Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 60, 220),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AudioWaveformBubble(
                    assetPath: 'assets/audio/voice/ep2_jessica_full_voice.mp3',
                    duration: '0:10',
                  ),
                ],
              ),
            ),
          ),
          if (cue != null)
            Positioned.fill(
              child: IgnorePointer(
                child: SubtitleCaption(
                  text: cue.text,
                  speaker: frame!.showSpeaker ? cue.speaker : null,
                  accent: frame.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The last line of each captured conversation, used to open the viewport at
/// the bottom the way the app does.
String lastLineOf(Widget screen) => switch (screen) {
      // The newest seeded line, in whichever language was seeded last: the
      // picture itself is the bottom of the thread when the last line is
      // the photograph's caption-less message.
      ChatRoomScreen(threadId: final String threadId) =>
        _lastLineByThread[threadId] ?? '',
      _ => '',
    };

/// Whether the chat input cursor is in its lit half-cycle: the one
/// fully-opaque Opacity in the tree wrapping a 1x18 box.
bool _cursorIsLit(WidgetTester tester) {
  for (final Opacity opacity
      in tester.widgetList<Opacity>(find.byType(Opacity))) {
    final Widget? child = opacity.child;
    if (opacity.opacity == 1.0 &&
        child is SizedBox &&
        child.width == 1 &&
        child.height == 18) {
      return true;
    }
  }
  return false;
}

/// Seeds four logged crossings + wake routes into Dead Reckoning's
/// walled prefs, so captures show a lived-in chart book (wakes fading
/// by age) instead of a first-morning chart.
class _DrSeededHost extends StatefulWidget {
  const _DrSeededHost({required this.child});

  final Widget child;

  @override
  State<_DrSeededHost> createState() => _DrSeededHostState();
}

class _DrSeededHostState extends State<_DrSeededHost> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_seed());
  }

  Future<void> _seed() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ntb.dead_reckoning.crossings.v1', 4);
    await prefs.setString(
      'ntb.dead_reckoning.wakes.v1',
      _drSeedWakesJson(),
    );
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.child : const SizedBox.shrink();
}

/// Four sailable routes from the cove to the light, bowed differently —
/// the same JSON shape the chart book persists.
String _drSeedWakesJson() {
  double r4(double v) => double.parse(v.toStringAsFixed(4));
  final List<List<List<double>>> runs = <List<List<double>>>[];
  for (int k = 0; k < 4; k++) {
    final List<List<double>> pts = <List<double>>[];
    for (int i = 0; i <= 24; i++) {
      final double t = i / 24;
      double x = 0.08 + (0.90 - 0.08) * t;
      double y = 0.86 + (0.14 - 0.86) * t;
      y += math.sin(t * math.pi * (1.0 + k * 0.6) + k * 1.7) *
          0.07 *
          (1 - t * 0.5);
      x += math.cos(t * math.pi + k * 2.1) * 0.03 * math.sin(t * math.pi);
      pts.add(<double>[
        r4(x.clamp(0.02, 0.98).toDouble()),
        r4(y.clamp(0.02, 0.98).toDouble()),
      ]);
    }
    runs.add(pts);
  }
  return jsonEncode(runs);
}

/// Drives the live notifier into the UI-pass grouping shot: a three-line
/// run from one sender, then two typists stacking over the waveform, and
/// the list parked at its foot. Shared by the EN/DE/FR captures so the
/// only difference between frames is the locale's grammar.
Future<void> _driveGroupingShot(
  WidgetTester tester, {
  required List<String> lines,
}) async {
  final BuildContext context = tester.element(find.byType(ChatRoomScreen));
  final GameStateNotifier notifier =
      ProviderScope.containerOf(context, listen: false)
          .read(gameStateProvider.notifier);
  ChatMessage line(String id, String body, String stamp, int seq) =>
      ChatMessage(
        scriptMessageId: id,
        threadId: 'group_island',
        senderId: 'maya',
        messageType: MessageType.text,
        bodyText: body,
        sequenceOrder: seq,
        inGameTimestamp: stamp,
      );
  notifier.onMessage(line('rev1', lines[0], '2:41 AM', 9901));
  notifier.onMessage(line('rev2', lines[1], '2:42 AM', 9902));
  notifier.onMessage(line('rev3', lines[2], '2:43 AM', 9903));
  notifier.onThreadUpdate('group_island',
      status: ThreadStatus.typing, typingCharacter: 'maya');
  notifier.onThreadUpdate('group_island',
      status: ThreadStatus.typing, typingCharacter: 'abigail');
  // The seeded scroll stops at the old newest line and the run lands
  // below it: park the list at its (new) foot so the three injected
  // bubbles are the ones in frame.
  await tester.pump(const Duration(milliseconds: 120));
  final ScrollableState scrollable =
      tester.state(find.byType(Scrollable).first);
  scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
  await tester.pump(const Duration(milliseconds: 120));
}

/// Diagnostic wrapper: a build exception deep in a capture otherwise
/// surfaces only as the tail of a 600-frame rebuild stack in the CI log,
/// which GitHub's annotations truncate. Naming the capture + headline
/// here makes the failure self-describing in the annotations API.
/// Points the completion slot at Episode 2, so the end-cliffhanger and
/// waiting captures show the current season's cliffhanger instead of the
/// harness seed save's Episode 1. The wait provider re-reads the slot on
/// every build, so a rewrite plus an invalidation is enough.
Future<void> _seedEpisode2Completion() async {
  final IsarService isar = IsarService.instance;
  final GameSaveState? finished = isar.loadSave(AppConfig.completionSlot);
  if (finished == null) return;
  final bool cleared = finished.achievements.contains('ach_ep2_clear');
  if (finished.episodeNumber == 2 && cleared) return;
  await isar.saveGame(
    AppConfig.completionSlot,
    finished.copyWith(
      episodeNumber: 2,
      achievements: cleared
          ? finished.achievements
          : <String>[...finished.achievements, 'ach_ep2_clear'],
    ),
  );
}

Future<void> _capture(
  WidgetTester tester,
  String file,
  Widget screen, {
  Future<void> Function()? prepare,
  bool alignBlinkCursor = false,
  double? logicalHeight,
  Widget Function(Widget)? hostWrapper,
  bool postPreparePumps = true,
  bool runPrepareAsync = true,
}) async {
  try {
    await _captureBody(
      tester,
      file,
      screen,
      prepare: prepare,
      alignBlinkCursor: alignBlinkCursor,
      logicalHeight: logicalHeight,
      hostWrapper: hostWrapper,
      postPreparePumps: postPreparePumps,
      runPrepareAsync: runPrepareAsync,
    );
  } catch (error) {
    // Drain anything the binding also collected, then fail with a short,
    // self-describing message: the raw exception's stack is ~700 rebuild
    // frames, which pushes its own headline out of the CI log tail the
    // workflow promotes to annotations (title=render). A TestFailure's
    // stack is a dozen frames, so the headline stays in the window.
    tester.takeException();
    final List<String> lines = error
        .toString()
        .split('\n')
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty)
        .take(6)
        .toList();
    final String detail =
        (lines.isEmpty ? 'unknown error' : lines.join(' | '))
            .replaceAll('%', '%25');
    // ignore: avoid_print
    print('::error title=capture-$file::CAPTURE $file FAILED: $detail');
    fail('CAPTURE $file FAILED: $detail');
  }
}

Future<void> _captureBody(
  WidgetTester tester,
  String file,
  Widget screen, {
  Future<void> Function()? prepare,
  bool alignBlinkCursor = false,
  double? logicalHeight,
  Widget Function(Widget)? hostWrapper,
  bool postPreparePumps = true,
  bool runPrepareAsync = true,
}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    // The Align loosens the surface-tight constraints pumpWidget
    // imposes, so a header crop can pump the screen in a short box
    // and the boundary itself becomes the strip (no image scaling).
    Align(
      alignment: Alignment.topCenter,
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: _logical.width,
          height: logicalHeight ?? _logical.height,
          child: hostWrapper?.call(screen) ?? _host(screen),
        ),
      ),
    ),
  );
  // Let the screens' own post-frame work run: providers hydrate, the chat
  // scrolls to the newest bubble.
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 260),
      ));
  await tester.pump(const Duration(milliseconds: 120));

  // Open on the newest line, which is where a conversation actually opens.
  // scrollUntilVisible drives the real ListView rather than poking at its
  // controller, and does nothing when the history already fits.
  final Finder newest = find.textContaining(lastLineOf(screen));
  // A screen with no scrollable at all (the Case File's centered empty
  // states) has nowhere to scroll to: the empty-string match above would
  // otherwise drive `Scrollable.first` into a StateError.
  if (newest.evaluate().isNotEmpty &&
      find.byType(Scrollable).evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      newest.first,
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 80,
    );
    await tester.pump(const Duration(milliseconds: 150));
  }

  if (prepare != null) {
    // Animation shots pass runPrepareAsync: false and drive the scene
    // with tester.pump durations in the fake-async zone, where the
    // controllers advance deterministically (real delays inside
    // runAsync leave tickers half-started).
    if (runPrepareAsync) {
      await tester.runAsync(prepare);
    } else {
      await prepare();
    }
    // Shots of a running animation (a mid-pour arc, a burst) opt out:
    // 720ms of settling pumps would fast-forward past the moment.
    if (postPreparePumps) {
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
    }
  }

  if (alignBlinkCursor) {
    // Round 5 chat shot: rest the feed at its newest line so the anchor
    // avatar clears the last bubble (scrollUntilVisible stops as soon
    // as the line is merely on screen), then wait for the input
    // cursor's lit half-cycle — a still caught mid-blink would hide the
    // very cue the shot exists to prove. Bounded: the cycle is 1.6s,
    // so 24 x 100ms steps always land inside a lit window.
    final Finder scrollable = find.byType(Scrollable).first;
    if (scrollable.evaluate().isNotEmpty) {
      final ScrollableState state = tester.state(scrollable);
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 120));
    }
    for (int i = 0; i < 24 && !_cursorIsLit(tester); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // Layout exceptions (a RenderFlex overflow from a too-long localized
  // string) are collected by the binding rather than thrown, so without
  // this drain they surface only as an anonymous rendering failure at
  // the end of the whole test. Name the capture instead.
  final Object? layoutError = tester.takeException();
  if (layoutError != null) {
    final String detail = layoutError
        .toString()
        .split('\n')
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty)
        .take(4)
        .join(' | ')
        .replaceAll('%', '%25');
    // ignore: avoid_print
    print(
      '::error title=overflow-$file::OVERFLOW during capture $file: $detail',
    );
    fail('OVERFLOW during capture $file: $detail');
  }

  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final Uint8List? png = await tester.runAsync<Uint8List?>(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: _pixelRatio);
    expect(image.width, 1080, reason: 'Play wants 1080px wide');
    if (logicalHeight == null) {
      expect(image.height, 1920, reason: 'Play wants 1920px tall (9:16)');
    } else {
      expect(
        image.height,
        (logicalHeight * _pixelRatio).round(),
        reason: 'header crop height',
      );
    }
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  });
  expect(png, isNotNull, reason: 'could not encode $file');
  File('$_outDir/$file.png').writeAsBytesSync(png!, flush: true);
}

// ---------------------------------------------------------------------------
/// Localized script seed -----------------------------------------------
///
/// The capture hosts run the app under one locale (en/de/fr). The seeded
/// history used to be hardcoded English for every host, so the German and
/// French review captures showed localised chrome over English story
/// previews. To keep the listing evidence honest, a non-en host now seeds
/// from the shipped episode-1 script in that host's locale (the German host
/// parses `episode_01_part_*.de.ntb`, the French host `*.fr.ntb`, via
/// `AppConfig.localizedEpisodeScripts`). Episode 2 scripts are covered by
/// the same table if the seed ever moves episodes.
///
/// The walk covers all four parts in play order: `@message` lines, `@image`
/// lines (caption as the bubble text, file as the media), and each
/// `@choice`'s first `@reply` as a player line. Choices carry no chat param
/// in the scripts, so a reply takes the chat of the messages around it -
/// the conversation the interpreter's runtime is in when the choice fires.
///
/// The en host keeps its hand-picked flavour lines verbatim (see the
/// `_groupThreadEn`/`_kaiThreadEn`/`_sisterThreadEn` seeds below), so the
/// English listing captures do not move.

@immutable
class _ScriptLine {
  const _ScriptLine(this.chat, this.sender, this.text, [this.media]);

  final String chat;
  final String? sender;
  final String text;
  final String? media;
}

final Map<String, List<_ScriptLine>> _scriptCache =
    <String, List<_ScriptLine>>{};

String? _senderOrNull(NtbNode node) {
  final String sender = node.param('sender');
  return sender.isEmpty ? null : sender;
}

/// Every display line of episode 1 in [code]'s script files, in play order.
List<_ScriptLine> _scriptLinesFor(String code) {
  final List<_ScriptLine>? cached = _scriptCache[code];
  if (cached != null) return cached;
  final List<String> files = code == 'en'
      ? AppConfig.episodeScripts[1]!
      : AppConfig.localizedEpisodeScripts[code]![1]!;
  final List<_ScriptLine> lines = <_ScriptLine>[];
  String currentChat = '';
  for (int p = 0; p < files.length; p++) {
    final String source = File(files[p]).readAsStringSync();
    final NtbProgram program =
        NtbParser().parseSource(source, partNumber: p + 1);
    for (final NtbNode node in program.instructions) {
      if (node.name == 'message') {
        currentChat = node.param('chat');
        lines.add(_ScriptLine(
          currentChat,
          _senderOrNull(node),
          node.param('text'),
        ));
      } else if (node.name == 'image') {
        currentChat = node.param('chat');
        lines.add(_ScriptLine(
          currentChat,
          _senderOrNull(node),
          node.param('caption'),
          node.param('file'),
        ));
      } else if (node.name == 'choice') {
        for (final NtbNode child in node.children) {
          if (child.name == 'reply') {
            lines.add(_ScriptLine(currentChat, 'player', child.param('text')));
            break;
          }
        }
      }
    }
  }
  _scriptCache[code] = lines;
  return lines;
}

/// Builds one seeded thread from the parsed localized script: the first
/// [take] lines the script gives [chat], in play order. Falls back to the
/// English hand seed when the localized script has no lines for the chat.
List<ChatMessage> _scriptThread(
  String code,
  String chat, {
  String? overrideName,
  int take = 9,
  List<ChatMessage> Function()? fallback,
}) {
  final List<_ScriptLine> scripted = _scriptLinesFor(code)
      .where((_ScriptLine l) => l.chat == chat)
      .take(take)
      .toList();
  if (scripted.isEmpty && fallback != null) return fallback();
  return <ChatMessage>[
    for (final _ScriptLine l in scripted)
      _line(
        l.sender ?? 'system',
        l.text,
        thread: chat,
        media: l.media,
        decrypted: l.media != null,
        overrideName: overrideName,
      ),
  ];
}

// Seeded history
// ---------------------------------------------------------------------------

int _order = 0;

/// Minute offset from 02:00, so every line lands after the one before it. A
/// fixed timestamp made the thread read backwards: the player's reply showed
/// 02:44 above an incoming line stamped 02:43.
int _clock = 0;

String _stamp({bool player = false}) {
  _clock += player ? 1 : 0;
  final int total = 2 * 60 + _clock;
  final int hour = (total ~/ 60) % 24;
  final int minute = total % 60;
  // AM/PM suffix matters: StoryClock.parse (and with it the feed's
  // timestamp clustering) only understands the 12-hour form the app
  // itself stamps with.
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} AM';
}

ChatMessage _line(
  String sender,
  String text, {
  String thread = 'group_island',
  String? media,
  String? caption,
  String? stamp,
  bool encrypted = false,
  bool decrypted = false,
  String? overrideName,
}) {
  _order += 1;
  return ChatMessage(
    scriptMessageId: 'cap_${_order}_$sender',
    threadId: thread,
    senderId: sender,
    messageType: sender == 'player'
        ? MessageType.playerReply
        : (media == null ? MessageType.text : MessageType.image),
    bodyText: text,
    sequenceOrder: _order,
    mediaFile: media,
    mediaCaption: caption,
    inGameTimestamp: stamp ?? _stamp(player: sender == 'player'),
    isEncrypted: encrypted,
    isDecrypted: decrypted,
    senderNameOverride: overrideName,
  );
}

ChatMessage _player(String text, {String thread = 'group_island'}) =>
    _line('player', text, thread: thread);

ChatMessage _system(String text, {String thread = 'group_island'}) =>
    _line('system', text, thread: thread);

/// The first find of part one: Abi's hazmat video, already decrypted, so the
/// thread reads like a player who is three finds into the episode.
List<ChatMessage> _groupThread(String code) => code == 'en'
    ? _groupThreadEn()
    : _scriptThread(code, 'group_island',
        take: 15, fallback: _groupThreadEn);

List<ChatMessage> _groupThreadEn() => <ChatMessage>[
      _line('abigail', "ok I'm in the east treeline. give me a second"),
      _line('maya', 'Abi you are going to get us all killed'),
      _line('abigail', 'I wanted owls. I got nightmares'),
      _line('beatrice', 'Abigail. Get inside. Now.'),
      _player('Abi. send me the clip'),
      _line(
        'abigail',
        'there were two guys in hazmat gear. wheeling a metal gurney toward '
            'Sub-Level B',
      ),
      _line(
        'abigail',
        'someone was strapped to it. thrashing so hard the straps were '
            'rubbing them raw',
      ),
      _system('FILE RECEIVED — img_abigail_candid_deck.jpg (corrupted)'),
      _line(
        'abigail',
        'they have a jammer out there. why would they need a jammer',
        media: 'img_abigail_candid_deck.jpg',
        caption: 'gurney, two figures, Sub-Level B door',
        decrypted: true,
      ),
      _player("I'm on it. give me a minute"),
      _line('jessica', 'the vents in Wing B are leaking gas'),
      _line('maya', "ok that's a little creepy"),
      _line('beatrice', 'Abi, slow down. Are you sure it said Sub-Level B?'),
      _player("she's sure. I'm looking at the frame right now"),
      _line(
        'abigail',
        'there is a woman standing by the keypad. she is not helping. she is '
            'just watching',
      ),
    ];

List<ChatMessage> _kaiThread(String code) => code == 'en'
    ? _kaiThreadEn()
    : _scriptThread(code, 'dm_kai',
        overrideName: 'Captain Kai', take: 9, fallback: _kaiThreadEn);

List<ChatMessage> _kaiThreadEn() => <ChatMessage>[
      _line('kai', "I'm anchored off the south cove. I haven't moved.",
          thread: 'dm_kai', overrideName: 'Captain Kai'),
      _line(
        'kai',
        "I'm looking at the island through my binoculars. All the lights just "
            'went out',
        thread: 'dm_kai',
        overrideName: 'Captain Kai',
      ),
      _line('kai', 'Not one room. All of them.',
          thread: 'dm_kai', overrideName: 'Captain Kai'),
      _player("don't move the boat", thread: 'dm_kai'),
      _line(
        'kai',
        'Two armed guards just walked down to the main pier and chained the '
            'gate',
        thread: 'dm_kai',
        overrideName: 'Captain Kai',
      ),
      _line(
        'kai',
        "There's an old rocky inlet on the southwest shore. I can get a "
            'dinghy in there. It\'s tight, but I can do it',
        thread: 'dm_kai',
        overrideName: 'Captain Kai',
      ),
      _player("remember that. when we need it, that's our way out",
          thread: 'dm_kai'),
      _line(
        'kai',
        "I've been on the water my whole life. I've never heard an animal make "
            'that sound',
        thread: 'dm_kai',
        overrideName: 'Captain Kai',
      ),
      // One photograph, so the thread shows what the gallery is filled from.
      _line(
        'kai',
        'that is the inlet. you can just see the gap in the rock',
        thread: 'dm_kai',
        overrideName: 'Captain Kai',
        media: 'img_kai_binocular_red_lights.jpg',
        caption: 'Through the binoculars, 02:06.',
      ),
    ];

List<ChatMessage> _sisterThread(String code) => code == 'en'
    ? _sisterThreadEn()
    : _scriptThread(code, 'dm_sister',
        overrideName: 'Chloe', take: 8, fallback: _sisterThreadEn);

List<ChatMessage> _sisterThreadEn() => <ChatMessage>[
      _line('sister', "I couldn't sleep either",
          thread: 'dm_sister', overrideName: 'Chloe'),
      _line('sister', 'I looked up B.H. on an offshore company registry',
          thread: 'dm_sister', overrideName: 'Chloe'),
      _line('sister', 'three of their board members used to run defense shell '
          'companies', thread: 'dm_sister', overrideName: 'Chloe'),
      _player('screenshot all of it. now. before it moves',
          thread: 'dm_sister'),
      _line('sister', 'the page is gone', thread: 'dm_sister',
          overrideName: 'Chloe'),
      _line('sister', 'like 404 gone', thread: 'dm_sister',
          overrideName: 'Chloe'),
      _line('sister', "they are scrubbing the site while I'm looking at it",
          thread: 'dm_sister', overrideName: 'Chloe'),
      _player('close the laptop. Chloe, I mean it', thread: 'dm_sister'),
    ];

List<ChatMessage> _thread(String thread, String name, List<String> lines) {
  final String sender = switch (thread) {
    'dm_abigail' => 'abigail',
    'dm_beatrice' => 'beatrice',
    'dm_maya' => 'maya',
    'dm_mom' => 'mom',
    _ => 'sister',
  };
  return <ChatMessage>[
    for (final String line in lines)
      _line(sender, line, thread: thread, overrideName: name),
  ];
}

/// Every thread that shows history in the inbox list.
List<ChatMessage> _abigailThreadEn() => <ChatMessage>[
      _line('abigail', 'you there?', thread: 'dm_abigail',
          overrideName: 'Abigail'),
      _line('abigail', 'I keep thinking about the woman by the keypad',
          thread: 'dm_abigail', overrideName: 'Abigail'),
      _line('abigail', "she wasn't running. she was waiting for something",
          thread: 'dm_abigail', overrideName: 'Abigail'),
      _line(
        'abigail',
        'and these were wound through the fence by the pier',
        thread: 'dm_abigail',
        overrideName: 'Abigail',
        media: 'img_abigail_red_flowers.jpg',
        caption: 'Red flowers tangled around a rusty fence.',
      ),
    ];

List<ChatMessage> _abigailThread(String code) => code == 'en'
    ? _abigailThreadEn()
    : _scriptThread(code, 'dm_abigail',
        overrideName: 'Abigail', take: 4, fallback: _abigailThreadEn);

List<ChatMessage> _beatriceThreadEn() =>
    _thread('dm_beatrice', 'Beatrice', <String>[
      'I logged the inventory before dinner',
      'the labels said biohazard. not sample',
      "I'm not putting this in the group yet",
    ]);

List<ChatMessage> _beatriceThread(String code) => code == 'en'
    ? _beatriceThreadEn()
    : _scriptThread(code, 'dm_beatrice',
        overrideName: 'Beatrice', take: 3, fallback: _beatriceThreadEn);

List<ChatMessage> _mayaThreadEn() => <ChatMessage>[
      _line('maya', 'are you awake', thread: 'dm_maya', overrideName: 'Maya'),
      _line('maya', 'I can hear something in the vents again',
          thread: 'dm_maya', overrideName: 'Maya'),
      _line('maya', "it's slower this time", thread: 'dm_maya',
          overrideName: 'Maya'),
      _line(
        'maya',
        'this is from the pier, before the shift change',
        thread: 'dm_maya',
        overrideName: 'Maya',
        media: 'img_maya_pier_selfie.jpg',
        caption: 'Pier, 22:10.',
      ),
      _line(
        'maya',
        'I took this from the west fence. the clouds came in after',
        thread: 'dm_maya',
        overrideName: 'Maya',
        media: 'img_island_compound_cliff.jpg',
        caption: 'West fence, 23:40.',
      ),
      _line(
        'maya',
        'this is where it comes out. I counted the doors',
        thread: 'dm_maya',
        overrideName: 'Maya',
        media: 'img_maya_vent_hallway.jpg',
        caption: 'Vent access, Wing B.',
      ),
    ];

List<ChatMessage> _mayaThread(String code) => code == 'en'
    ? _mayaThreadEn()
    : _scriptThread(code, 'dm_maya',
        overrideName: 'Maya', take: 6, fallback: _mayaThreadEn);

List<ChatMessage> _momThreadEn() => _thread('dm_mom', 'Mom', <String>[
      'did you eat something, honey',
      'call me when you can',
    ]);

List<ChatMessage> _momThread(String code) => code == 'en'
    ? _momThreadEn()
    : _scriptThread(code, 'dm_mom',
        overrideName: 'Mom', take: 3, fallback: _momThreadEn);

/// Every thread that shows history in the inbox list, in [code]'s words.
Map<String, List<ChatMessage>> _allHistory(String code) =>
    <String, List<ChatMessage>>{
      'group_island': _groupThread(code),
      'dm_kai': _kaiThread(code),
      'dm_sister': _sisterThread(code),
      'dm_abigail': _abigailThread(code),
      'dm_beatrice': _beatriceThread(code),
      'dm_maya': _mayaThread(code),
      'dm_mom': _momThread(code),
    };

/// The newest seeded line per thread, read by `lastLineOf` so chat captures
/// scroll to the bottom in whichever language was seeded last.
final Map<String, String> _lastLineByThread = <String, String>{};

/// Seeds the mirror (message tables, thread rows, last-media) for [code]'s
/// history, so a capture under that locale's host shows that locale's story
/// text. The test seeds en first, re-seeds de/fr before their chat and
/// inbox captures, and restores en afterwards.
Future<void> _seedHistory(String code) async {
  final IsarService isar = IsarService.instance;
  final Map<String, List<ChatMessage>> history = _allHistory(code);
  for (final MapEntry<String, List<ChatMessage>> entry in history.entries) {
    _lastLineByThread[entry.key] = entry.value.last.bodyText;
    await isar.saveMessages(entry.key, entry.value);
  }
  // The inbox reads its preview from the thread ROW, not from the messages
  // table, so the rows are seeded as well; otherwise every conversation says
  // "Open the relay" however much history sits behind it. The row preview is
  // the thread's last seeded line, so it is localized by construction.
  await isar.saveThreads(<ChatThread>[
    for (final ChatThread thread in ChatThreads.seed)
      switch (thread.threadId) {
        'group_island' => thread.copyWith(
            onlineStatus: ThreadStatus.typing,
            lastMessagePreview: history['group_island']!.last.bodyText,
            lastUpdatedInGameTime: '02:48 AM',
            unreadCount: 2,
          ),
        'dm_kai' => thread.copyWith(
            lastMessagePreview: history['dm_kai']!.last.bodyText,
            lastUpdatedInGameTime: '02:36 AM',
            unreadCount: 1,
          ),
        'dm_sister' => thread.copyWith(
            lastMessagePreview: history['dm_sister']!.last.bodyText,
            lastUpdatedInGameTime: '02:52 AM',
            unreadCount: 1,
          ),
        'dm_abigail' => thread.copyWith(
            lastMessagePreview: history['dm_abigail']!.last.bodyText,
            lastUpdatedInGameTime: '02:41 AM',
            unreadCount: 2,
          ),
        'dm_beatrice' => thread.copyWith(
            lastMessagePreview: history['dm_beatrice']!.last.bodyText,
            lastUpdatedInGameTime: '01:58 AM',
          ),
        'dm_maya' => thread.copyWith(
            lastMessagePreview: history['dm_maya']!.last.bodyText,
            lastUpdatedInGameTime: '02:44 AM',
            unreadCount: 1,
          ),
        'dm_mom' => thread.copyWith(
            lastMessagePreview: history['dm_mom']!.last.bodyText,
            lastUpdatedInGameTime: '11:31 PM',
          ),
        _ => thread,
      },
  ]);
  // The last-media record is what the autosave writes per thread; the
  // inbox previews seed from it, so it stays seeded even though the
  // rebuilt list shows no thumbnails.
  await isar.saveInboxLastMedia(<String, dynamic>{
    for (final MapEntry<String, List<ChatMessage>> entry in history.entries)
      if (entry.value.last.mediaFile != null)
        entry.key: <String, dynamic>{
          'senderId': entry.value.last.senderId,
          'messageType': entry.value.last.messageType.name,
          'mediaFile': entry.value.last.mediaFile,
          'mediaCaption': entry.value.last.mediaCaption,
          'isEncrypted': entry.value.last.isEncrypted,
          'isDecrypted': true,
          'sequenceOrder': entry.value.last.sequenceOrder,
        },
  });
}
List<EvidenceItem> _evidence() {
  final DateTime base = DateTime(2026, 8, 14, 2, 40);
  return <EvidenceItem>[
    EvidenceItem(
      evidenceId: 'ev_jammer_frame',
      episodeNumber: 1,
      title: 'Damaged Frame — Sub-Level B',
      description: 'Two figures in hazmat gear wheeling a gurney. A third '
          'figure at the keypad, watching. Recovered at 02:41, decrypted.',
      unlockedAt: base,
      imageAsset: 'img_abigail_candid_deck.jpg',
      sourceCharacter: 'abigail',
    ),
    EvidenceItem(
      evidenceId: 'ev_bh_contract',
      episodeNumber: 1,
      title: 'B.H. Contract — Page 4',
      description: 'Medical testing clause. NDA penalties on all 22 pages.',
      unlockedAt: base.add(const Duration(minutes: 6)),
      imageAsset: 'doc_bh_contract_p4.jpg',
      sourceCharacter: 'jessica',
    ),
    EvidenceItem(
      evidenceId: 'ev_kathy_rules',
      episodeNumber: 1,
      title: 'Kathy Rules Sheet',
      description: 'Handwritten at the bottom: DO NOT TRUST EAST WING.',
      unlockedAt: base.add(const Duration(minutes: 12)),
      imageAsset: 'doc_kathy_rules_sheet.jpg',
      sourceCharacter: 'kathy',
    ),
    EvidenceItem(
      evidenceId: 'ev_kathy_rules_hit',
      episodeNumber: 1,
      title: 'Kathy Rules Sheet — Handwritten Note',
      description: 'DO NOT TRUST EAST WING. Written by Kathy herself, at the '
          'bottom of the sheet she hands every team.',
      unlockedAt: base.add(const Duration(minutes: 30)),
      imageAsset: 'doc_kathy_curfew_log.jpg',
      sourceCharacter: 'kathy',
    ),
    EvidenceItem(
      evidenceId: 'ev_chloe_registry',
      episodeNumber: 1,
      title: "Chloe's Registry Screenshot",
      description: 'Three board members, defense shell companies. The page was '
          'deleted while she was reading it.',
      unlockedAt: base.add(const Duration(minutes: 20)),
      imageAsset: 'img_abigail_wristband_red.jpg',
      sourceCharacter: 'sister',
    ),
  ];
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    // The voicemail captures play the real AudioWaveformBubble, whose
    // unguarded player path would call into audioplayers. Answer every
    // method on its channels with success/empty so no
    // MissingPluginException can reach the framework; the bubble's
    // listener-error swallow covers the event channels' activation.
    const MethodChannel audio = MethodChannel('xyz.luan/audioplayers');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audio, (MethodCall _) async => null);
    const MethodChannel audioGlobal =
        MethodChannel('xyz.luan/audioplayers.global');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioGlobal, (MethodCall _) async => null);
    await LocalStore.open();
    await IsarService.open();
  });

  testWidgets('capture the app', (WidgetTester tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = _raster;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);
    Directory(_outDir).createSync(recursive: true);

    // Seed the mirror the screens hydrate from.
    final IsarService isar = IsarService.instance;
    await _seedHistory('en');
    // The empty Case File on both tabs. These run before the evidence is
    // seeded, with the pack locked (the harness economy otherwise owns it
    // and the bonus archive fills the board): the secure-locker empty
    // states, captured for review.
    await _capture(
      tester,
      'review-casefile-board-empty',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHost,
    );
    await _capture(
      tester,
      'review-casefile-media-empty',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHost,
      prepare: () async {
        await tester.tap(find.text('Multimedia Files'));
        // Frames first: inside runAsync nothing pumps on its own, so settle
        // the tab switch before real time passes.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );

    // Final sweep: the same empty states in German and French.
    await _capture(
      tester,
      'review-casefile-board-empty-de',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHostGerman,
    );
    await _capture(
      tester,
      'review-casefile-media-empty-de',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHostGerman,
      prepare: () async {
        await tester.tap(find.text('Multimediadateien'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
    await _capture(
      tester,
      'review-casefile-board-empty-fr',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHostFrench,
    );
    await _capture(
      tester,
      'review-casefile-media-empty-fr',
      const EvidenceVaultScreen(),
      hostWrapper: _lockedHostFrench,
      prepare: () async {
        await tester.tap(find.text('Fichiers multimédia'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );

    await isar.saveEvidence(_evidence());
    await isar.saveProfile(const PlayerProfile(playerName: 'Dana'));

    // Capture order is store order: phone-1 is the first image a browsing
    // player sees, so it has to be the most striking one. The choice drawer
    // leads — a conversation, the horror on screen, and the player's own
    // answers in their handwriting, which is what this game is.
    //
    // The inbox, which is the honest first screen but the least interesting
    // picture, moves to the back where it explains rather than sells.

    // 1. THE OPENER: the choice drawer, mid-episode.
    await _capture(
      tester,
      'phone-1',
      const ChatRoomScreen(threadId: 'dm_kai'),
      prepare: () async {
        final BuildContext context = tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        // Deliberately NOT awaited: requestChoice returns a future that only
        // completes when the player taps an option, so awaiting it here hangs
        // the capture until the 10-minute test timeout.
        unawaited(container.read(gameStateProvider.notifier).requestChoice(
          <NtbNode>[
            _reply(1, "I'm not leaving you out there, Kai"),
            _reply(2, 'how long can you hold that inlet?'),
            _reply(3, "if the guards come back, you go. don't wait for us"),
          ],
          'dm_kai',
        ));
      },
    );

    await _seedHistory('de');
    // QA pass 2 (German): the same drawer fed with episode 2 part 3's
    // own German choice texts (the c05 replies, the second doubled as a
    // locked option so the cost row shares the line) — the wrap/grow
    // stress test for _ChoiceButton in Deutsch, in the script's words.
    await _capture(
      tester,
      'review-chat-choice-de',
      const ChatRoomScreen(threadId: 'dm_kai'),
      hostWrapper: _hostGerman,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        unawaited(container.read(gameStateProvider.notifier).requestChoice(
          <NtbNode>[
            _reply(
              1,
              'Lassen wir Maya vorerst außen vor. Wenn sie der Maulwurf ist, warnt sie sie. Wenn nicht, beschützen wir sie.',
            ),
            _reply(
              2,
              'Maya, es tut mir so leid. Du hast das allein getragen. Du musst es nicht mehr allein tragen.',
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'Wir sagen ihr den Plan, wenn wir zum Aufbruch bereit sind. Nicht vorher. Aber sie muss es irgendwann wissen.',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          'dm_kai',
        ));
      },
    );

    // UI-pass evidence (DE): the same two-typist shot under the German
    // host — 'Maya und Abigail tippen …': plural verb, localized und.
    await _capture(
      tester,
      'review-chat-grouping-de',
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostGerman,
      runPrepareAsync: false,
      prepare: () => _driveGroupingShot(tester, lines: const <String>[
        'Unten am Bootshaus. Taschenlampen aus.',
        'Vom Westfels aus sehe ich die Einfahrt.',
        'Sag Bescheid, dann komme ich runter.',
      ]),
    );

    await _seedHistory('fr');
    // QA pass 3 (French): the same drawer fed with episode 2 part 3's
    // own French choice texts (the wrap/grow stress test in FR).
    await _capture(
      tester,
      'review-chat-choice-fr',
      const ChatRoomScreen(threadId: 'dm_kai'),
      hostWrapper: _hostFrench,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        unawaited(container.read(gameStateProvider.notifier).requestChoice(
          <NtbNode>[
            _reply(
              1,
              'Laissons Maya en dehors pour l’instant. Si c’est la taupe, elle les préviendra. Si elle l’est pas, on la protège.',
            ),
            _reply(
              2,
              'Maya, je suis tellement désolée. Tu as porté ça seule. Tu n’as plus à le porter seule.',
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'On lui dit le plan quand on sera prêtes à bouger. Pas avant. Mais elle doit le savoir, tôt ou tard.',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          'dm_kai',
        ));
      },
    );

    // UI-pass evidence (FR): the same two-typist shot under the French
    // host — 'Maya et Abigail sont en train d’écrire…' (sont, not est).
    await _capture(
      tester,
      'review-chat-grouping-fr',
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostFrench,
      runPrepareAsync: false,
      prepare: () => _driveGroupingShot(tester, lines: const <String>[
        'En bas, près du hangar à bateaux. Lampes éteintes.',
        'Depuis les rochers ouest, je vois l’entrée du havre.',
        'Dis le mot et je descends.',
      ]),
    );

    await _seedHistory('en');

    // 2. The group relay mid-horror.
    await _capture(
      tester,
      'phone-2',
      const ChatRoomScreen(threadId: 'group_island'),
    );

    // UI-pass evidence: a three-line run from one sender (name on the
    // first bubble only, outside timestamp on the last), two typists
    // named over the waveform, and the header stack showing the
    // thread's speakers — driven through the live notifier, so the
    // shot is the real widgets under real state.
    await _capture(
      tester,
      'review-chat-grouping',
      const ChatRoomScreen(threadId: 'group_island'),
      prepare: () => _driveGroupingShot(tester, lines: const <String>[
        'Down by the boathouse. Torches off.',
        'I can see the inlet from the west rocks.',
        'Say the word and I come down.',
      ]),
      runPrepareAsync: false,
    );

    // UI-pass evidence: the dossier reading live presence — relay dark
    // (Signal Lost) with the last @location stamp as the sighting line.
    await _capture(
      tester,
      'review-dossier-signal-lost',
      const CharacterProfileScreen(characterId: 'maya'),
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(CharacterProfileScreen));
        final GameStateNotifier notifier =
            ProviderScope.containerOf(context, listen: false)
                .read(gameStateProvider.notifier);
        notifier.onThreadUpdate('dm_maya', status: ThreadStatus.offline);
        notifier.onCharacterLocation('maya', 'Suite A-2', '1:03 AM');
        // Maya's summary fills the first screen: walk the dossier up
        // until the Data Points status line is actually in frame.
        await tester.pump(const Duration(milliseconds: 120));
        for (int i = 0;
            i < 10 && find.textContaining('Suite A-2').evaluate().isEmpty;
            i++) {
          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -300),
          );
          await tester.pump(const Duration(milliseconds: 120));
        }
      },
      runPrepareAsync: false,
    );

    // DEAD RECKONING polish: the main menu over dark water with the
    // slow radar sweep, then the fishing bobber at slack water, then
    // the chart book after four logged crossings (wakes fading by age,
    // tide field, jagged rocks) in EN/DE/FR.
    await _capture(
      tester,
      'review-dr-menu',
      const DeadReckoningScreen(),
    );
    await _capture(
      tester,
      'review-dr-fishing',
      const DeadReckoningScreen(),
      runPrepareAsync: false,
      prepare: () async {
        await tester.tap(find.text('FISHING'));
        await tester.pump(const Duration(milliseconds: 200));
        for (int i = 0;
            i < 60 && find.text('Hook!').evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        // Hook it and haul: the capture catches the rod bent under
        // load with the tension meter climbing.
        await tester.tap(find.byKey(const Key('dr_fishing_action')));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.byKey(const Key('dr_fishing_action')));
        await tester.pump(const Duration(milliseconds: 130));
        await tester.tap(find.byKey(const Key('dr_fishing_action')));
        await tester.pump(const Duration(milliseconds: 130));
        await tester.tap(find.byKey(const Key('dr_fishing_action')));
        await tester.pump(const Duration(milliseconds: 130));
        await tester.tap(find.byKey(const Key('dr_fishing_action')));
        await tester.pump(const Duration(milliseconds: 160));
      },
    );

    Future<void> drChart(
        String name, Widget Function(Widget)? wrap, String chartLabel) {
      return _capture(
        tester,
        name,
        const DeadReckoningScreen(),
        hostWrapper: wrap == null
            ? (Widget c) => _host(_DrSeededHost(child: c))
            : (Widget c) => wrap(_DrSeededHost(child: c)),
        runPrepareAsync: false,
        prepare: () async {
          await tester.tap(find.text(chartLabel));
          for (int i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
        },
      );
    }

    await drChart('review-dr-chart', null, 'CHART');
    await drChart('review-dr-chart-de', _hostGerman, 'KARTE');
    await drChart('review-dr-chart-fr', _hostFrench, 'CARTE');

    // 3. The evidence board.
    await _capture(tester, 'phone-3', const EvidenceVaultScreen());

    // 4. The decryption tool.
    await _capture(
      tester,
      'phone-4',
      const TerminalScreen(
        puzzleId: 'p_maya_vent',
        difficulty: 'medium',
        targetFile: 'img_maya_vent_hallway.jpg',
        manual: true,
      ),
    );

    // 4b. The terminal shell itself: prompt, tutorial, gating, header
    // signal, and both tools. The mock prefs start without
    // `terminal_tutorial_seen`, so the first menu pump is a first launch:
    // `cat readme.txt` auto-runs behind the guided hint card.
    await _capture(
      tester,
      'review-terminal-tutorial',
      const TerminalScreen.menu(),
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );

    final SharedPreferences termPrefs =
        await SharedPreferences.getInstance();
    await termPrefs.setBool('terminal_tutorial_seen', true);

    // Returning player: listing, suggestion chips, prompt line.
    await _capture(
      tester,
      'review-terminal-menu',
      const TerminalScreen.menu(),
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );

    // Typed `ls`: the echo line and a fresh listing at the foot.
    await _capture(
      tester,
      'review-terminal-typed-ls',
      const TerminalScreen.menu(),
      runPrepareAsync: false,
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        // Submit through the real keyboard path (enterText + done):
        // the prompt widget tests prove this delivery lands; calling
        // onSubmitted directly here never appended a block.
        await tester.enterText(find.byType(TextField), 'ls');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // Foot the list so the echo + fresh listing are built in frame.
        for (int i = 0; i < 8; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -400));
          await tester.pump(const Duration(milliseconds: 100));
        }
        // The typed echo is unique: prompt prefix + 'ls' (boot echo
        // is 'cat readme.txt'; chips carry no prompt prefix).
        expect(
          find.textContaining('@relay:~\$ ls', findRichText: true),
          findsOneWidget,
        );
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
      },
    );

    // Tap-to-insert: tapping the row puts `./decrypt_tool.sh` on the
    // prompt line with the cursor after it — it does not run.
    await _capture(
      tester,
      'review-terminal-insert',
      const TerminalScreen.menu(),
      runPrepareAsync: false,
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final Finder row = find.descendant(
          of: find.byType(ListView),
          matching: find.textContaining('./decrypt_tool.sh', findRichText: true),
        );
        await tester.ensureVisible(row.first);
        await tester.tap(row.first);
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
      },
    );

    // Header SIG under a story jammer: one red bar where four stood.
    await _capture(
      tester,
      'review-terminal-jammer',
      const TerminalScreen.menu(),
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final BuildContext context =
            tester.element(find.byType(TerminalScreen));
        ProviderScope.containerOf(context)
            .read(gameStateProvider.notifier)
            .onEnvironment(network: 'JAMMER');
      },
    );

    // Episode 2 relay: decrypt locked, tuner live. Typing the locked
    // script answers diegetically instead of launching. The active save
    // is restored exactly after the shot.
    final GameSaveState? activeBefore = isar.activeSave;
    await isar.saveActive(
      (activeBefore ?? const GameSaveState()).copyWith(partNumber: 5),
    );
    await _capture(
      tester,
      'review-terminal-ep2-locked',
      const TerminalScreen.menu(),
      runPrepareAsync: false,
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.enterText(find.byType(TextField), './decrypt_tool.sh');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        try {
          await tester.scrollUntilVisible(
            find.textContaining('is not available on this relay'),
            250,
            scrollable: find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
            maxScrolls: 80,
          );
        } catch (_) {
          // The expects below name what rendered.
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.textContaining('@relay:~\$ ./decrypt_tool.sh', findRichText: true),
          findsOneWidget,
          reason: 'ep2 submit echo never appended',
        );
        expect(
          find.text('[ EXECUTE ]'),
          findsNothing,
          reason: 'ep2 submit launched decrypt instead of locking it',
        );
        expect(
          find.textContaining('is not available on this relay'),
          findsOneWidget,
        );
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
      },
    );
    await isar.saveActive(activeBefore ?? const GameSaveState());

    // The tools themselves, as the prompt launches them.
    await _capture(
      tester,
      'review-terminal-decrypt',
      const TerminalScreen(
        puzzleId: 'manual_decrypt_home',
        difficulty: 'easy',
        targetFile: '',
        manual: true,
        forceTool: TerminalTool.decrypt,
      ),
    );
    await _capture(
      tester,
      'review-terminal-tuner',
      const TerminalScreen(
        puzzleId: 'manual_relay_probe',
        difficulty: 'medium',
        targetFile: 'vid_abigail_corrupted_01.mp4',
        manual: true,
      ),
    );

    // Localized prompt screens, and the tuner in German.
    await _capture(
      tester,
      'review-terminal-menu-de',
      const TerminalScreen.menu(),
      hostWrapper: _hostGerman,
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
    await _capture(
      tester,
      'review-terminal-menu-fr',
      const TerminalScreen.menu(),
      hostWrapper: _hostFrench,
      prepare: () async {
        for (int i = 0;
            i < 30 && find.textContaining('ls -l ~', findRichText: true).evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
    await _capture(
      tester,
      'review-terminal-tuner-de',
      const TerminalScreen(
        puzzleId: 'manual_relay_probe',
        difficulty: 'medium',
        targetFile: 'vid_abigail_corrupted_01.mp4',
        manual: true,
      ),
      hostWrapper: _hostGerman,
    );

    // 5. A one-to-one relay.
    // Choice pending, so the round-6 panel (notched top, anchor avatar
    // in the scoop) is in frame; the seeded hook places the state the
    // interpreter would have produced.
    await _capture(
      tester,
      'phone-5',
      const ChatRoomScreen(threadId: 'dm_kai'),
      alignBlinkCursor: true,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        ProviderScope.containerOf(context)
            .read(gameStateProvider.notifier)
            .setChoiceForTest(
          <NtbNode>[
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': "Let's take the dinghy in first.",
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 1,
              partNumber: 1,
            ),
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': 'Radio the mainland before we move.',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 2,
              partNumber: 1,
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'Slip past the pier guards',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          threadId: 'dm_kai',
        );
      },
    );

    // 6. The inbox: a secure phone list on solid charcoal. Seeded with
    //    trust values (green/yellow/red rules) and a story clock four
    //    minutes past the newest seeded line, so the stamps read
    //    now/4m/11m instead of one grey column. Restored right after, so
    //    no other capture sees these variables.
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{
        'trust_abigail': 8,
        'trust_beatrice': 3,
        'trust_jessica': 6,
        'trust_maya': 7,
        'trust_kathy': 2,
        'trust_kai': 5,
        'trust_sister': 4,
        'trust_mom': 9,
        'secret_team_unlocked': true,
      },
    ));
    await _capture(tester, 'phone-6', const PhoneInboxScreen());

    // The same screen as a repo-only approval shot (bypasses the cap).
    await _capture(tester, 'review-inbox', const PhoneInboxScreen());
    // Header-only crop of the same seeded state, so the notch curve
    // edge can be judged at full resolution (round 7).
    await _capture(
      tester,
      'review-inbox-header',
      const PhoneInboxScreen(),
      logicalHeight: 225,
    );

    // Chat divider review pair: the same seeded thread one frame before a
    // live bubble lands, and one frame after — the opened-at rule must sit
    // above the new line, grey on grey, in group chat and DM alike.
    Future<void> Function() dividerProbe(
      String threadId,
      String senderId,
      String scriptId,
      String body,
      int sequenceOrder,
    ) =>
        () async {
          final BuildContext context =
              tester.element(find.byType(ChatRoomScreen));
          final ProviderContainer container =
              ProviderScope.containerOf(context, listen: false);
          // Land on the newest line first (programmatic jump, not a
          // drag), then let the bubble arrive while pinned: the divider
          // marks it and the auto-scroll settle must not consume it.
          final ScrollableState scrollable =
              tester.state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            ),
          );
          scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 200));
          container.read(gameStateProvider.notifier).onMessage(
                ChatMessage(
                  scriptMessageId: scriptId,
                  threadId: threadId,
                  senderId: senderId,
                  messageType: MessageType.text,
                  bodyText: body,
                  sequenceOrder: sequenceOrder,
                ),
              );
          // Growth frame + fade + the pinned auto-scroll to the new line.
          await tester.pump(const Duration(milliseconds: 600));
        };
    await _capture(
      tester,
      'review-chat-divider-before',
      const ChatRoomScreen(threadId: 'group_island'),
    );
    await _capture(
      tester,
      'review-chat-divider-after',
      runPrepareAsync: false,
      const ChatRoomScreen(threadId: 'group_island'),
      prepare: dividerProbe(
        'group_island',
        'maya',
        'review_divider_group',
        'the inlet light just changed — come to the rail now',
        515001,
      ),
    );
    await _capture(
      tester,
      'review-chat-divider-dm',
      runPrepareAsync: false,
      const ChatRoomScreen(threadId: 'dm_kai'),
      prepare: dividerProbe(
        'dm_kai',
        'kai',
        'review_divider_dm',
        'kai, the light on the inlet just changed. look',
        515002,
      ),
    );
    // A three-bubble batch: the divider appears once, above the first new
    // bubble, and the rest follow directly under it.
    await _capture(
      tester,
      'review-chat-divider-batch',
      const ChatRoomScreen(threadId: 'group_island'),
      runPrepareAsync: false,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        final ScrollableState scrollable =
            tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          ),
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pump(const Duration(milliseconds: 200));
        final GameStateNotifier notifier =
            container.read(gameStateProvider.notifier);
        ChatMessage batchLine(String id, String sender, String body, int seq) =>
            ChatMessage(
              scriptMessageId: id,
              threadId: 'group_island',
              senderId: sender,
              messageType: MessageType.text,
              bodyText: body,
              sequenceOrder: seq,
            );
        notifier.onMessage(batchLine(
          'review_batch_1',
          'maya',
          'the inlet light just changed',
          515010,
        ));
        notifier.onMessage(batchLine(
          'review_batch_2',
          'kai',
          'rail camera caught movement by the vent',
          515011,
        ));
        notifier.onMessage(batchLine(
          'review_batch_3',
          'jessica',
          'nobody answer that radio. stay silent',
          515012,
        ));
        // Growth frames + fades + the pinned auto-scroll to the newest line.
        await tester.pump(const Duration(milliseconds: 600));
      },
    );

    // The banner at five seconds: still up, inside its six-second hold.
    // Animation shots drive the scene with tester.pump in the fake zone so
    // the dismiss timer runs on the test clock.
    await _capture(
      tester,
      'review-banner-held',
      const NotificationBannerHost(
        child: ChatRoomScreen(threadId: 'group_island'),
      ),
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        final GameStateNotifier notifier =
            container.read(gameStateProvider.notifier);
        notifier.onUiOpen('group_island');
        notifier.onMessage(
          ChatMessage(
            scriptMessageId: 'review_banner_probe',
            threadId: 'dm_kai',
            senderId: 'kai',
            messageType: MessageType.text,
            bodyText: 'the inlet light just changed — come to the rail',
            sequenceOrder: 515003,
          ),
        );
        await tester.pump();
        // Thirty seconds on: still up — there is no auto-dismiss any more.
        await tester.pump(const Duration(seconds: 30));
      },
    );
    // The same card after the player taps the close button: dismissed in
    // place, still on the chat they were reading.
    // Media sweep (repo-only review shots): every unique @image file the
    // shipped EN scripts reference, rendered as a real chat bubble in
    // group_island, plus the encrypted video plate and the two audio
    // bubbles. Files are parsed out of the scripts rather than listed, so
    // the sweep grows with the scripts and a newly referenced image gets
    // its capture automatically. Each file is seeded decrypted with its
    // script caption; the sea photo is the st_p1_014 regression case.
    {
      final Map<String, ({String sender, String caption, String id})> media =
          <String, ({String sender, String caption, String id})>{};
      final Map<String, ({String sender, String duration, String id})> audio =
          <String, ({String sender, String duration, String id})>{};
      for (final String path in <String>[
        ...AppConfig.episodeScripts[1]!,
        ...AppConfig.episodeScripts[2]!,
      ]) {
        for (final NtbNode node in NtbParser()
            .parseSource(File(path).readAsStringSync())
            .instructions) {
          if (node.name == 'label') continue;
          if (node.name == 'image' && !node.boolParam('encrypted')) {
            media[node.param('file')] = (
              sender: node.param('sender', 'abigail'),
              caption: node.param('caption'),
              id: node.param('id'),
            );
          } else if (node.name == 'audio') {
            audio[node.param('file')] = (
              sender: node.param('sender', 'abigail'),
              duration: node.param('duration', '0:12'),
              id: node.param('id'),
            );
          }
        }
      }
      final List<String> files = media.keys.toList()..sort();
      for (int start = 0; start < files.length; start += 3) {
        final List<String> chunk = files.sublist(
          start,
          math.min(start + 3, files.length),
        );
        await isar.saveMessages('group_island', <ChatMessage>[
          for (int i = 0; i < chunk.length; i++)
            ChatMessage(
              scriptMessageId: media[chunk[i]]!.id,
              threadId: 'group_island',
              senderId: media[chunk[i]]!.sender,
              messageType: MessageType.image,
              bodyText: '',
              sequenceOrder: 700000 + start + i,
              mediaFile: chunk[i],
              mediaCaption: media[chunk[i]]!.caption,
              inGameTimestamp: '08:0${i + 1} AM',
              isDecrypted: true,
            ),
        ]);
        await _capture(
          tester,
          'review-media-sweep-${start ~/ 3}',
          const ChatRoomScreen(threadId: 'group_island'),
        );
      }
      // Encrypted video: the VHS plate, never the player.
      await isar.saveMessages('group_island', <ChatMessage>[
        ChatMessage(
          scriptMessageId: 'm084',
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: MessageType.video,
          bodyText: '',
          sequenceOrder: 700100,
          mediaFile: 'vid_abigail_corrupted_01.mp4',
          mediaCaption: 'short clip: two men pushing a gurney past',
          inGameTimestamp: '08:10 AM',
          isEncrypted: true,
        ),
        ChatMessage(
          scriptMessageId: 'ep2_p1_media_check_1',
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'a text-only bubble still renders as text',
          sequenceOrder: 700101,
          inGameTimestamp: '08:11 AM',
        ),
      ]);
      await _capture(
        tester,
        'review-media-video',
        const ChatRoomScreen(threadId: 'group_island'),
      );
      // Voice notes: the waveform bubble with its real duration.
      final List<String> audioFiles = audio.keys.toList()..sort();
      await isar.saveMessages('group_island', <ChatMessage>[
        for (int i = 0; i < audioFiles.length; i++)
          ChatMessage(
            scriptMessageId: audio[audioFiles[i]]!.id,
            threadId: 'group_island',
            senderId: audio[audioFiles[i]]!.sender,
            messageType: MessageType.audio,
            bodyText: '',
            sequenceOrder: 700200 + i,
            mediaFile: audioFiles[i],
            audioDuration: audio[audioFiles[i]]!.duration,
            inGameTimestamp: '08:2${i + 1} AM',
          ),
      ]);
      await _capture(
        tester,
        'review-media-audio',
        const ChatRoomScreen(threadId: 'group_island'),
      );
    }

    await _capture(
      tester,
      'review-banner-dismissed',
      const NotificationBannerHost(
        child: ChatRoomScreen(threadId: 'group_island'),
      ),
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        final GameStateNotifier notifier =
            container.read(gameStateProvider.notifier);
        notifier.onUiOpen('group_island');
        notifier.onMessage(
          ChatMessage(
            scriptMessageId: 'review_banner_dismiss_probe',
            threadId: 'dm_kai',
            senderId: 'kai',
            messageType: MessageType.text,
            bodyText: 'the inlet light just changed',
            sequenceOrder: 515020,
          ),
        );
        // Two frames for the slide-in to run (one pump only mounts it,
        // with the card still travelling in from above the screen).
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
    await _seedHistory('de');
    // QA pass 2 (German): same seeded state, German host.
    await _capture(
      tester,
      'review-inbox-de',
      const PhoneInboxScreen(),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-inbox-header-de',
      const PhoneInboxScreen(),
      hostWrapper: _hostGerman,
      logicalHeight: 225,
    );
    // The divider in German: same live-arrival shot, German host + seed.
    await _capture(
      tester,
      'review-chat-divider-de',
      runPrepareAsync: false,
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostGerman,
      prepare: dividerProbe(
        'group_island',
        'maya',
        'review_divider_de',
        'das Licht an der Bucht hat sich geändert — komm jetzt an die Reling',
        515004,
      ),
    );
    await _seedHistory('en');
    // Splash: the contained Continue plate over the cover art, in all
    // three languages. Signed-in economy plus a begun save (past the
    // part-1 opening checkpoint) so the primary reads "Continue"; the
    // empty save is restored after, so no other capture sees it.
    await isar.saveActive(const GameSaveState(
      partNumber: 1,
      instructionPointerIndex: 40,
    ));
    // The splash's Continue/Start Game choice reads partStartIndex off
    // the parsed program. In the harness the localized parses do not
    // land under fake-time pumps, so the splash hosts stub the provider
    // with the real Episode 1 parse (File-backed loader, the harness
    // doctrine): part 1 starts at instruction 0 in every locale, which
    // is all this gate reads, and the seeded save is past it.
    final NtbParser splashParser = NtbParser(
      assetLoader: (String path) async => File(path).readAsStringSync(),
    );
    final NtbParserResult splashProgram = NtbParserResult(
      program: await splashParser.parseEpisode(
        files: AppConfig.episodeScripts[1],
      ),
      warnings: splashParser.warnings,
      metadata: splashParser.metadata,
    );
    Widget Function(Widget) splashHost(Locale locale) =>
        (Widget child) => ProviderScope(
          overrides: [
            economyProvider.overrideWith(() => _SignedInEconomyNotifier()),
            ntbProgramProvider.overrideWith((Ref ref) async => splashProgram),
            if (locale.languageCode == 'de')
              languageProvider.overrideWith(() => _GermanLanguage()),
            if (locale.languageCode == 'fr')
              languageProvider.overrideWith(() => _FrenchLanguage()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNoTideBackTheme(),
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: child,
          ),
        );
    await _capture(
      tester,
      'review-splash-en',
      const SplashAuthScreen(),
      hostWrapper: splashHost(const Locale('en')),
    );
    await _capture(
      tester,
      'review-splash-de',
      const SplashAuthScreen(),
      hostWrapper: splashHost(const Locale('de')),
    );
    await _capture(
      tester,
      'review-splash-fr',
      const SplashAuthScreen(),
      hostWrapper: splashHost(const Locale('fr')),
    );
    await isar.saveActive(const GameSaveState());

    // First-launch language picker, in each shipped language. The host
    // locale IS the device default here: the pre-selected row follows
    // the language provider, which resolves EN/DE/FR devices to their
    // own language — so each shot shows its own row checked, with the
    // footer already localized.
    await _capture(
      tester,
      'review-picker-en',
      const LanguagePickerScreen(),
    );
    await _capture(
      tester,
      'review-picker-fr',
      const LanguagePickerScreen(),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'review-picker-de',
      const LanguagePickerScreen(),
      hostWrapper: _hostGerman,
    );

    // Live language switch, driven for real: a fresh run starts in
    // English, the player switches to Deutsch mid-scene (Settings), and
    // the stream must keep landing — in Deutsch, with the lines already
    // read re-mapped into Deutsch behind them. The interpreter paces
    // in real time, so the prepare polls the notifier until lines land
    // (bounded, so a stall fails the wait instead of hanging the run).
    await _capture(
      tester,
      'review-language-switch-de',
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostLiveLocale,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        final GameStateNotifier notifier =
            container.read(gameStateProvider.notifier);
        await notifier.startNewGame();
        notifier.onUiOpen('group_island');
        Future<void> untilLines(int target) async {
          final Stopwatch watch = Stopwatch()..start();
          while (watch.elapsed < const Duration(seconds: 45)) {
            if (notifier.messagesFor('group_island').length >= target) {
              return;
            }
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
        }

        await untilLines(2);
        await container
            .read(languageProvider.notifier)
            .setLanguage(const Locale('de'));
        await untilLines(4);
      },
    );

    // The divider in French: same live-arrival shot, French host + seed.
    await _seedHistory('fr');
    await _capture(
      tester,
      'review-chat-divider-fr',
      runPrepareAsync: false,
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostFrench,
      prepare: dividerProbe(
        'group_island',
        'maya',
        'review_divider_fr',
        'la lumière de la passe vient de changer — viens à la rambarde',
        515005,
      ),
    );
    await _seedHistory('en');

    // 7. Dossiers — character profiles (round 15). phone-7 is not in the upload
    //    list (the listing is capped at six) but stays current for whenever
    //    the cap allows a seventh. Each dossier seeds its own trust_*
    //    variable first — the avatar ring and the trust bar read it — and
    //    restores the empty save after, so no other capture sees them.
    //    Maya at trust 5: steady, yellow band.
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_maya': 5},
    ));
    await _capture(
      tester,
      'phone-7',
      const CharacterProfileScreen(characterId: 'maya'),
    );

    // Repo-only approval shots of the two dossiers the round-15 spec names.
    // Beatrice at trust 1: wary, red ring. Her secret flag is
    // trust_beatrice itself, raised only by the story, so Locked Intel
    // stays locked here. The header/trust/summary/data fields show in
    // the top shot; a second shot scrolled to the foot of the list shows
    // the fields below the fold (a taller logicalHeight overhangs the
    // fixed capture surface and the raster encode comes back null).
    Future<void> jumpToFoot() async {
      // Real drags first: proof the dossier body scrolls under touch at
      // 360x640 (the always-scrollable physics the shot exists to
      // verify), then park exactly at the foot so the framing is
      // deterministic.
      for (int i = 0; i < 4; i++) {
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }
      final ScrollableState scrollable =
          tester.state(find.byType(Scrollable).first);
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    }

    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_beatrice': 1},
    ));
    await _capture(
      tester,
      'review-dossier-beatrice',
      const CharacterProfileScreen(characterId: 'beatrice'),
    );
    await _capture(
      tester,
      'review-dossier-beatrice-lower',
      const CharacterProfileScreen(characterId: 'beatrice'),
      prepare: jumpToFoot,
    );

    // Chloe at trust 5: steady, yellow ring — neutral band. She has no
    // THEN/NOW fields and no secret, so her profile is Summary, Data
    // Points and Voice only; the foot shot brings the Voice field up.
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_sister': 5},
    ));
    await _capture(
      tester,
      'review-dossier-chloe',
      const CharacterProfileScreen(characterId: 'sister'),
    );
    await _capture(
      tester,
      'review-dossier-chloe-lower',
      const CharacterProfileScreen(characterId: 'sister'),
      prepare: jumpToFoot,
    );
    await isar.saveActive(const GameSaveState());

    // Final sweep: the same dossiers in German and French (identical
    // seeding, so trust ring colours and frames line up across locales).
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_beatrice': 1},
    ));
    await _capture(
      tester,
      'review-dossier-beatrice-de',
      const CharacterProfileScreen(characterId: 'beatrice'),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-dossier-beatrice-de-lower',
      const CharacterProfileScreen(characterId: 'beatrice'),
      hostWrapper: _hostGerman,
      prepare: jumpToFoot,
    );
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_beatrice': 1},
    ));
    await _capture(
      tester,
      'review-dossier-beatrice-fr',
      const CharacterProfileScreen(characterId: 'beatrice'),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'review-dossier-beatrice-fr-lower',
      const CharacterProfileScreen(characterId: 'beatrice'),
      hostWrapper: _hostFrench,
      prepare: jumpToFoot,
    );
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_sister': 5},
    ));
    await _capture(
      tester,
      'review-dossier-chloe-de',
      const CharacterProfileScreen(characterId: 'sister'),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-dossier-chloe-de-lower',
      const CharacterProfileScreen(characterId: 'sister'),
      hostWrapper: _hostGerman,
      prepare: jumpToFoot,
    );
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_sister': 5},
    ));
    await _capture(
      tester,
      'review-dossier-chloe-fr',
      const CharacterProfileScreen(characterId: 'sister'),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'review-dossier-chloe-fr-lower',
      const CharacterProfileScreen(characterId: 'sister'),
      hostWrapper: _hostFrench,
      prepare: jumpToFoot,
    );
    await isar.saveActive(const GameSaveState());

    // Review captures (review-* names bypass the Play screenshot cap in
    // compose_play_assets.py; they publish to docs/store-graphics only):
    // the OS home screen — 3-icon grid, frosted app dock, gesture pill.
    await _capture(
      tester,
      'review-home',
      const PhoneHomeScreen(),
    );

    // The app drawer over the blurred + darkened wallpaper: the full
    // alphabetical catalogue (Terminal, Files, Settings among them).
    await _capture(
      tester,
      'review-drawer',
      const PhoneHomeScreen(),
      prepare: () async {
        await tester.tap(find.byKey(const Key('os-drawer-handle')));
        // Frames first (see review-picker): inside runAsync nothing
        // pumps on its own, so settle the push before real time passes.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await tester.pump();
      },
    );

    // The wallpaper picker, open from the Settings gear (round 13: the
    // gear opens the Settings app; the picker is its Wallpaper group):
    // My Photos and the Default Wallpapers strip over #121212.
    await _capture(
      tester,
      'review-picker',
      const PhoneHomeScreen(),
      prepare: () async {
        await tester.tap(find.text('Settings'));
        // Frames first: inside runAsync nothing pumps on its own, so the
        // pushed page has to be built and settled before it can be dragged.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.scrollUntilVisible(
          find.text('Wallpaper'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Wallpaper'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        // Real time for the strip's photos to decode, then scroll the
        // strip so the two animated defaults (and their 25 Coins tags)
        // are in frame for the review shot.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        await tester.drag(
          find.byWidgetPredicate((Widget w) =>
              w is ListView && w.scrollDirection == Axis.horizontal),
          const Offset(-780, 0),
        );
        // Thumbs built by the drag decode on the real event loop, which
        // a single pump inside runAsync cannot paint (see
        // setCaptureWallpaper): interleave pump -> real delay so the
        // decode lands and a later pump paints it.
        for (int i = 0; i < 8; i++) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        await tester.pump();
      },
    );

    // ------------------------------------------------------------ round 13
    // The rebuilt profile modal (top) and its colour section with a
    // picked accent (#90CB34 green), plus Home wearing the same accent
    // (gesture pill) — the live-repaint proof. The account line reads a
    // seeded uid override: ETN0DRF3… → "Account ID · ETN0-DRF3".
    // The overrides list is built inside the wrapper so its element type
    // is inferred from ProviderScope itself (Riverpod 3 does not export
    // the `Override` type name to this file).
    Widget profileHost(Widget child) => ProviderScope(
          overrides: [
            authUserProvider.overrideWith(
              (Ref ref) => Stream<AuthUserInfo>.value(
                const AuthUserInfo(uid: 'ETN0DRF3a1B2c3D4e5F6g7H8i9J0'),
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNoTideBackTheme(),
            home: child,
          ),
        );

    Widget profileHostGerman(Widget child) => ProviderScope(
          overrides: [
            authUserProvider.overrideWith(
              (Ref ref) => Stream<AuthUserInfo>.value(
                const AuthUserInfo(uid: 'ETN0DRF3a1B2c3D4e5F6g7H8i9J0'),
              ),
            ),
            languageProvider.overrideWith(() => _GermanLanguage()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNoTideBackTheme(),
            locale: const Locale('de'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: child,
          ),
        );

    Widget profileHostFrench(Widget child) => ProviderScope(
          overrides: [
            authUserProvider.overrideWith(
              (Ref ref) => Stream<AuthUserInfo>.value(
                const AuthUserInfo(uid: 'ETN0DRF3a1B2c3D4e5F6g7H8i9J0'),
              ),
            ),
            languageProvider.overrideWith(() => _FrenchLanguage()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNoTideBackTheme(),
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: child,
          ),
        );

    Future<void> seedNatalie(WidgetTester tester) async {
      final BuildContext context =
          tester.element(find.byType(PlayerProfileScreen));
      final ProviderContainer container =
          ProviderScope.containerOf(context, listen: false);
      await container.read(gameStateProvider.notifier).saveProfile(
            const PlayerProfile(
              playerName: 'Natalie',
              gender: PlayerGender.neutral,
            ),
          );
    }

    await _capture(
      tester,
      'review-profile-top',
      const PlayerProfileScreen(),
      hostWrapper: profileHost,
      prepare: () => seedNatalie(tester),
    );

    // The Profile's About block, empty then filled through the same
    // notifier Customize writes to (set explicitly so the shots do not
    // depend on whatever earlier captures left in prefs).
    Future<void> setInterests(
      WidgetTester tester, {
      required String movies,
      required String music,
      required String love,
    }) async {
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerProfileScreen)),
        listen: false,
      );
      await container.read(interestsProvider.notifier).save(
            movies: movies,
            music: music,
            love: love,
          );
    }

    await _capture(
      tester,
      'review-profile-interests-empty',
      const PlayerProfileScreen(),
      hostWrapper: profileHost,
      prepare: () => setInterests(tester, movies: '', music: '', love: ''),
    );
    await _capture(
      tester,
      'review-profile-interests',
      const PlayerProfileScreen(),
      hostWrapper: profileHost,
      prepare: () => setInterests(
        tester,
        movies: 'Heat \u00b7 Whiplash',
        music: 'Kate Bush',
        love: 'Night drives',
      ),
    );

    // QA pass 2 (German): profile header + About/interests block.
    await _capture(
      tester,
      'review-profile-top-de',
      const PlayerProfileScreen(),
      hostWrapper: profileHostGerman,
      prepare: () => seedNatalie(tester),
    );
    // QA pass 3 (French): profile header + About block in FR.
    await _capture(
      tester,
      'review-profile-top-fr',
      const PlayerProfileScreen(),
      hostWrapper: profileHostFrench,
      prepare: () => seedNatalie(tester),
    );
    await _capture(
      tester,
      'review-profile-interests-de',
      const PlayerProfileScreen(),
      hostWrapper: profileHostGerman,
      prepare: () => setInterests(
        tester,
        movies: 'Heat · Whiplash',
        music: 'Kate Bush · Kraftwerk · Die Ärzte',
        love: 'Night drives',
      ),
    );

    // Round 14: the Customize sub-screen (colour wheel + mock-bubble
    // preview on top; frame designer below). Frame values are set AFTER
    // any drag — the designer sliders seek on pointer contact, so a drag
    // landing on a track would leave the shot at whatever it crossed.
    Future<void> setDesignerFrame(WidgetTester tester) async {
      final BuildContext context =
          tester.element(find.byType(CustomizeScreen));
      final ProviderContainer container =
          ProviderScope.containerOf(context, listen: false);
      final PhoneOsNotifier notifier =
          container.read(phoneOsProvider.notifier);
      notifier.setFrameShape(0.35);
      notifier.setFrameThickness(3);
      notifier.setFrameGlowBlur(10);
    }

    await _capture(
      tester,
      'review-customize',
      const CustomizeScreen(),
      prepare: () => setDesignerFrame(tester),
    );

    await _capture(
      tester,
      'review-customize-frame',
      const CustomizeScreen(),
      prepare: () async {
        await tester.dragFrom(const Offset(320, 520), const Offset(0, -420));
        await setDesignerFrame(tester);
      },
    );

    // QA pass 2 (German), dragged down to the interests fields. The
    // fields hydrate from the same prefs the profile-de capture
    // saved through interestsProvider, so this shot and that one are
    // the two ends of the Customize -> Profile chain.
    await _capture(
      tester,
      'review-customize-de',
      const CustomizeScreen(),
      hostWrapper: _hostGerman,
      prepare: () async {
        await tester.dragFrom(const Offset(320, 520), const Offset(0, -640));
        await tester.pump(const Duration(milliseconds: 300));
      },
    );

    await _capture(
      tester,
      'review-home-accent',
      const PhoneHomeScreen(),
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(PhoneHomeScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        container.read(phoneOsProvider.notifier).setAccent(
              const HsvAccent(hue: 89, saturation: 0.79, value: 0.80),
            );
      },
    );

    // Final sweep: frame-designer accent home in German and French.
    for (final (String suffix, Widget Function(Widget) host) in <(
      String,
      Widget Function(Widget),
    )>[
      ('de', _hostGerman),
      ('fr', _hostFrench),
    ]) {
      await _capture(
        tester,
        'review-home-accent-$suffix',
        const PhoneHomeScreen(),
        hostWrapper: host,
        prepare: () async {
          final BuildContext context =
              tester.element(find.byType(PhoneHomeScreen));
          final ProviderContainer container =
              ProviderScope.containerOf(context, listen: false);
          container.read(phoneOsProvider.notifier).setAccent(
                const HsvAccent(hue: 89, saturation: 0.79, value: 0.80),
              );
        },
      );
    }

    // Closer 3: the Home profile disc wearing the frame designer's
    // values live (fully squared corners, thickest ring, full glow).
    await _capture(
      tester,
      'review-home-frame',
      const PhoneHomeScreen(),
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(PhoneHomeScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        final notifier = container.read(phoneOsProvider.notifier);
        notifier.setAccent(
          const HsvAccent(hue: 200, saturation: 0.75, value: 0.85),
        );
        notifier.setFrameShape(1);
        notifier.setFrameThickness(4);
        notifier.setFrameGlowBlur(15);
      },
    );

    await _capture(tester, 'review-settings', const SettingsScreen());
    // Phase 1–2 proof: the same screen forced into German. The top
    // shot shows SOUND with the new Subtitles row; the second scrolls
    // to PLAYBACK so the Language row ('Sprache' → 'Deutsch') is in
    // frame. Captured at 360dp wide — German's longer words must
    // wrap, not clip.
    await _capture(
      tester,
      'review-settings-de',
      const SettingsScreen(),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-settings-de-language',
      const SettingsScreen(),
      hostWrapper: _hostGerman,
      prepare: () async {
        await tester.drag(find.byType(ListView), const Offset(0, -340));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Sprache'));
        // Sheet route installs during the first pump's build (slide
        // animation at 0); the second pump lets it settle into view.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    // QA pass 3 (French): Settings top + language sheet in FR.
    await _capture(
      tester,
      'review-settings-fr',
      const SettingsScreen(),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'review-settings-fr-language',
      const SettingsScreen(),
      hostWrapper: _hostFrench,
      prepare: () async {
        await tester.drag(find.byType(ListView), const Offset(0, -340));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Langue'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    await _capture(
      tester,
      'review-store',
      const StoreScreen(),
      // Nudge the list up a touch so the Relay Pack heading clears the
      // gesture pill instead of sitting underneath it at the fold.
      prepare: () async {
        await tester.drag(find.byType(ListView), const Offset(0, -80));
      },
    );
    await _capture(
      tester,
      'review-store-de',
      const StoreScreen(),
      hostWrapper: _hostGerman,
      prepare: () async {
        await tester.drag(find.byType(ListView), const Offset(0, -80));
      },
    );
    await _capture(
      tester,
      'review-store-fr',
      const StoreScreen(),
      hostWrapper: _hostFrench,
      prepare: () async {
        await tester.drag(find.byType(ListView), const Offset(0, -80));
      },
    );

    // The modal sheet the coin-shortage path opens: headline, premium
    // package panel and coin packs, then the needs-coins notice —
    // every locale, so the keyed copy is proven on glass.
    await _capture(
      tester,
      'review-store-sheet',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('en')),
    );
    await _capture(
      tester,
      'review-store-sheet-de',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('de')),
    );
    await _capture(
      tester,
      'review-store-sheet-fr',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('fr')),
    );
    await _capture(
      tester,
      'review-store-sheet-packs',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('en')),
      prepare: () async {
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, -320),
        );
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
    await _capture(
      tester,
      'review-store-sheet-bottom',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('en')),
      prepare: () async {
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, -560),
        );
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
    await _capture(
      tester,
      'review-store-sheet-bottom-de',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('de')),
      prepare: () async {
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, -560),
        );
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
    await _capture(
      tester,
      'review-store-sheet-bottom-fr',
      const StoreModalSheet(focusMultimedia: true),
      hostWrapper: _storeSheetHost(const Locale('fr')),
      prepare: () async {
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, -560),
        );
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
    await _capture(
      tester,
      'review-store-error',
      const StoreModalSheet(focusMultimedia: true, missingCoins: 15),
      hostWrapper: _storeSheetHost(const Locale('en')),
    );
    await _capture(
      tester,
      'review-store-error-de',
      const StoreModalSheet(focusMultimedia: true, missingCoins: 15),
      hostWrapper: _storeSheetHost(const Locale('de')),
    );
    await _capture(
      tester,
      'review-store-error-fr',
      const StoreModalSheet(focusMultimedia: true, missingCoins: 15),
      hostWrapper: _storeSheetHost(const Locale('fr')),
    );

    // The release form as a physical B.H. Holdings document: paper grain
    // letterhead, serif preamble, the signature line (the harness profile
    // is already 'Dana', so the signature and the system-log reference box
    // arrive pre-filled). Top shot for the letterhead and preamble; the
    // foot shot for the clauses, reference box and execution button.
    await _capture(
      tester,
      'review-release-form',
      const PlayerSetupScreen(),
    );
    await _capture(
      tester,
      'review-release-form-sign',
      const PlayerSetupScreen(),
      prepare: jumpToFoot,
    );

    // Final sweep: the release form in German and French.
    await _capture(
      tester,
      'review-release-form-de',
      const PlayerSetupScreen(),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-release-form-sign-de',
      const PlayerSetupScreen(),
      hostWrapper: _hostGerman,
      prepare: jumpToFoot,
    );
    await _capture(
      tester,
      'review-release-form-fr',
      const PlayerSetupScreen(),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'review-release-form-sign-fr',
      const PlayerSetupScreen(),
      hostWrapper: _hostFrench,
      prepare: jumpToFoot,
    );

    // The four episode-boundary screens, in the order a player meets them:
    // arrival announcement, chapter assembly, the end cliffhanger, and the
    // waiting hub. Captured last because the stinger autosaves on entry.
    await _capture(
      tester,
      'review-episode-arrival',
      EpisodeArrivalScreen(
        episodeNumber: 2,
        clearedEpisode: 1,
        onBegin: () {},
      ),
    );
    // Phase 1–2 proof, continued: the arrival card in German — the
    // Start button must widen for 'Starten', never clip it.
    await _capture(
      tester,
      'review-episode-arrival-de',
      EpisodeArrivalScreen(
        episodeNumber: 2,
        clearedEpisode: 1,
        onBegin: () {},
      ),
      hostWrapper: _hostGerman,
    );
    // Phase 4 proof: the translation overlay. German covers the
    // baked English lines on two shipped documents and re-sets them
    // from assets/translations/de.json.
    await _capture(
      tester,
      'review-doc-overlay-de',
      const _DocOverlayDemo(
        path: 'assets/images/documents/doc_jessica_waveform.jpg',
      ),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'review-doc-overlay-genome-de',
      const _DocOverlayDemo(
        path: 'assets/images/documents/doc_genome_match.jpg',
      ),
      hostWrapper: _hostGerman,
    );
    // Phase 3 proof: the caption pill as it rides the bottom of the
    // screen during a voice recording — German line, English audio.
    // Timed-cue progression shots: same voicemail at ~1s / ~3.5s /
    // ~6s into the 10s clip (German cues at 0 / 2.5 / 5 / 7.5).
    // runPrepareAsync is off so the bubble's simulated caption clock
    // advances only on the pumps below; post-prepare pumps off so
    // settling frames don't push past the intended cue.
    Future<void> playTo(Duration advance) async {
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(advance);
    }

    await _capture(
      tester,
      'review-subtitle-de-cue1',
      const _VoicemailDemo(),
      hostWrapper: _hostGerman,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 700)),
    );
    await _capture(
      tester,
      'review-subtitle-de-cue2',
      const _VoicemailDemo(),
      hostWrapper: _hostGerman,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 3200)),
    );
    await _capture(
      tester,
      'review-subtitle-de-cue3',
      const _VoicemailDemo(),
      hostWrapper: _hostGerman,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 5700)),
    );
    // QA pass 3 (French): the same timed cues in FR (cue 3 and 4 are
    // the long ones at 60/59 chars — the 2-line caption stress test).
    await _capture(
      tester,
      'review-subtitle-fr-cue1',
      const _VoicemailDemo(),
      hostWrapper: _hostFrench,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 700)),
    );
    await _capture(
      tester,
      'review-subtitle-fr-cue2',
      const _VoicemailDemo(),
      hostWrapper: _hostFrench,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 3200)),
    );
    await _capture(
      tester,
      'review-subtitle-fr-cue3',
      const _VoicemailDemo(),
      hostWrapper: _hostFrench,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 5700)),
    );
    await _capture(
      tester,
      'review-subtitle-fr-cue4',
      const _VoicemailDemo(),
      hostWrapper: _hostFrench,
      runPrepareAsync: false,
      postPreparePumps: false,
      prepare: () => playTo(const Duration(milliseconds: 7000)),
    );
    await _capture(
      tester,
      'review-episode-download',
      EpisodeAssembleScreen(episodeNumber: 1, onDone: () {}),
      prepare: () async {
        // Let the readiness inspection land (real asset checks), then run
        // the assembly ticker to completion: the assembled state with its
        // OPEN THE RELAY button is the screen's finished form.
        await Future<void>.delayed(const Duration(seconds: 2));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
      },
    );
    await _capture(
      tester,
      'review-episode-download-de',
      EpisodeAssembleScreen(episodeNumber: 1, onDone: () {}),
      hostWrapper: _hostGerman,
      prepare: () async {
        await Future<void>.delayed(const Duration(seconds: 2));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
      },
    );
    await _capture(
      tester,
      'review-episode-end',
      const EpisodeEndScreen(),
      prepare: () async {
        // Walk the whole stinger timeline (veil, cards, fades) until it hands
        // off to the cliffhanger card: relay offline, last known locations.
        for (int i = 0; i < 140; i++) {
          await tester.pump(const Duration(milliseconds: 500));
          if (find.text('LAST KNOWN LOCATIONS').evaluate().isNotEmpty) break;
        }
        await tester.pump(const Duration(milliseconds: 300));
        // Recast the cliffhanger as Episode 2's (the seed save finished
        // Episode 1), rebuild so it re-reads the slot, and give the cast
        // photographs frames to rasterize in.
        await _seedEpisode2Completion();
        ProviderScope.containerOf(
          tester.element(find.byType(EpisodeEndScreen)),
        ).invalidate(episodeWaitProvider);
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        // The cliffhanger only just built; prepare runs in the real async
        // zone, so a real delay here lets the cast photographs finish
        // decoding before the shutter, or the grid shoots with empty
        // avatar circles.
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await tester.pump();
      },
    );
    await _capture(
      tester,
      'review-episode-waiting',
      const EpisodeWaitingScreen(),
      prepare: () async {
        await _seedEpisode2Completion();
        ProviderScope.containerOf(
          tester.element(find.byType(EpisodeWaitingScreen)),
        ).invalidate(episodeWaitProvider);
        for (int i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      },
    );

    // Final sweep: episode end + waiting hub in German and French. The
    // stinger walk runs its full length (the EN text finder in the EN
    // capture never matches under a DE/FR host).
    Future<void> episodeEndPrepare() async {
      for (int i = 0; i < 140; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await _seedEpisode2Completion();
      ProviderScope.containerOf(
        tester.element(find.byType(EpisodeEndScreen)),
      ).invalidate(episodeWaitProvider);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();
    }

    Future<void> episodeWaitingPrepare() async {
      await _seedEpisode2Completion();
      ProviderScope.containerOf(
        tester.element(find.byType(EpisodeWaitingScreen)),
      ).invalidate(episodeWaitProvider);
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await _capture(
      tester,
      'review-episode-end-de',
      const EpisodeEndScreen(),
      hostWrapper: _hostGerman,
      prepare: episodeEndPrepare,
    );
    await _capture(
      tester,
      'review-episode-waiting-de',
      const EpisodeWaitingScreen(),
      hostWrapper: _hostGerman,
      prepare: episodeWaitingPrepare,
    );
    await _capture(
      tester,
      'review-episode-end-fr',
      const EpisodeEndScreen(),
      hostWrapper: _hostFrench,
      prepare: episodeEndPrepare,
    );
    await _capture(
      tester,
      'review-episode-waiting-fr',
      const EpisodeWaitingScreen(),
      hostWrapper: _hostFrench,
      prepare: episodeWaitingPrepare,
    );

    // Wallpaper rendering proof: an animated GIF must arrive as a GIF and
    // actually advance (two captures 600ms of pumps apart), while a JPG
    // renders as a still. The picker stores app-support paths; a temp
    // absolute path exercises the same renderer code.
    Future<void> setCaptureWallpaper(
      WidgetTester tester,
      File source,
      String tempName,
    ) async {
      final File copy = File('${Directory.systemTemp.path}/$tempName');
      await copy.writeAsBytes(await source.readAsBytes(), flush: true);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(PhoneHomeScreen)),
        listen: false,
      );
      container.read(phoneOsProvider.notifier).setCustomWallpaper(copy.path);
      // File images decode on the real event loop, which the harness's
      // post-prepare fake-time pumps cannot advance. A pump inside
      // runAsync may not build its frame before returning, so interleave:
      // pump (starts the load) -> real delay (IO + decode complete) ->
      // pump (paints it), repeated until the frame is on screen.
      for (int i = 0; i < 8; i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      await tester.pump();
    }

    await _capture(
      tester,
      'review-wallpaper-gif-a',
      const PhoneHomeScreen(),
      prepare: () => setCaptureWallpaper(
        tester,
        File('assets/images/wallpaper_capture.gif'),
        'ntb_wallpaper_a.gif',
      ),
    );
    await _capture(
      tester,
      'review-wallpaper-gif-b',
      const PhoneHomeScreen(),
      prepare: () async {
        await setCaptureWallpaper(
          tester,
          File('assets/images/wallpaper_capture.gif'),
          'ntb_wallpaper_b.gif',
        );
        // Advance the animation well past a full loop boundary relative to
        // shot A (100ms frames; the harness adds its own 6x120ms after
        // prepare, identically to both shots).
        for (int i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 150));
        }
      },
    );
    await _capture(
      tester,
      'review-wallpaper-jpg',
      const PhoneHomeScreen(),
      prepare: () => setCaptureWallpaper(
        tester,
        File('assets/images/sub_level_b_room.jpg'),
        'ntb_wallpaper.jpg',
      ),
    );

    // Blue lab: the resting blue beaker + Field Notes codex, a mid-pour
    // arc, and the Flashpoint explosion mid-burst.
    // Closer 3: inbox rows under seeded trust bands — the group averages
    // the cast (44/6 -> green), Jessica's DM is red, Kai's is yellow
    // (spec: trust-coloured rule per row).
    await isar.saveActive(const GameSaveState(
      environmentTime: '07:42 AM',
      variables: <String, dynamic>{
        'trust_abigail': 10,
        'trust_beatrice': 10,
        'trust_maya': 9,
        'trust_kathy': 9,
        'trust_jessica': 1,
        'trust_kai': 5,
      },
    ));
    await _capture(tester, 'review-inbox-trust', const PhoneInboxScreen());
    await isar.saveActive(const GameSaveState());

    await _capture(tester, 'review-blue-lab', const BlueLabScreen());
    // Closer 3: an amber pour into the resting blue — the stream and
    // the liquid tint shift (the AZ pour above is blue-on-blue).
    await _capture(
      tester,
      'review-blue-pour-amber',
      const BlueLabScreen(),
      postPreparePumps: false,
      runPrepareAsync: false,
      prepare: () async {
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.text('rinse'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('AM'));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 210));
      },
    );
    // Closer 3: smoke reaction (azure + crimson -> smokeFog spectacle).
    await _capture(
      tester,
      'review-blue-reaction-smoke',
      const BlueLabScreen(),
      postPreparePumps: false,
      runPrepareAsync: false,
      prepare: () async {
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.text('rinse'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('AZ'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP AZ tap did not pour (smoke)');
        await tester.pump(const Duration(milliseconds: 750));
        await tester.tap(find.text('CR'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP CR tap did not pour (smoke)');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 170));
        expect(find.text('REACTING'), findsOneWidget,
            reason: 'CAP CR settle did not react (smoke)');
        await tester.pump(const Duration(milliseconds: 600));
      },
    );
    // Closer 3: new-blend hue reaction (azure + verdant -> humGlow,
    // the liquid settles to the blend's own teal).
    await _capture(
      tester,
      'review-blue-reaction-hue',
      const BlueLabScreen(),
      postPreparePumps: false,
      runPrepareAsync: false,
      prepare: () async {
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.text('rinse'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('AZ'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP AZ tap did not pour (hue)');
        await tester.pump(const Duration(milliseconds: 750));
        await tester.tap(find.text('VE'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP VE tap did not pour (hue)');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 170));
        expect(find.text('REACTING'), findsOneWidget,
            reason: 'CAP VE settle did not react (hue)');
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    await _capture(
      tester,
      'review-blue-pour',
      const BlueLabScreen(),
      postPreparePumps: false,
      runPrepareAsync: false,
      prepare: () async {
        // Fake-time pumps: the pour controller advances step by step
        // (300ms into azure's ~504ms pour: stream mid-arc, tint rising).
        await tester.tap(find.text('rinse'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('AZ'));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 210));
      },
    );
    await _capture(
      tester,
      'review-blue-reaction',
      const BlueLabScreen(),
      postPreparePumps: false,
      runPrepareAsync: false,
      prepare: () async {
        // Fake-time pumps, staged exactly like the unit test that
        // proves this flow: small first pump after each tap (lets the
        // ticker register), then the long settle pump. The expects
        // name the stage if a tap ever misses again.
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.text('rinse'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('AM'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP AM tap did not pour');
        await tester.pump(const Duration(milliseconds: 750));
        await tester.tap(find.text('CR'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('MIXING'), findsOneWidget,
            reason: 'CAP CR tap did not pour');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 170));
        expect(find.text('REACTING'), findsOneWidget,
            reason: 'CAP CR settle did not react');
      },
    );

    // Notes editor, empty: borderless title + body on one surface,
    // TAG swatches under the hairline, monochrome toolbar.
    await _capture(
      tester,
      'review-notes-editor-empty',
      const NotesScreen(),
      runPrepareAsync: false,
      prepare: () async {
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      },
    );
    // Notes editor, typed + red tag: the hairline under the title
    // takes the tag colour, the checklist row renders below the body.
    await _capture(
      tester,
      'review-notes-editor-typed',
      const NotesScreen(),
      runPrepareAsync: false,
      prepare: () async {
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.enterText(find.byType(TextField).first, 'Harbor ledger');
        await tester.pump(const Duration(milliseconds: 120));
        await tester.enterText(
          find.byType(TextField).at(1),
          'Low tide at dawn. The ferry bell\n'
          'was still ringing when we reached\n'
          'the pier.\n'
          '- [ ] close the boathouse ledger',
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(find.byKey(const ValueKey<String>('note-tag-red')));
        await tester.pump(const Duration(milliseconds: 300));
      },
    );

    // QA pass 2 (German): the same editor, German chrome and text.
    await _capture(
      tester,
      'review-notes-editor-de',
      const NotesScreen(),
      hostWrapper: _hostGerman,
      runPrepareAsync: false,
      prepare: () async {
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.enterText(
          find.byType(TextField).first,
          'Hafenbuch vom Westpfeiler',
        );
        await tester.pump(const Duration(milliseconds: 120));
        await tester.enterText(
          find.byType(TextField).at(1),
          'Niedrigwasser bei Tagesanbruch. Die\n'
          'Fährglocke läutete noch, als wir den\n'
          'Pier erreichten.\n'
          '- [ ] das Bootshaus-Ledger schließen',
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(find.byKey(const ValueKey<String>('note-tag-red')));
        await tester.pump(const Duration(milliseconds: 300));
      },
    );

    // UI-pass evidence: the dossier at game start — no @location ever
    // emitted, no line exchanged. STATUS / LAST SEEN must read their
    // unknown defaults (the empty state is by design, not a dead bind).
    // Reset to a pristine save first: presence is runtime-only and dies
    // with the container; Maya's table and the thread rows re-seed.
    await isar.saveActive(const GameSaveState());
    await isar.saveMessages('dm_maya', const <ChatMessage>[]);
    await isar.saveThreads(ChatThreads.seed);
    await _capture(
      tester,
      'review-dossier-start',
      const CharacterProfileScreen(characterId: 'maya'),
      runPrepareAsync: false,
      prepare: () async {
        await tester.pump(const Duration(milliseconds: 120));
        for (int i = 0;
            i < 10 && find.textContaining('no sighting').evaluate().isEmpty;
            i++) {
          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -300),
          );
          await tester.pump(const Duration(milliseconds: 120));
        }
      },
    );
    // Localized store sets (de/fr): the same seven frames, in the same
    // order, under each locale's host with that locale's seeded history, so
    // the German and French Play listings show the game in German/French
    // instead of falling back to English screenshots. Captured as
    // phone-de-N / phone-fr-N; compose_play_assets.py routes them into
    // play/de/ and play/fr/. The opener's choice lines are the same
    // episode-2 texts the review-chat-choice captures use.
    await _seedHistory('de');
    await _capture(
      tester,
      'phone-de-1',
      const ChatRoomScreen(threadId: 'dm_kai'),
      hostWrapper: _hostGerman,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        unawaited(container.read(gameStateProvider.notifier).requestChoice(
          <NtbNode>[
            _reply(
              1,
              'Lassen wir Maya vorerst außen vor. Wenn sie der Maulwurf ist, warnt sie sie. Wenn nicht, beschützen wir sie.',
            ),
            _reply(
              2,
              'Maya, es tut mir so leid. Du hast das allein getragen. Du musst es nicht mehr allein tragen.',
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'Wir sagen ihr den Plan, wenn wir zum Aufbruch bereit sind. Nicht vorher. Aber sie muss es irgendwann wissen.',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          'dm_kai',
        ));
      },
    );
    await _capture(
      tester,
      'phone-de-2',
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'phone-de-3',
      const EvidenceVaultScreen(),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'phone-de-4',
      const TerminalScreen(
        puzzleId: 'p_maya_vent',
        difficulty: 'medium',
        targetFile: 'img_maya_vent_hallway.jpg',
        manual: true,
      ),
      hostWrapper: _hostGerman,
    );
    await _capture(
      tester,
      'phone-de-5',
      const ChatRoomScreen(threadId: 'dm_kai'),
      alignBlinkCursor: true,
      hostWrapper: _hostGerman,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        ProviderScope.containerOf(context)
            .read(gameStateProvider.notifier)
            .setChoiceForTest(
          <NtbNode>[
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': 'Nehmen wir zuerst das Beiboot.',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 1,
              partNumber: 1,
            ),
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': 'Funkt das Festland an, bevor wir losfahren.',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 2,
              partNumber: 1,
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'An den Pierwachen vorbei schleichen',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          threadId: 'dm_kai',
        );
      },
    );
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{
        'trust_abigail': 8,
        'trust_beatrice': 3,
        'trust_jessica': 6,
        'trust_maya': 7,
        'trust_kathy': 2,
        'trust_kai': 5,
        'trust_sister': 4,
        'trust_mom': 9,
        'secret_team_unlocked': true,
      },
    ));
    await _capture(
      tester,
      'phone-de-6',
      const PhoneInboxScreen(),
      hostWrapper: _hostGerman,
    );
    await isar.saveActive(const GameSaveState());
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_maya': 5},
    ));
    await _capture(
      tester,
      'phone-de-7',
      const CharacterProfileScreen(characterId: 'maya'),
      hostWrapper: _hostGerman,
    );

    await _seedHistory('fr');
    await _capture(
      tester,
      'phone-fr-1',
      const ChatRoomScreen(threadId: 'dm_kai'),
      hostWrapper: _hostFrench,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        final ProviderContainer container =
            ProviderScope.containerOf(context, listen: false);
        unawaited(container.read(gameStateProvider.notifier).requestChoice(
          <NtbNode>[
            _reply(
              1,
              'Laissons Maya en dehors pour l’instant. Si c’est la taupe, elle les préviendra. Si elle l’est pas, on la protège.',
            ),
            _reply(
              2,
              'Maya, je suis tellement désolée. Tu as porté ça seule. Tu n’as plus à le porter seule.',
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'On lui dit le plan quand on sera prêtes à bouger. Pas avant. Mais elle doit le savoir, tôt ou tard.',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          'dm_kai',
        ));
      },
    );
    await _capture(
      tester,
      'phone-fr-2',
      const ChatRoomScreen(threadId: 'group_island'),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'phone-fr-3',
      const EvidenceVaultScreen(),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'phone-fr-4',
      const TerminalScreen(
        puzzleId: 'p_maya_vent',
        difficulty: 'medium',
        targetFile: 'img_maya_vent_hallway.jpg',
        manual: true,
      ),
      hostWrapper: _hostFrench,
    );
    await _capture(
      tester,
      'phone-fr-5',
      const ChatRoomScreen(threadId: 'dm_kai'),
      alignBlinkCursor: true,
      hostWrapper: _hostFrench,
      prepare: () async {
        final BuildContext context =
            tester.element(find.byType(ChatRoomScreen));
        ProviderScope.containerOf(context)
            .read(gameStateProvider.notifier)
            .setChoiceForTest(
          <NtbNode>[
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': 'Prenons d’abord le canot.',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 1,
              partNumber: 1,
            ),
            NtbNode(
              name: 'reply',
              params: <String, String>{
                'text': 'Contactons le continent avant de bouger.',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 2,
              partNumber: 1,
            ),
            NtbNode(
              name: 'choice_locked',
              params: <String, String>{
                'text': 'Passer devant les gardes de la jetée',
                'cost': '25',
              },
              freeArgs: '',
              children: <NtbNode>[],
              lineNumber: 3,
              partNumber: 1,
            ),
          ],
          threadId: 'dm_kai',
        );
      },
    );
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{
        'trust_abigail': 8,
        'trust_beatrice': 3,
        'trust_jessica': 6,
        'trust_maya': 7,
        'trust_kathy': 2,
        'trust_kai': 5,
        'trust_sister': 4,
        'trust_mom': 9,
        'secret_team_unlocked': true,
      },
    ));
    await _capture(
      tester,
      'phone-fr-6',
      const PhoneInboxScreen(),
      hostWrapper: _hostFrench,
    );
    await isar.saveActive(const GameSaveState());
    await isar.saveActive(const GameSaveState(
      environmentTime: '02:52 AM',
      variables: <String, dynamic>{'trust_maya': 5},
    ));
    await _capture(
      tester,
      'phone-fr-7',
      const CharacterProfileScreen(characterId: 'maya'),
      hostWrapper: _hostFrench,
    );

    // Restore the English seed and a pristine save, so the shared mirror
    // is left exactly as the English captures expect it.
    await _seedHistory('en');
    await isar.saveActive(const GameSaveState());

  });
}

/// A `@reply` as the drawer receives it from the script.
NtbNode _reply(int line, String text) => NtbNode(
      name: 'reply',
      params: <String, String>{'text': text},
      freeArgs: '',
      children: const <NtbNode>[],
      lineNumber: line,
      partNumber: 1,
    );
