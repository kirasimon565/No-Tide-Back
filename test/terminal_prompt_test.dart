import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/core/theme/app_colors.dart';
import 'package:no_tide_back/core/theme/app_typography.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/providers/app_providers.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/services/game_store.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/ui/screens/terminal_screen.dart';

import 'stub_firebase.dart';

/// The relay terminal as a real shell: type-to-run prompt, tap-to-insert
/// filenames, first-launch tutorial, episode-gated tools, and a header
/// wired to the story's network state. Covers the prompt spec items
/// (a) typed `ls`, (b) tap-insert-then-enter, (c) tutorial first frame,
/// (d) SIG drop under a jammer, (e) per-episode tool gating, and
/// (f) the `~/{name}` unknown-file regression — in EN, with DE/FR spot
/// checks on the localized paths.

class _OfflineGameStore extends GameStore {
  _OfflineGameStore()
      : super(auth: StubFirebaseAuth(), firestore: StubFirestore());

  @override
  Stream<Map<String, dynamic>?> watchPlayer() =>
      Stream<Map<String, dynamic>?>.value(<String, dynamic>{
        'coins': 120,
        'multimediaUnlocked': false,
      });

  @override
  Future<Map<String, dynamic>?> fetchPlayer() async =>
      <String, dynamic>{
        'coins': 120,
        'multimediaUnlocked': false,
      };

  @override
  Future<CoinSpendResult> spendCoins(int cost) async =>
      const CoinSpendResult(CoinSpendStatus.unavailable);

  @override
  Future<User?> signInWithGoogle() async => null;
}

void _usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2700);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _host(
  Widget child, {
  String locale = 'en',
  ProviderContainer? container,
}) {
  final MaterialApp app = MaterialApp(
    theme: ThemeData(
      fontFamily: AppTypography.inter,
      scaffoldBackgroundColor: AppColors.bgVoid,
      useMaterial3: true,
    ),
    locale: Locale(locale),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      ...AppLocalizations.delegates,
    ],
    home: child,
  );
  if (container != null) {
    return UncontrolledProviderScope(container: container, child: app);
  }
  return ProviderScope(
    overrides: [gameStoreProvider.overrideWithValue(_OfflineGameStore())],
    child: app,
  );
}

Future<void> _pumpMenu(
  WidgetTester tester, {
  String locale = 'en',
  ProviderContainer? container,
}) async {
  // Force a fresh mount: pumpWidget with an identical type chain would
  // otherwise REUSE the previous test's _TerminalMenuState (scrollback,
  // tutorial step and all), since elements are reused when type+key match.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    _host(const TerminalScreen.menu(), locale: locale, container: container),
  );
  await tester.pump();
  // The shell boots async (prefs -> tutorial flag -> first listing); on a
  // cold first pump that lands after the opening frames, so wait (bounded)
  // for the listing instead of asserting against a pre-boot tree. The echo
  // and file rows are RichText spans, hence findRichText throughout.
  for (int i = 0; i < 30; i++) {
    if (find.textContaining('ls -l ~', findRichText: true).evaluate().isNotEmpty) break;
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Diagnostic tail: every plain [Text] in the tree (offstage included),
/// filtered to terminal-relevant lines so a failure prints compactly.
String _plainTail(WidgetTester tester) {
  final List<String> texts = tester
      .widgetList<Text>(find.byType(Text, skipOffstage: false))
      .map((Text w) => w.data ?? '<null>')
      .toList();
  final List<String> rich = tester
      .widgetList<RichText>(find.byType(RichText, skipOffstage: false))
      .map((RichText r) => r.text.toPlainText())
      .toList();
  String scroll = '';
  try {
    final ScrollableState st = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    scroll =
        'px=${st.position.pixels.toInt()} max=${st.position.maxScrollExtent.toInt()}';
  } catch (_) {}
  final String tailT = texts.reversed.take(9).join(' | ');
  final String tailR = rich.reversed.take(9).join(' | ');
  return '$scroll TAIL<$tailT> RTAIL<$tailR>';
}

/// Submits through the field's controller + onSubmitted. The keyboard
/// path (enterText + done) delivered an empty command in the gating
/// tests only, leaving the echo-only trace in the tree.
Future<void> _submitDirect(WidgetTester tester, String command) async {
  final TextField field = tester.widget<TextField>(find.byType(TextField));
  expect(
    field.onSubmitted,
    isNotNull,
    reason: 'prompt field onSubmitted null; controller=${field.controller?.text}',
  );
  field.controller!.text = command;
  await tester.pump();
  expect(
    field.controller!.text,
    command,
    reason: 'controller lost the submitted text across the pump',
  );
  field.onSubmitted?.call(command);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(
    field.controller!.text,
    isEmpty,
    reason: '_execute never entered (controller not cleared by submit)',
  );
}

/// Scrolls the terminal list until [target] is built and visible.
/// (Positional jumpTo raced extent estimation and drags did not engage
/// on the row-covered list; scrollUntilVisible drives the viewport the
/// way the store-asset harness opens conversations.)
Future<void> _scrollToFoot(WidgetTester tester, Finder target) async {
  try {
    await tester.scrollUntilVisible(
      target,
      250,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
      maxScrolls: 80,
    );
  } catch (_) {
    // Fall through: the caller's dump expect names what rendered.
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _submit(WidgetTester tester, String command) async {
  await tester.enterText(find.byType(TextField), command);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Seeds the active save's part, then builds a container whose notifier
/// hydrates from it — the cold-start ordering the episode tests use.
Future<ProviderContainer> _containerAtPart(
  WidgetTester tester,
  int partNumber,
) async {
  await tester.runAsync(() async {
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(partNumber: partNumber),
    );
  });
  final ProviderContainer container = ProviderContainer(
    overrides: [gameStoreProvider.overrideWithValue(_OfflineGameStore())],
  );
  final ProviderSubscription<GameScreenState> keep =
      container.listen<GameScreenState>(gameStateProvider, (_, __) {});
  addTearDown(() {
    keep.close();
    container.dispose();
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // Episode 1 by default: part 1. Tests that need Episode 2 re-seed.
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(partNumber: 1),
    );
  });

  testWidgets('(a) typing ls re-lists the directory', (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester);

    expect(find.textContaining('ls -l ~', findRichText: true), findsOneWidget);
    await _submit(tester, 'ls');
    expect(find.textContaining('ls -l ~', findRichText: true), findsNWidgets(2));
    expect(find.textContaining('decrypt_tool.sh'), findsWidgets);
  });

  testWidgets('(b) tapping a file inserts it; enter runs it', (tester) async {
    _usePhoneSize(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'terminal_tutorial_seen': true,
    });
    await _pumpMenu(tester);

    final Finder row = find.descendant(
      of: find.byType(ListView),
      matching: find.textContaining('./decrypt_tool.sh', findRichText: true),
    );
    await tester.ensureVisible(row.first);
    await tester.tap(row.first);
    await tester.pump();

    final TextField field = tester.widget(find.byType(TextField));
    expect(field.controller!.text, './decrypt_tool.sh');
    // Inserted, not run.
    expect(find.text('[ EXECUTE ]'), findsNothing);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('[ EXECUTE ]'), findsOneWidget);
  });

  testWidgets('(c) first launch auto-runs cat readme behind the tutorial',
      (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester);

    // The readme was auto-catted and step 1 of the guided hint is showing.
    expect(find.textContaining('operator notes'), findsOneWidget);
    expect(
      find.textContaining('type ls to list the files'),
      findsOneWidget,
    );

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.textContaining('type ./name.sh'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(
      find.textContaining('tap a file in the listing'),
      findsOneWidget,
    );

    await tester.tap(find.text('Got it'));
    await tester.pump();
    expect(find.text('Got it'), findsNothing);
    expect(find.textContaining('tap a file in the listing'), findsNothing);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('terminal_tutorial_seen'), isTrue);

    // Returning players see the normal prompt, no tutorial.
    await tester.pumpWidget(const SizedBox());
    await _pumpMenu(tester);
    expect(find.text('Next'), findsNothing);
    expect(find.textContaining('type ls to list the files'), findsNothing);
  });

  testWidgets('(c2) typing along advances the tutorial', (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester);
    expect(find.textContaining('type ls to list the files'), findsOneWidget);

    await _submit(tester, 'ls');
    expect(find.textContaining('type ./name.sh'), findsOneWidget);
  });

  testWidgets('(e) Episode 1: tuner is locked, decrypt is live',
      (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester);

    expect(
      find.textContaining('(locked)', findRichText: true),
      findsWidgets,
    );
    final ProviderContainer eContainer = ProviderScope.containerOf(
      tester.element(find.byType(TerminalScreen)),
    );
    expect(
      eContainer.read(gameStateProvider.notifier).playerEpisode,
      1,
      reason: 'Episode 1 save must resolve before the gating asserts',
    );
    List<String> plainsNow() => tester
        .widgetList<Text>(find.byType(Text, skipOffstage: false))
        .map((Text w) => w.data ?? '')
        .toList();
    String scrollNow() {
      try {
        final ScrollableState st = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        return 'px=${st.position.pixels.toInt()}'
            '/max=${st.position.maxScrollExtent.toInt()}';
      } catch (_) {
        return 'ERR';
      }
    }

    final int basePads = tester.widgetList(find.byType(Padding)).length;
    final int basePlain = plainsNow().length;
    final String baseScroll = scrollNow();
    await _submitDirect(tester, 'zzzprobe123');
    final List<String> mid = plainsNow();
    final bool midNotFound =
        mid.any((String t) => t.contains('command not found: zzzprobe123'));
    final String midScroll = scrollNow();
    await _scrollToFoot(
      tester,
      find.textContaining('command not found: zzzprobe123'),
    );
    final List<String> after = plainsNow();
    expect(
      'basePads=$basePads basePlain=$basePlain baseScroll=$baseScroll '
      'midNotFound=$midNotFound midScroll=$midScroll '
      'afterNotFound=${after.any((String t) => t.contains('command not found: zzzprobe123'))} '
      'plainN=${after.length} pads=${tester.widgetList(find.byType(Padding)).length} '
      'endScroll=${scrollNow()} '
      'plains=${after.map((String t) => t.length > 22 ? t.substring(0, 22) : t).join('§')}',
      contains('PROBE-NEVER'),
      reason: 'nuclear diagnostic 3',
    );
    expect(
      find.text('[ RUN TRANSMISSION ]'),
      findsNothing,
      reason: 'ep1 submit launched the tuner instead of locking it',
    );
    await _scrollToFoot(
      tester,
      find.textContaining('is not available on this relay'),
    );
    expect(_plainTail(tester), contains('is not available on this relay'));
    expect(
      find.textContaining('is not available on this relay'),
      findsOneWidget,
    );
    expect(find.text('[ RUN TRANSMISSION ]'), findsNothing);
  });

  testWidgets('(d) header SIG follows the network environment',
      (tester) async {
    _usePhoneSize(tester);
    final ProviderContainer container = await _containerAtPart(tester, 1);
    await _pumpMenu(tester, container: container);
    expect(find.text('SIG ████'), findsOneWidget);

    container
        .read(gameStateProvider.notifier)
        .onEnvironment(network: 'JAMMER');
    await tester.pump();
    expect(find.text('SIG █░░░'), findsOneWidget);

    container
        .read(gameStateProvider.notifier)
        .onEnvironment(network: 'OFFLINE');
    await tester.pump();
    expect(find.text('SIG ░░░░'), findsOneWidget);
  });

  testWidgets('(e2) Episode 2: decrypt is locked, tuner is live',
      (tester) async {
    _usePhoneSize(tester);
    await IsarService.instance.saveActive(
      GameSaveState.fresh.copyWith(partNumber: 5),
    );
    await _pumpMenu(tester);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TerminalScreen)),
    );
    expect(
      container.read(gameStateProvider.notifier).playerEpisode,
      2,
      reason: 'Episode 2 save must resolve before the gating asserts',
    );

    await _submitDirect(tester, './decrypt_tool.sh');
    expect(
      find.text('[ EXECUTE ]'),
      findsNothing,
      reason: 'ep2 submit launched decrypt instead of locking it',
    );
    await _scrollToFoot(
      tester,
      find.textContaining('is not available on this relay'),
    );
    expect(_plainTail(tester), contains('is not available on this relay'));
    expect(
      find.textContaining('is not available on this relay'),
      findsOneWidget,
    );
    expect(find.text('[ EXECUTE ]'), findsNothing);

    await _submitDirect(tester, './signal_tuner.sh');
    expect(find.text('[ RUN TRANSMISSION ]'), findsOneWidget);
  });

  testWidgets('(f) no ~/{name} ever renders as a file error', (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester);

    expect(find.textContaining('~/.player'), findsNothing);
    expect(find.textContaining('unknown file'), findsNothing);
    expect(find.textContaining('~/.'), findsNothing);

    await _submit(tester, 'garbage');

    expect(
      find.textContaining('command not found: garbage'),
      findsOneWidget,
    );
    // The name only ever appears in the prompt position.
    expect(find.textContaining('~/.player'), findsNothing);
    expect(find.textContaining('@relay:~\$'), findsWidgets);
  });

  testWidgets('DE: locked tool says so in German, commands stay English',
      (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester, locale: 'de');

    await _submit(tester, './signal_tuner.sh');
    expect(find.textContaining('nicht verfügbar'), findsOneWidget);
  });

  testWidgets('DE: tap-insert then enter launches the decrypt tool',
      (tester) async {
    _usePhoneSize(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'terminal_tutorial_seen': true,
    });
    await _pumpMenu(tester, locale: 'de');

    final Finder row = find.descendant(
      of: find.byType(ListView),
      matching: find.textContaining('./decrypt_tool.sh', findRichText: true),
    );
    await tester.ensureVisible(row.first);
    await tester.tap(row.first);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      './decrypt_tool.sh',
    );

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('[ AUSFÜHREN ]'), findsOneWidget);
  });

  testWidgets('FR: tutorial first frame is localized', (tester) async {
    _usePhoneSize(tester);
    await _pumpMenu(tester, locale: 'fr');

    expect(find.textContaining('tapez ls pour voir'), findsOneWidget);
    expect(find.text('Suivant'), findsOneWidget);
  });
}
