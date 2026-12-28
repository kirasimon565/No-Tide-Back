import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:no_tide_back/app.dart';
import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/providers/language_provider.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/ui/screens/chat_room_screen.dart';
import 'package:no_tide_back/ui/screens/language_picker_screen.dart';
import 'package:no_tide_back/ui/screens/phone_home_screen.dart';
import 'package:no_tide_back/ui/screens/splash_auth_screen.dart';
import 'package:no_tide_back/ui/screens/studio_intro_screen.dart';

/// A host whose MaterialApp locale follows `languageProvider`, exactly as
/// the real app wires it — so a picker confirm re-renders the tree in the
/// chosen language the way a player's phone does.
Widget _liveHost(Widget child, {ProviderContainer? container}) {
  final Widget hosted = Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        return MaterialApp(
          theme: buildNoTideBackTheme(),
          locale: ref.watch(languageProvider),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.delegates,
          home: child,
        );
      },
    );
  // An existing container is re-hosted uncontrolled (Riverpod 3 removed
  // ProviderScope's container parameter); a fresh one gets a plain scope.
  return container == null
      ? ProviderScope(child: hosted)
      : UncontrolledProviderScope(container: container, child: hosted);
}

/// Taps the studio intro away (the real affordance: tap after one second)
/// and pumps until [RootRouter] leaves it behind.
Future<void> _skipIntro(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.byType(StudioIntroScreen));
  for (int i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 300));
    if (find.byType(SplashAuthScreen).evaluate().isNotEmpty ||
        find.byType(LanguagePickerScreen).evaluate().isNotEmpty) {
      return;
    }
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  testWidgets(
      'fresh launch: intro, then the picker; choosing Français lands on a French splash',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // The test owns the container from the first frame: re-hosting a
    // scope-owned container after a pumpWidget swap reads a disposed
    // container, because the old ProviderScope disposes what it made.
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _liveHost(const RootRouter(firebaseReady: false), container: container),
    );
    expect(find.byType(StudioIntroScreen), findsOneWidget);

    await _skipIntro(tester);

    // The picker: trilingual instruction, native row names, English glosses.
    expect(find.byType(LanguagePickerScreen), findsOneWidget);
    expect(find.text('the relay terminal'), findsOneWidget);
    expect(find.text('Choose your language'), findsOneWidget);
    expect(find.text('Choisissez votre langue'), findsOneWidget);
    expect(find.text('Wählen Sie Ihre Sprache'), findsOneWidget);
    expect(find.text('Français'), findsOneWidget);
    expect(find.text('French'), findsOneWidget);
    expect(find.text('Deutsch'), findsOneWidget);
    expect(find.text('German'), findsOneWidget);
    expect(find.text('You can change this later in Settings.'), findsOneWidget);

    await tester.tap(find.text('Français'));
    await tester.pump();
    await tester.tap(find.text('CONTINUE'));
    // Write-then-splash: a few frames for the preference write, the
    // provider flip and the router rebuild.
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      if (find.byType(SplashAuthScreen).evaluate().isNotEmpty) break;
    }

    // First frame in French: the splash is already mounted in the chosen
    // language, with no English splash text anywhere.
    expect(find.byType(SplashAuthScreen), findsOneWidget);
    expect(find.byType(LanguagePickerScreen), findsNothing);
    expect(find.text('Se connecter avec Google'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);

    // The preference really is persisted, not just held in memory.
    final String? stored = await tester.runAsync<String?>(() async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getString(LanguageNotifier.prefKey);
    });
    expect(stored, 'fr');

    // Home and chat, mounted in the same container, are French on their
    // first frame too — the picker's whole point.
    expect(container.read(languageProvider), const Locale('fr'));

    await tester.pumpWidget(
      _liveHost(const PhoneHomeScreen(), container: container),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Réglages'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);

    container.read(gameStateProvider.notifier).onMessage(
          ChatMessage(
            scriptMessageId: 'picker_fr_probe',
            threadId: 'group_island',
            senderId: 'maya',
            messageType: MessageType.text,
            bodyText: 'le phare vient de changer',
            sequenceOrder: 880001,
            inGameTimestamp: '08:11 AM',
          ),
        );
    await tester.pumpWidget(
      _liveHost(
        const ChatRoomScreen(threadId: 'group_island'),
        container: container,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('le phare vient de changer'), findsOneWidget);
    expect(find.text('Écris un message'), findsOneWidget);
  });

  testWidgets('returning launch skips the picker entirely',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      LanguageNotifier.prefKey: 'fr',
    });
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _liveHost(const RootRouter(firebaseReady: false)),
    );
    await _skipIntro(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(LanguagePickerScreen), findsNothing);
    expect(find.byType(SplashAuthScreen), findsOneWidget);
    expect(find.text('Se connecter avec Google'), findsOneWidget);
  });

  testWidgets('a German device pre-selects Deutsch with the checkmark',
      (WidgetTester tester) async {
    // The "device" is German: the provider's default must resolve to de,
    // and the picker must pre-select Deutsch off the back of it.
    LanguageNotifier.deviceLocaleForTest = () => const Locale('de');
    addTearDown(() => LanguageNotifier.deviceLocaleForTest = null);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_liveHost(const LanguagePickerScreen()));
    await tester.pump();

    Finder rowOf(String text) => find.ancestor(
          of: find.text(text).first,
          matching: find.byType(InkWell),
        );
    // The German row carries the check; the English row does not.
    expect(
      find.descendant(of: rowOf('Deutsch'), matching: find.byType(Icon)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rowOf('English'), matching: find.byType(Icon)),
      findsNothing,
    );
    // And the screen itself renders in the device language (German footer).
    expect(
      find.text('Du kannst das später in den Einstellungen ändern.'),
      findsOneWidget,
    );
  });
}
