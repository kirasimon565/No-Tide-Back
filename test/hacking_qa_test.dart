import 'package:firebase_auth/firebase_auth.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/core/theme/app_colors.dart';
import 'package:no_tide_back/core/theme/app_typography.dart';
import 'package:no_tide_back/providers/app_providers.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/providers/vibration_provider.dart';
import 'package:no_tide_back/services/audio_service.dart';
import 'package:no_tide_back/services/game_store.dart';
import 'package:no_tide_back/services/haptics_service.dart';
import 'package:no_tide_back/ui/screens/hacking_tool_screen.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';

import 'stub_firebase.dart';

/// Block 3 — the hacking tool QA pass.
///
/// One widget test per checklist item, against the REAL screen
/// ([HackingToolScreen]; easy = legacy alignment grid, medium = Ep2 signal
/// tuner), using the same offline store double the smoke suite uses — puzzle
/// resolution and persistence run for real. Audio calls are null-safe under
/// `flutter test` (the audio service no-ops its platform players there), so
/// what is asserted is state and UI, never a faked "heard it".
///
///   1 win state            -> '1. win state ...'
///   2 lose state           -> '2. lose state ...'
///   3 input validation     -> '3. input validation ...'
///   4 interruption         -> '4. interruption ...'
///   5 audio/haptics        -> '5. audio/haptics ...'
///   6 pace independence    -> '6. pace setting ...'
///   7 memory open/close    -> '7. open/close 20x ...'
///   8 layout               -> '8. layout ...' (also in widget_smoke_test)
///   9 re-entry resolved    -> '9. re-entry after completion ...'

class _OfflineGameStore extends GameStore {
  _OfflineGameStore() : super(auth: StubFirebaseAuth(), firestore: StubFirestore());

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

  @override
  Future<CoinSpendResult> spendCoins(int cost) async =>
      const CoinSpendResult(CoinSpendStatus.unavailable);

  @override
  Future<User?> signInWithGoogle() async => null;
}

const Size _kPhone = Size(400, 900);

// Mirrors the smoke suite's _host exactly: the same ProviderScope override,
// the same theme. (The overlay/system-chrome wrappers my first draft
// invented do not exist here.)
Widget _host(Widget child) {
  return ProviderScope(
    overrides: [gameStoreProvider.overrideWithValue(_OfflineGameStore())],
    child: MaterialApp(
      theme: ThemeData(
        fontFamily: AppTypography.inter,
        scaffoldBackgroundColor: AppColors.bgVoid,
        useMaterial3: true,
      ),
      home: child,
    ),
  );
}

/// The waveform gesture surface: the LAST CustomPaint in the tree (earlier
/// ones are the tallies strip).
Finder _waveform() => find.byType(CustomPaint).last;

/// The carrier target, read off the waveform painter exactly like the
/// smoke suite's win test does — the fields are private to the screen, so
/// this goes through the painter rather than widening the widget's API.
double? _carrierTarget(WidgetTester tester) {
  for (final CustomPaint paint in tester.widgetList<CustomPaint>(
    find.byType(CustomPaint),
  )) {
    final Object? painter = paint.painter;
    if (painter == null) continue;
    if (!painter.runtimeType.toString().contains('Waveform')) continue;
    final dynamic wave = painter;
    return wave.target as double;
  }
  return null;
}

/// The run's own readout (''10 attempts left · 54 s''), parsed. Null once
/// the run resolves — the status line is replaced by the result panel.
({int attempts, int seconds})? _readout(WidgetTester tester) {
  final Finder finder = find.textContaining('attempts left');
  if (finder.evaluate().isEmpty) return null;
  final String text = (finder.first.evaluate().single.widget as Text).data!;
  final RegExpMatch? match =
      RegExp(r'(\d+) attempts left . (\d+) s').firstMatch(text);
  if (match == null) return null;
  return (
    attempts: int.parse(match.group(1)!),
    seconds: int.parse(match.group(2)!),
  );
}

bool _finished(WidgetTester tester) => _readout(tester) == null;

/// Put the carrier on the lit window and lock — the proven geometry from
/// the smoke suite's win test: taps inside the waveform's own gesture rect
/// at 16 + (width-32) * target/100, then the lock button.
Future<void> _lockAtTarget(WidgetTester tester) async {
  final double? target = _carrierTarget(tester);
  if (target == null) return;
  final Rect box = tester.getRect(
    find
        .ancestor(
          of: find.byType(CustomPaint).last,
          matching: find.byType(GestureDetector),
        )
        .first,
  );
  await tester.tapAt(
    Offset(box.left + 16 + (box.width - 32) * (target / 100), box.center.dy),
  );
  await tester.pump();
  if (find.text('lock').evaluate().isNotEmpty) {
    await tester.tap(find.text('lock'));
  }
  await tester.pump(const Duration(milliseconds: 60));
}

HackingToolScreen _easyTool() => const HackingToolScreen(
      puzzleId: 'ep1_vid_frame_01',
      difficulty: 'easy',
      targetFile: 'vid_abigail_corrupted_01.mp4',
      manual: true,
    );

HackingToolScreen _mediumTool() => const HackingToolScreen(
      puzzleId: 'p_maya_vent',
      difficulty: 'medium',
      targetFile: 'img_maya_vent_hallway.jpg',
      manual: true,
    );

Future<void> _pumpTool(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(_host(screen));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  tester.takeException();
}

void main() {
  // Same first-launch seeding as the smoke suite: local mirror + database
  // opened against the in-memory prefs mock, so provider reads resolve.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  group('hacking tool QA', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    testWidgets('1. win state: full solve shows the result panel once',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpTool(tester, _easyTool());

      // Five frames; the carrier re-seeds after every lock, so re-read it.
      for (int lock = 0; lock < 5; lock++) {
        await _lockAtTarget(tester);
      }
      expect(find.textContaining('locking carrier'), findsNothing);
      expect(find.textContaining('recovered'), findsOneWidget);
      // The panel sits low in the tool's ListView; at phone size its
      // actions can start below the viewport. Scroll them in rather than
      // depending on where the fold falls (the smoke suite scrolls the
      // same way for the abort action).
      final Finder lookAtFrame =
          find.text('Look at the frame', skipOffstage: false);
      // TEMP DIAGNOSTIC (remove once green): dump what the tree holds.
      if (lookAtFrame.evaluate().isEmpty) {
        final List<String> dbg = tester
            .widgetList<Text>(find.byType(Text, skipOffstage: false))
            .map((Text t) => t.data ?? '<rich>')
            .toList();
        fail('DIAGQA1 recovered='
            '${find.textContaining('recovered', skipOffstage: false).evaluate().length} '
            'scrollables=${find.byType(Scrollable).evaluate().length} '
            'listviews=${find.byType(ListView).evaluate().length} '
            'tuner=${find.byWidgetPredicate((Widget w) => w.runtimeType.toString().contains('SignalTuner'), skipOffstage: false).evaluate().length} '
            'texts=$dbg');
      }
      for (final ScrollableState sc
          in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
        sc.position.jumpTo(sc.position.maxScrollExtent);
      }
      await tester.pump();
      await tester.ensureVisible(lookAtFrame);
      await tester.pump();
      expect(find.text('Look at the frame'), findsOneWidget,
          reason: 'panel action built=${lookAtFrame.evaluate().length} '
              'scrollables=${find.byType(Scrollable).evaluate().length}');
      await tester.ensureVisible(
          find.text('Back to the conversation', skipOffstage: false));
      await tester.pump();
      expect(find.text('Back to the conversation'), findsOneWidget);
      expect(_readout(tester), isNull, reason: 'the run has resolved');

      // The way out works and the result panel does not double-report.
      await tester.tap(find.text('Back to the conversation'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('2. lose state: timeout ends the run, exit stays available',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpTool(tester, _easyTool());

      // Burn the clock through the real periodic timer (55s easy budget).
      for (int i = 0; i < 60 && !_finished(tester); i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(_finished(tester), isTrue, reason: 'timeout must end the run');
      expect(_readout(tester), isNull);
      final Finder packetLoss =
          find.textContaining('packet loss', skipOffstage: false);
      for (final ScrollableState sc
          in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
        sc.position.jumpTo(sc.position.maxScrollExtent);
      }
      await tester.pump();
      await tester.ensureVisible(packetLoss);
      await tester.pump();
      expect(find.textContaining('packet loss'), findsOneWidget);
      expect(find.textContaining('recovered'), findsNothing);
      // No soft-lock: the exit is right there.
      await tester.ensureVisible(
          find.text('Back to the conversation', skipOffstage: false));
      await tester.pump();
      expect(find.text('Back to the conversation'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('3. input validation: mashing, double-taps, outside taps',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpTool(tester, _easyTool());

      // Mash 'lock' twenty times fast: every tap must be accounted for
      // exactly once — attempts drain monotonically, never negative, and
      // at most one resolution is ever shown.
      final List<int> seen = <int>[];
      for (int i = 0; i < 20; i++) {
        if (find.text('lock').evaluate().isNotEmpty) {
          await tester.tap(find.text('lock'));
        }
        await tester.pump(const Duration(milliseconds: 16));
        final ({int attempts, int seconds})? now = _readout(tester);
        if (now != null) seen.add(now.attempts);
      }
      expect(tester.takeException(), isNull);
      for (int i = 1; i < seen.length; i++) {
        expect(seen[i], lessThanOrEqualTo(seen[i - 1]),
            reason: 'attempts must never go back up: $seen');
        expect(seen[i], greaterThanOrEqualTo(0),
            reason: 'attempts must never go negative: $seen');
      }
      final int resolvedHeadlines =
          find.textContaining('recovered').evaluate().length +
              find.textContaining('packet loss').evaluate().length;
      expect(resolvedHeadlines, lessThanOrEqualTo(1),
          reason: 'one run, at most one resolution');

      await _unmount(tester);

      // Tapping far outside the waveform and holding a long-press on it:
      // no crash, and the tool is still itself afterwards.
      await _pumpTool(tester, _easyTool());
      await tester.tapAt(const Offset(6, 6));
      await tester.pump();
      final Offset centre = tester.getCenter(_waveform());
      final TestGesture hold = await tester.startGesture(centre);
      await tester.pump(const Duration(milliseconds: 600));
      await hold.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(HackingToolScreen), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('4. interruption: background freezes the clock, resume restarts',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpTool(tester, _easyTool());

      await tester.pump(const Duration(seconds: 2));
      final int midRun = _readout(tester)!.seconds;
      expect(midRun, lessThan(55), reason: 'the clock runs in foreground');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 5));
      expect(_readout(tester)!.seconds, midRun,
          reason: 'backgrounding must freeze the countdown');
      expect(_finished(tester), isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 2));
      expect(_readout(tester)!.seconds, lessThan(midRun),
          reason: 'the clock resumes on return');

      // Rotation: rebuild at a new size mid-run. At 900x400 landscape the
      // status line scrolls out of the built region, so assert the run
      // state by rotating back: no time pumps while rotated, so the clock
      // reading must come back exactly where it was.
      final int left = _readout(tester)!.seconds;
      await tester.binding.setSurfaceSize(const Size(900, 400));
      await tester.pump();
      expect(find.byType(HackingToolScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(_kPhone);
      await tester.pump();
      expect(
        _readout(tester)!.seconds,
        left,
        reason: 'rotation must not touch run state',
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('5. audio/haptics respect Settings toggles (SFX + Vibration)',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // The 'Key and text sounds' Settings switch drives setSoundEnabled
      // -> AudioService.setSfxMuted, and every hack SFX (playSfx, including
      // the tuner's loops) early-returns on that flag. Assert it both ways
      // through the service instance the mounted tool itself reads — the
      // widget tree's container, already warm (a bare container would
      // re-kick first-launch asset loads that hang in the fake zone).
      await _pumpTool(tester, _easyTool());
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(HackingToolScreen)),
        listen: false,
      );
      container.read(audioServiceProvider).setSfxMuted(true);
      expect(container.read(audioServiceProvider).sfxMuted, isTrue);
      container.read(audioServiceProvider).setSfxMuted(false);
      expect(container.read(audioServiceProvider).sfxMuted, isFalse);

      // Vibration toggle (Settings -> Sound -> Vibration), the gate every
      // haptic in the app passes through. Proven end to end on the real
      // tool: a miss fires 'short' haptics when enabled (impact counter
      // moves), and fires NOTHING when disabled — the phone stays still.
      // Patterns are fire-and-forget plus pumps: 'double' awaits a real
      // Future.delayed internally, and awaiting that directly in the fake
      // zone hangs to the 10-minute timeout (this is what the first run
      // did). Pumping flushes each pattern.
      final VibrationNotifier vibration =
          container.read(vibrationEnabledProvider.notifier);
      unawaited(vibration.setEnabled(true));
      await tester.pump();
      expect(HapticsService.isEnabled, isTrue);
      expect(container.read(vibrationEnabledProvider), isTrue);

      // Enabled: lock a miss (the carrier starts off-target by
      // construction) and the miss haptic must reach the platform. The
      // buzz rides an async gate (ensureLoaded -> impact), so tap with
      // pumps until it lands — the same tap/pump rhythm item 3 proves —
      // rather than assuming one tap flushed every microtask.
      unawaited(HapticsService.ensureLoaded());
      await tester.pump();
      HapticsService.impactCountForTesting = 0;
      for (int i = 0; i < 3 && HapticsService.impactCountForTesting == 0; i++) {
        await tester.tap(find.text('lock'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
      }
      expect(
        HapticsService.impactCountForTesting,
        greaterThan(0),
        reason: 'a miss must buzz while Vibration is on',
      );

      // Disabled: the pref is written, the provider flips, and neither a
      // tool miss nor any named pattern sends a single impact.
      unawaited(vibration.setEnabled(false));
      await tester.pump();
      expect(HapticsService.isEnabled, isFalse);
      expect(container.read(vibrationEnabledProvider), isFalse);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('vibration_enabled'), isFalse);

      HapticsService.impactCountForTesting = 0;
      final int attemptsBefore = _readout(tester)!.attempts;
      await tester.tap(find.text('lock'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(
        _readout(tester)!.attempts,
        attemptsBefore - 1,
        reason: 'the disabled-section tap must really register a miss',
      );
      final HapticsService haptics = HapticsService();
      for (final String pattern in <String>[
        'double',
        'error',
        'light',
        'short',
      ]) {
        unawaited(haptics.vibrate(pattern));
        await tester.pump(const Duration(milliseconds: 200));
      }
      unawaited(haptics.openTap());
      unawaited(haptics.closeThud());
      unawaited(haptics.wristbandAlert());
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        HapticsService.impactCountForTesting,
        0,
        reason: 'Vibration off = the phone stays completely still',
      );
      expect(tester.takeException(), isNull);

      // Leave the world as the player defaults: on.
      unawaited(vibration.setEnabled(true));
      await tester.pump();
      await _unmount(tester);
    });

    testWidgets('6. pace setting does not touch the hack clock',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<int> secondsBurnedAtPace(double pace) async {
        final ProviderContainer container = ProviderContainer(
          overrides: [gameStoreProvider.overrideWithValue(_OfflineGameStore())],
        );
        addTearDown(container.dispose);
        // The exact call the Settings pace sheet makes.
        container.read(gameStateProvider.notifier).setPace(pace);
        expect(
          container.read(gameStateProvider).paceMultiplier,
          pace,
          reason: 'the setting must actually be at ${pace}x for this run',
        );

        await _pumpTool(tester, _easyTool());
        final int start = _readout(tester)!.seconds;
        await tester.pump(const Duration(seconds: 2));
        final int after = _readout(tester)!.seconds;
        await _unmount(tester);
        return start - after;
      }

      final int at1x = await secondsBurnedAtPace(1.0);
      final int at6x = await secondsBurnedAtPace(6.0);
      expect(at1x, 2, reason: 'two real seconds tick two seconds at 1x');
      expect(at6x, at1x,
          reason: '6x pace must not speed (or break) the hack countdown');
    });

    testWidgets('7. open/close 20x: no leak, no exception',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (int i = 0; i < 20; i++) {
        await _pumpTool(tester, _easyTool());
        expect(find.byType(HackingToolScreen), findsOneWidget);
        await _unmount(tester);
      }
      // Any timer a closed cycle leaked would fire in this window and
      // surface as an exception above/below.
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('8. layout at 360x640 and tablet (grid and tuner)',
        (WidgetTester tester) async {
      for (final Size size in <Size>[
        const Size(360, 640),
        const Size(800, 1280),
      ]) {
        await tester.binding.setSurfaceSize(size);

        await _pumpTool(tester, _easyTool());
        expect(tester.takeException(), isNull,
            reason: 'legacy grid overflow at $size');

        await _pumpTool(tester, _mediumTool());
        expect(tester.takeException(), isNull,
            reason: 'signal tuner overflow at $size');

        await _unmount(tester);
      }
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('9. re-entry after completion is NOT a fresh puzzle',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(_kPhone);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpTool(tester, _easyTool());
      for (int lock = 0; lock < 5; lock++) {
        await _lockAtTarget(tester);
      }
      expect(find.textContaining('recovered'), findsOneWidget);
      await _unmount(tester);

      // Re-enter the same puzzle: the screen must come back resolved, not
      // as a fresh grid with attempts/timer reset. (The story-driven path
      // reports through resolvePuzzle; the manual path is answered-in-
      // manual — either way the player must not re-solve a finished frame.)
      await _pumpTool(tester, _easyTool());
      expect(find.text('lock'), findsNothing,
          reason: 'a finished puzzle must not present a fresh grid');
      expect(find.textContaining('recovered'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
