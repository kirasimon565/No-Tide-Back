// DEAD RECKONING: drive a full crossing — set sail from the south cove,
// steer for the far light through fog and tide, and prove the wake lands
// in the minigame's walled preferences (and nowhere in the story state:
// the screen imports no game provider at all).
//
// The host installs localization delegates like every other screen host
// in this suite: the bare-English fallback map is empty by design, so a
// delegate-less host renders raw keys ('dr.start') instead of 'Set sail'.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show HitTestEntry, HitTestResult;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/ui/screens/dead_reckoning_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host() => ProviderScope(
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.delegates,
        home: const DeadReckoningScreen(),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('a full crossing logs its wake', (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('SET SAIL'), findsOneWidget);
    await tester.tap(find.text('SET SAIL'));
    await tester.pump(const Duration(milliseconds: 100));

    final Finder chart = find.byKey(const Key('dr_chart'));
    expect(chart, findsOneWidget);
    final Rect rect = tester.getRect(chart);
    final Offset goal =
        rect.topLeft + Offset(rect.width * 0.90, rect.height * 0.14);

    bool done = false;
    for (int i = 0; i < 400 && !done; i++) {
      // Re-aim at the far light: the tide keeps arguing with the course,
      // so the heading is corrected the way a player corrects it.
      await tester.dragFrom(rect.center, goal - rect.center);
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Aground.').evaluate().isNotEmpty) {
        fail('ran aground on iteration $i');
      }
      done = find.text('Crossing complete').evaluate().isNotEmpty;
    }
    expect(done, isTrue, reason: 'the crossing never completed');

    // Let the fire-and-forget persist land before reading the book.
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('ntb.dead_reckoning.crossings.v1'), 1);
    final String? wakes = prefs.getString('ntb.dead_reckoning.wakes.v1');
    expect(wakes, isNotNull);
    expect(wakes, startsWith('[[['));
    // The wake runs from the cove toward the light: many points logged.
    expect(wakes!.length, greaterThan(200));
  });

  testWidgets('the chart book survives a reopen', (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('SET SAIL'), findsOneWidget);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ntb.dead_reckoning.crossings.v1', 3);
    // Unmount first: re-pumping the same tree would reuse the State (and
    // its already-loaded chart book) instead of re-reading prefs.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('3 crossings logged'), findsOneWidget);
  });

  testWidgets('the menu routes to fishing, chart and settings', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('DEAD RECKONING'), findsOneWidget);
    expect(find.text('FISHING'), findsOneWidget);
    expect(find.text('CHART'), findsOneWidget);
    expect(find.text('SETTINGS'), findsOneWidget);

    // Chart book view opens on the same chart key family.
    await tester.tap(find.text('CHART'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('dr_chart_view')), findsOneWidget);
    expect(find.text('Chart'), findsOneWidget);
  });

  testWidgets('fishing: dip, hook, reel, catch lands in the tackle box',
      (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('FISHING'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('dr_fishing_water')), findsOneWidget);
    expect(find.text('Waiting…'), findsOneWidget);

    // Wait for the bobber to dip (random 2.2–5s): pump in fake time
    // until the Hook! prompt appears, bounded well past the max delay.
    bool dipped = false;
    for (int i = 0; i < 60 && !dipped; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      dipped = find.text('Hook!').evaluate().isNotEmpty;
    }
    expect(dipped, isTrue, reason: 'the bobber never dipped');

    // 'Hook!'/'Reel!' appear both as the prompt text and the button
    // label, so drive the action by key.
    await tester.tap(find.byKey(const Key('dr_fishing_action')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Reel!'), findsWidgets);

    for (int i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('dr_fishing_action')));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Caught:'), findsOneWidget);

    await tester.tap(find.text('Tackle Box'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('×1'), findsOneWidget);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('ntb.dead_reckoning.fishing.v1'), isNotNull);
  });

  testWidgets('settings toggles persist in the walled prefs', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('SETTINGS'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Switch), findsNWidgets(2));

    final List<String> drained = <String>[];
    Object? pending;
    while ((pending = tester.takeException()) != null) {
      drained.add('$pending');
    }
    final String drainedNote =
        drained.isEmpty ? 'none' : drained.take(2).join(' || ');

    // 1) Direct onChanged invocation: isolates gesture/hit-testing from
    //    the toggle handler + persistence path.
    final Finder soundSwitch = find.byType(Switch).first;
    tester.widget<Switch>(soundSwitch).onChanged!(false);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.widget<Switch>(soundSwitch).value,
      isFalse,
      reason: 'direct onChanged did not flip sound switch; '
          'pre-tap exceptions: $drainedNote',
    );

    // 2) Real gesture tap on the haptics switch, with a pumped frame
    // between down and up (the chart ticker rebuilds every frame, so
    // the recognizer must survive a rebuild mid-gesture).
    final Finder hapticsSwitch = find.byType(Switch).last;
    final Offset center = tester.getCenter(hapticsSwitch);
    final TestGesture gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    if (tester.widget<Switch>(hapticsSwitch).value) {
      final HitTestResult hit = HitTestResult();
      tester.binding.renderViews.first.hitTest(hit, position: center);
      final String path =
          hit.path.map((HitTestEntry e) => e.target.runtimeType.toString()).join(' < ');
      fail('DIAG gesture did not flip haptics switch: '
          'center=$center size=${tester.getSize(hapticsSwitch)} '
          'topLeft=${tester.getTopLeft(hapticsSwitch)} '
          'hitPath=$path drained=$drainedNote');
    }

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool('ntb.dead_reckoning.sound.v1'),
      isFalse,
      reason: 'keys=${prefs.getKeys()}',
    );
    expect(
      prefs.getBool('ntb.dead_reckoning.haptics.v1'),
      isFalse,
      reason: 'keys=${prefs.getKeys()}',
    );
  });
}
