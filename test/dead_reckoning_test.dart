// DEAD RECKONING: drive a full crossing — set sail from the south cove,
// steer for the far light through fog and tide, and prove the wake lands
// in the minigame's walled preferences (and nowhere in the story state:
// the screen imports no game provider at all).
//
// The host installs localization delegates like every other screen host
// in this suite: the bare-English fallback map is empty by design, so a
// delegate-less host renders raw keys ('dr.start') instead of 'Set sail'.
import 'package:flutter/material.dart';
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

    expect(find.text('Set sail'), findsOneWidget);
    await tester.tap(find.text('Set sail'));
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
    expect(find.text('Set sail'), findsOneWidget);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ntb.dead_reckoning.crossings.v1', 3);
    // Unmount first: re-pumping the same tree would reuse the State (and
    // its already-loaded chart book) instead of re-reading prefs.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('3 crossings logged'), findsOneWidget);
  });
}
