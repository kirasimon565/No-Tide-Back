import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/providers/app_providers.dart';
import 'package:no_tide_back/services/audio_service.dart';
import 'package:no_tide_back/services/game_store.dart';
import 'package:no_tide_back/services/store_channel.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/core/util/system_chrome.dart';
import 'package:no_tide_back/core/theme/app_colors.dart';
import 'package:no_tide_back/core/theme/app_typography.dart';
import 'package:no_tide_back/ui/widgets/common_widgets.dart';
import 'package:no_tide_back/ui/widgets/notification_banner.dart'
    show NotificationBannerHost, rootNavigatorKey;
import 'package:no_tide_back/ui/widgets/ntb_overlay_host.dart';
import 'package:no_tide_back/ui/widgets/ntb_status_bar.dart';
import 'package:no_tide_back/ui/widgets/episode_stinger.dart';
import 'package:no_tide_back/ui/screens/episode_arrival_screen.dart';
import 'package:no_tide_back/ui/screens/episode_download_screen.dart';
import 'package:no_tide_back/ui/screens/episode_end_screen.dart';
import 'package:no_tide_back/ui/screens/terminal_screen.dart';
import 'package:no_tide_back/engine/ntb_interpreter.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/providers/chat_threads_provider.dart';
import 'package:no_tide_back/providers/game_state_provider.dart';
import 'package:no_tide_back/providers/interests_provider.dart';
import 'package:no_tide_back/providers/vibration_provider.dart';
import 'package:no_tide_back/services/haptics_service.dart';
import 'package:extended_image/extended_image.dart';
import 'package:no_tide_back/models/phone_os.dart';
import 'package:no_tide_back/ui/widgets/phone_wallpaper.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/character_gallery.dart';
import 'package:no_tide_back/models/evidence_item.dart';
import 'package:no_tide_back/models/cast_member.dart';
import 'package:no_tide_back/core/constants/asset_catalog.dart';
import 'package:no_tide_back/core/constants/cast_directory.dart';
import 'package:no_tide_back/core/constants/character_dossier.dart';
import 'package:no_tide_back/core/util/story_clock.dart';
import 'package:no_tide_back/models/chat_thread.dart';
import 'package:no_tide_back/models/game_save_state.dart';
import 'package:no_tide_back/services/isar_service.dart';
import 'package:no_tide_back/services/local_store.dart';
import 'package:no_tide_back/app.dart';

import 'stub_firebase.dart';
import 'package:no_tide_back/ui/screens/chat_room_screen.dart';
import 'package:no_tide_back/ui/widgets/store_modal_sheet.dart';
import 'package:no_tide_back/ui/screens/episode_waiting_screen.dart';
import 'package:no_tide_back/ui/screens/evidence_vault_screen.dart';
import 'package:no_tide_back/ui/screens/phone_inbox_screen.dart';
import 'package:no_tide_back/ui/screens/phone_home_screen.dart';
import 'package:no_tide_back/ui/screens/wallpaper_picker_screen.dart';
import 'package:no_tide_back/ui/screens/player_setup_screen.dart';
import 'package:no_tide_back/ui/screens/customize_screen.dart';
import 'package:no_tide_back/providers/phone_os_provider.dart';
import 'package:no_tide_back/ui/screens/player_profile_screen.dart';
import 'package:no_tide_back/ui/screens/settings_screen.dart';
import 'package:no_tide_back/ui/screens/store_screen.dart';
import 'package:no_tide_back/ui/screens/character_profile_screen.dart';
import 'package:no_tide_back/engine/ntb_markup.dart';
import 'package:no_tide_back/ui/screens/studio_intro_screen.dart';
import 'package:no_tide_back/ui/screens/splash_auth_screen.dart';
import 'package:no_tide_back/core/i18n/app_localizations.dart';
import 'package:no_tide_back/ui/widgets/message_bubble.dart';
import 'package:no_tide_back/ui/widgets/phone_dock.dart';

/// Every screen is mounted once, so a layout exception (overflow, null
/// provider, bad asset path) fails CI instead of shipping. The screens read
/// their state from providers that are seeded from the local mirror, which is
/// empty in a test — exactly the first-launch path.
Widget _host(Widget child, {_OfflineGameStore? store}) {
  return ProviderScope(
    // No explicit type annotation: Riverpod 3 renamed the override type.
    overrides: [
      if (store != null) gameStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp(
      theme: ThemeData(
        fontFamily: AppTypography.inter,
        scaffoldBackgroundColor: AppColors.bgVoid,
        useMaterial3: true,
      ),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

void main() {
  // The screens hydrate from the local mirror. Opening it against the in-memory
  // preferences mock exercises the real first-launch path (empty store, seeded
  // threads) instead of the "database unavailable" guard.
  //
  // Firebase is not initialised in a widget test, so the economy comes from the
  // local fallback and the cloud-backed services are replaced with stubs.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LocalStore.open();
    await IsarService.open();
  });

  late _OfflineGameStore offlineStore;

  setUp(() {
    offlineStore = _OfflineGameStore();
  });

  group('screen smoke tests', () {
    testWidgets('studio intro renders the logo, the dots and the version',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(StudioIntroScreen(onFinished: () {}, firebaseReady: false), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(StudioIntroScreen), findsOneWidget);

      // The intro footer is the dots plus the version and nothing else: no
      // disclaimer, no boot readout, no "reply online" line. The footer rides a
      // 400 ms fade, so assert once it is visible.
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('v${AppConfig.version}'), findsOneWidget);
      expect(find.byType(TypingDots), findsOneWidget);
      expect(find.text('A WORK OF FICTION'), findsNothing);
      expect(find.text('TAP TO SKIP'), findsNothing);

      // Screen 0 runs its own boot timeline (audio + 1 s skip delay + a poll
      // loop), so unmount cleanly afterwards.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('studio intro opens on a black field, not the teal backdrop',
        (WidgetTester tester) async {
      // The boot used OceanBackdrop, which tints the frame teal at 18% - the
      // exact opposite of what a horror studio mark wants behind it. A red eye
      // emerging from the dark needs the dark to be black.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
          _host(StudioIntroScreen(onFinished: () {}, firebaseReady: false),
              store: offlineStore));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(OceanBackdrop), findsNothing,
          reason: 'the boot is back on the teal water backdrop');
      expect(AppColors.bootBlack, const Color(0xFF000000),
          reason: 'the boot field must be true black');
      final Iterable<ColoredBox> boxes =
          tester.widgetList<ColoredBox>(find.byType(ColoredBox));
      expect(
        boxes.any((ColoredBox b) => b.color == const Color(0xFF000000)),
        isTrue,
        reason: 'no #000000 surface under the logo',
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('studio intro logo takes two seconds to arrive',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
          _host(StudioIntroScreen(onFinished: () {}, firebaseReady: false),
              store: offlineStore));

      double logoOpacity() {
        final Iterable<Opacity> opacities =
            tester.widgetList<Opacity>(find.byType(Opacity));
        // The logo's Opacity is the one wrapping an Image; the footer's wraps a
        // Column. Take the largest opacity that is still mid-reveal.
        return opacities.isEmpty ? 0 : opacities.first.opacity;
      }

      await tester.pump(const Duration(milliseconds: 500));
      final double early = logoOpacity();
      await tester.pump(const Duration(milliseconds: 1600));
      final double late = logoOpacity();
      expect(late, greaterThan(early),
          reason: 'the reveal should still be climbing at 2.1s');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('title screen renders the plate, studio and version',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(const SplashAuthScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SplashAuthScreen), findsOneWidget);
      // Signed out with no save: the cinematic splash offers "Start Game"
      // (the story has not begun, so never "Continue" here) with the standard
      // Google button under it.
      expect(find.text('Start Game'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text(AppConfig.studioName), findsOneWidget);
      expect(find.text('START GAME'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the splash primary stays a contained centered plate',
        (WidgetTester tester) async {
      // The hero CTA hugs its label: 54px tall, at most 300px wide,
      // centered on the surface — at phone and tablet widths alike,
      // never a full-bleed band across the cover art.
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final Size surface in <Size>[
        const Size(360, 640),
        const Size(820, 1180),
      ]) {
        await tester.binding.setSurfaceSize(surface);
        await tester.pumpWidget(
          _host(const SplashAuthScreen(), store: offlineStore),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final Finder plate = find.bySemanticsLabel('Start Game');
        expect(plate, findsOneWidget, reason: '$surface');
        final Size size = tester.getSize(plate);
        expect(size.height, 54, reason: '$surface');
        expect(size.width, lessThanOrEqualTo(300), reason: '$surface');
        expect(tester.getCenter(plate).dx, closeTo(surface.width / 2, 1),
            reason: '$surface');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('dossier masthead fits the narrowest phone without overflow',
        (WidgetTester tester) async {
      // 320dp is the floor for a phone; the name column must survive it with
      // the longest name in the cast.
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const CharacterProfileScreen(characterId: 'kai'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Captain Kai'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the chapter screen fits the narrowest phone without overflow',
        (WidgetTester tester) async {
      // The screen a player meets at the start of every new chapter, so it is worth
      // the 320dp floor: a progress bar, a two-line status and a heading in a 40pt
      // serif is exactly the kind of row that overflows on a small phone.
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        EpisodeAssembleScreen(
          episodeNumber: AppConfig.currentEpisode,
          isNew: true,
          onDone: () {},
        ),
        store: offlineStore,
      ));
      // Long enough for the readiness pass and the bar to finish ticking.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the arrival card fits the narrowest phone without overflow',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        EpisodeArrivalScreen(
          episodeNumber: AppConfig.currentEpisode,
          clearedEpisode: AppConfig.currentEpisode,
          onBegin: () {},
        ),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dossier is a profile: summary, locked intel, voice',
        (WidgetTester tester) async {
      // Tall enough that every field builds: the assertions below are about
      // which sections exist, and a lazy ListView below the fold looks
      // exactly like an absent section.
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const CharacterProfileScreen(characterId: 'maya'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 200));

      // Round 15 removed the sent-photo gallery from the dossier, but the
      // ledger underneath it is untouched: photographs still file by sender.
      // Nothing has arrived yet, so hers is empty — asserted on the model.
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(CharacterProfileScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);
      expect(
        CharacterGallery.forCharacter('maya', threads: notifier.receivedMessages),
        isEmpty,
      );

      // Maya sends two pictures and somebody else sends one. The gallery is the
      // ledger filtered by sender, so only hers appear.
      for (final ChatMessage message in <ChatMessage>[
        ChatMessage(
          scriptMessageId: 'gm1',
          threadId: 'dm_maya',
          senderId: 'maya',
          bodyText: 'the pier, before the shift change',
          messageType: MessageType.image,
          mediaFile: 'img_maya_pier_selfie.jpg',
          mediaCaption: 'Pier, 22:10.',
          sequenceOrder: 9001,
        ),
        ChatMessage(
          scriptMessageId: 'gm2',
          threadId: 'dm_maya',
          senderId: 'maya',
          bodyText: 'and the vent',
          messageType: MessageType.image,
          mediaFile: 'img_maya_vent_hallway.jpg',
          sequenceOrder: 9002,
        ),
        ChatMessage(
          scriptMessageId: 'gm3',
          threadId: 'dm_maya',
          senderId: 'abigail',
          bodyText: 'this is mine, not maya',
          messageType: MessageType.image,
          mediaFile: 'img_abigail_red_flowers.jpg',
          sequenceOrder: 9003,
        ),
      ]) {
        notifier.onMessage(message);
      }
      await tester.pump(const Duration(milliseconds: 200));

      // Two of hers in the ledger, not the third one, which Abigail sent
      // into the same relay — the sender filter still holds even though
      // the dossier no longer prints the strip.
      expect(
        CharacterGallery.forCharacter('maya',
            threads: notifier.receivedMessages),
        hasLength(2),
      );

      // The Profile-form layout: Summary first (the bio's first paragraph,
      // in its field box), then Data Points, Timeline, Locked Intel, and
      // Voice last — and none of the old sheet's headings survive.
      final CastMember maya = CastDirectory.byId('maya')!;
      final String firstLine =
          maya.bio.split(RegExp(r'\n+')).first.trim();
      expect(find.text(firstLine), findsOneWidget);
      expect(find.text('Data Points'), findsOneWidget);
      expect(find.text('Timeline'), findsOneWidget);
      expect(find.text('Locked Intel'), findsOneWidget);
      expect(
        find.text('Still locked. The story has not reached this yet.'),
        findsOneWidget,
      );
      expect(find.text('Voice'), findsOneWidget);
      expect(find.text(maya.voice!), findsOneWidget);
      expect(find.text('What they sent'), findsNothing);
      expect(find.text('How they talk'), findsNothing);
      expect(find.text('What you know'), findsNothing);
      final double summaryY = tester.getTopLeft(find.text('Summary')).dy;
      final double lockedY =
          tester.getTopLeft(find.text('Locked Intel')).dy;
      final double voiceY = tester.getTopLeft(find.text('Voice')).dy;
      expect(summaryY, lessThan(lockedY));
      expect(lockedY, lessThan(voiceY));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dossier status and last seen follow live presence',
        (WidgetTester tester) async {
      // STATUS / LAST SEEN are live state, not dossier boilerplate: a
      // relay that goes dark flips Reachable to Signal Lost, and the last
      // `@location` stamp becomes the sighting line verbatim.
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const CharacterProfileScreen(characterId: 'maya'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(CharacterProfileScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      // Drive the relay live first (the seeded state varies by entry
      // point), then take it dark under a location stamp.
      notifier.onThreadUpdate('dm_maya', status: ThreadStatus.online);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Reachable'), findsOneWidget);

      notifier.onThreadUpdate('dm_maya', status: ThreadStatus.offline);
      notifier.onCharacterLocation('maya', 'Suite A-2', '1:03 AM');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Signal Lost'), findsOneWidget);
      expect(find.text('Suite A-2, 1:03 AM'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('entering a long thread lands on the newest bubble, not blank',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'group_island'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      // Seed a long history: a few short early bubbles, then many tall
      // ones. On a fresh entry the list has only laid out the short head,
      // so its estimated extent undershoots the true bottom badly.
      ChatMessage line(String id, String body, int seq) => ChatMessage(
            scriptMessageId: id,
            threadId: 'group_island',
            senderId: 'maya',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: seq,
            inGameTimestamp: '1:00 AM',
          );
      for (int i = 0; i < 10; i++) {
        notifier.onMessage(line('hist_s$i', 's$i', 8000 + i));
      }
      for (int i = 0; i < 80; i++) {
        notifier.onMessage(
          line('hist_l$i', 'long history line $i ${'word ' * 30}', 8100 + i),
        );
      }
      notifier.onMessage(line(
        'hist_last',
        'the newest hidden line ${'word ' * 30}',
        8200,
      ));

      // Leave and re-enter: a fresh State whose first build already has
      // the full history — the entry path that used to strand the
      // viewport mid-list (or past the end) until the player dragged.
      await tester.pumpWidget(_host(
        const SizedBox(),
        store: offlineStore,
      ));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'group_island'),
        store: offlineStore,
      ));
      for (int i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(find.textContaining('the newest hidden line'), findsOneWidget);
      final ScrollPosition position =
          tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(position.pixels, closeTo(position.maxScrollExtent, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('bubbles: no sender name in DM bubbles, timestamp on every bubble',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'dm_maya'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      ChatMessage line(String id, String body, String stamp, int seq) =>
          ChatMessage(
            scriptMessageId: id,
            threadId: 'dm_maya',
            senderId: 'abigail',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: seq,
            inGameTimestamp: stamp,
          );
      notifier.onMessage(line('grp1', 'first consecutive line', '1:00 AM', 9101));
      notifier.onMessage(line('grp2', 'second consecutive line', '1:01 AM', 9102));
      notifier.onMessage(line('grp3', 'third consecutive line', '1:02 AM', 9103));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      // The run lands at the foot of the list; walk it into view so the
      // lazily-built ListView has actually laid out the last bubble.
      await tester.scrollUntilVisible(
        find.text('third consecutive line'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('second consecutive line'), findsOneWidget);
      // DM bubbles carry no sender name at all — the header owns the
      // identity; the name must not reappear anywhere in the thread.
      expect(find.text('Abigail'), findsNothing);
      // The outside timestamp rides every bubble, tucked under its own
      // (stamps are per-message even inside one consecutive run).
      final Finder bubbles = find.byType(MessageBubble);
      // onMessage stamps each line onto the story clock, so read the
      // stamps back from state instead of trusting the injected literals.
      final List<ChatMessage> mine = notifier
          .messagesFor('dm_maya')
          .where((ChatMessage m) => m.bodyText.contains('consecutive'))
          .toList();
      expect(mine.length, 3);
      String stampOf(ChatMessage m) =>
          AppLocalizations.formatStoryClock(const Locale('en'), m.inGameTimestamp);
      expect(
        find.descendant(of: bubbles, matching: find.text(stampOf(mine[2]))),
        findsOneWidget,
        reason: 'timestamp on the last bubble of the run',
      );
      expect(
        find.descendant(of: bubbles, matching: find.text(stampOf(mine[1]))),
        findsOneWidget,
        reason: 'timestamp on the middle bubble of the run',
      );
      expect(
        find.descendant(of: bubbles, matching: find.text(stampOf(mine[0]))),
        findsOneWidget,
        reason: 'timestamp on the first bubble of the run',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long story gap: still no sender name on the next bubble',
        (WidgetTester tester) async {
      // Four story-hours later — nobody else speaking in between — the
      // same sender opens a new cluster. Bubbles carry no sender name
      // any more (group shows an avatar, DM shows nothing), so the seam
      // must read clean on both sides of the gap.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'dm_maya'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      ChatMessage line(String id, String body, int seq) => ChatMessage(
            scriptMessageId: id,
            threadId: 'dm_maya',
            senderId: 'abigail',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: seq,
          );
      notifier.onMessage(line('gap1', 'first line before the gap', 9301));
      notifier.onEnvironment(time: '11:49 AM');
      notifier.onMessage(line('gap2', 'second line after the gap', 9302));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.scrollUntilVisible(
        find.text('second line after the gap'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('first line before the gap'), findsOneWidget);
      expect(find.text('second line after the gap'), findsOneWidget);
      expect(find.text('Abigail'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('group bubbles carry an avatar and no sender name',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'group_island'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      ChatMessage line(String id, String body, int seq) => ChatMessage(
            scriptMessageId: id,
            threadId: 'group_island',
            senderId: 'abigail',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: seq,
          );
      notifier.onMessage(line('grpava1', 'avatar line one', 9401));
      notifier.onMessage(line('grpava2', 'avatar line two', 9402));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.scrollUntilVisible(
        find.text('avatar line two'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));

      final Finder bubbles = find.byType(MessageBubble);
      // The name label is gone from group bubbles too...
      expect(
        find.descendant(of: bubbles, matching: find.text('Abigail')),
        findsNothing,
      );
      // ...and each incoming bubble carries the sender avatar instead
      // (Image widget, with its initial-disc fallback on load failure).
      expect(
        find.descendant(of: bubbles, matching: find.byType(Image)),
        findsAtLeastNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('lifecycle pause queues lines, resume delivers behind divider',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'dm_maya'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 600));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      ChatMessage line(String id, String body, int seq) => ChatMessage(
            scriptMessageId: id,
            threadId: 'dm_maya',
            senderId: 'abigail',
            messageType: MessageType.text,
            bodyText: body,
            sequenceOrder: seq,
          );

      // One anchor line first, so the opened-at snapshot exists before the
      // pause: on a thread that starts empty, the first build with bubbles
      // would otherwise snapshot the post-resume run itself and no divider
      // could form (same guard as the divider test below).
      notifier.onMessage(line('before_pause', 'before the shade', 9501));
      await tester.pump(const Duration(milliseconds: 400));

      // Typing is live, then the shade comes down: the indicator freezes.
      notifier.onThreadUpdate('dm_maya',
          status: ThreadStatus.typing, typingCharacter: 'abigail');
      await tester.pump(const Duration(milliseconds: 200));
      expect(notifier.typingNamesFor('dm_maya'), isNotEmpty);

      notifier.setChatPaused(true);
      await tester.pump(const Duration(milliseconds: 200));
      expect(notifier.typingNamesFor('dm_maya'), isEmpty,
          reason: 'typing indicators freeze while paused');

      // Lines landing during the pause are held back entirely — not in
      // thread state, not on screen.
      notifier.onMessage(line('paused1', 'while you were gone', 9502));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('while you were gone'), findsNothing);
      expect(
        notifier
            .messagesFor('dm_maya')
            .any((ChatMessage m) => m.bodyText == 'while you were gone'),
        isFalse,
        reason: 'a paused stream must not reach thread state',
      );

      // Back in front: typing restores, the held line delivers, and the
      // NEW MESSAGES divider marks what was missed.
      notifier.setChatPaused(false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(notifier.typingNamesFor('dm_maya'), isNotEmpty);
      expect(
        notifier
            .messagesFor('dm_maya')
            .any((ChatMessage m) => m.bodyText == 'while you were gone'),
        isTrue,
        reason: 'the held line must deliver on resume',
      );
      expect(find.text('while you were gone'), findsOneWidget);

      // The thread sits pinned to its newest line, so the divider above
      // the delivered bubble may start outside the built range — walk up
      // until the list builds it (same pattern as the divider test).
      bool dividerBuilt() =>
          find.textContaining('NEW MESSAGES').evaluate().isNotEmpty;
      for (int i = 0; i < 20 && !dividerBuilt(); i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.textContaining('NEW MESSAGES'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('group header stacks current speakers only, reactively',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'group_island'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final GameStateNotifier notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatRoomScreen)),
        listen: false,
      ).read(gameStateProvider.notifier);

      int faces() => find.byType(CharacterAvatar).evaluate().length;
      final int before = faces();

      ChatMessage spoke(String id, String sender, int seq) => ChatMessage(
            scriptMessageId: id,
            threadId: 'group_island',
            senderId: sender,
            messageType: MessageType.text,
            bodyText: 'header check line $id',
            sequenceOrder: seq,
          );
      notifier.onMessage(spoke('hdr1', 'maya', 9201));
      await tester.pump(const Duration(milliseconds: 200));
      expect(faces(), before + 1);

      notifier.onMessage(spoke('hdr2', 'abigail', 9202));
      await tester.pump(const Duration(milliseconds: 200));
      expect(faces(), before + 2);
      expect(
        find.byWidgetPredicate(
          (Widget w) => w is CharacterAvatar && w.label == 'Abigail',
        ),
        findsOneWidget,
      );

      // Maya again: a repeat speaker adds no new face, and the stack
      // never grows to the whole island cast.
      notifier.onMessage(spoke('hdr3', 'maya', 9203));
      await tester.pump(const Duration(milliseconds: 200));
      expect(faces(), before + 2);
      expect(faces(), lessThan(CastDirectory.island.length));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the OS bar rides on a conversation, not just the inbox',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(
        const ChatRoomScreen(threadId: 'dm_kai'),
        store: offlineStore,
      ));
      await tester.pump(const Duration(milliseconds: 300));
      // Master spec §1: the bar is the phone's bar, not the game's — story
      // clock, signal, battery, nothing else. A conversation used to draw
      // no clock at all, so the time of day vanished on the screen the
      // player spends the most time on; and the bar must never carry the
      // coin pill again. The back chevron belongs to the conversation
      // header under the bar (master prompt §1C), not to the OS bar.
      expect(find.byType(NtbStatusBar), findsOneWidget);
      // Scoped to the bar: bubble timestamps outside the bubbles may
      // legitimately carry the same clock reading now.
      expect(
        find.descendant(
          of: find.byType(NtbStatusBar),
          matching: find.text('7:42 AM'),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.toll_rounded), findsNothing);
      // The conversation's own header centres the DM name (master
      // prompt §1B) — no relay label any more. findsWidgets: Kai's own
      // bubbles also carry his name inside them now (§2B).
      expect(find.text('Captain Kai'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('player setup renders the identity form', (WidgetTester tester) async {
      // Tall enough for the whole form: the signature line is the last thing on
      // the page, and an off-screen widget is not in the tree to assert on.
      await tester.binding.setSurfaceSize(const Size(400, 1500));
      await tester.pumpWidget(_host(const PlayerSetupScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      expect(find.byType(PlayerSetupScreen), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      // The form is a printed legal document: letterhead, serif title,
      // clauses, and a signature line instead of a console button.
      expect(find.text('B.H. HOLDINGS'), findsOneWidget);
      expect(find.text('CONFIDENTIAL'), findsOneWidget);
      expect(find.text('RELEASE FORM'), findsOneWidget);
      expect(find.text('I SIGN AS'), findsOneWidget);
      // The signature is the last thing on the page; scroll it into view rather
      // than depending on the viewport being taller than the whole form.
      await tester.scrollUntilVisible(
        find.text('SIGN & BEGIN'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('SIGN & BEGIN'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the release form signs the name into the sample thread',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(const PlayerSetupScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));

      // An offline store can already carry a name from a previous run; the form
      // seeds itself from it, so start from a known empty field.
      await tester.enterText(find.byType(TextField).first, 'Noor');
      await tester.pump();

      // The sample thread is the page's promise: typing your name has to show
      // you being spoken to, in the player's own pronouns.
      expect(
        find.text('hey Noor! did they get home ok? night sib'),
        findsOneWidget,
      );

      await tester.tap(find.text('she/her'));
      await tester.pump();
      expect(
        find.text('hey Noor! did she get home ok? night sis'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    test('winning the puzzle carries the story past the answer', () async {
      // The reported freeze: the tool was won, and the chat never moved again.
      // Every piece of the handshake had a test of its own — the interpreter
      // path, the tool's exit, the decrypt — but nothing drove the real
      // notifier, the real interpreter and the real tool through one answer.
      //
      // The program below has the exact shape of `ep1_hack_1_minigame`:
      // the tool request, a `@wait_input`, and the branch that reads
      // `puzzle_result`.
      final NtbParser parser = NtbParser(assetLoader: (String _) async => '');
      final NtbProgram mini = parser.parseSource(
        ':: ep1_start\n'
        '@message id="m1" chat="dm_abigail" sender="abigail" text="fix it"\n'
        '@custom action="launch_hacking_tool" puzzle_id="p_test" '
        'difficulty="easy" target_file="vid_abigail_corrupted_01.mp4"\n'
        '@wait_input\n'
        '@if puzzle_result == "success"\n'
        '  @set hack_1_success = true\n'
        '@else\n'
        '  @set hack_1_success = false\n'
        '@endif\n'
        '@message id="m2" chat="dm_abigail" sender="abigail" text="did it work?"\n',
      );
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);

      unawaited(notifier.startNewGame(program: mini));
      // The tool request has to arrive without a frame being pumped. The
      // interpreter paces every bubble (a 0.35 s floor), so this waits on the
      // request rather than assuming it is instant.
      for (int i = 0; i < 120; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (container.read(gameStateProvider).puzzleRequest != null) break;
      }
      expect(container.read(gameStateProvider).puzzleRequest, isNotNull,
          reason: 'the tool was never requested from the runtime');

      // The player wins.
      notifier.resolvePuzzle('success');
      expect(container.read(gameStateProvider).puzzleRequest, isNull);

      // And the story keeps going: `puzzle_result` reaches the branch, and the
      // next line is delivered.
      String bodies() => container
          .read(threadMessagesProvider('dm_abigail'))
          .map((ChatMessage m) => m.bodyText)
          .join('|');
      for (int i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (bodies().contains('did it work?')) break;
      }
      expect(bodies(), contains('did it work?'),
          reason: 'the answer never reached the script: ${bodies()}');
      // `@wait_input` was reached and asked for a tap.
      expect(
        container.read(gameStateProvider).interpreterStatus,
        isNot(InterpreterStatus.awaitingPuzzle),
        reason: 'the runtime is still waiting on the tool after an answer',
      );
    });

    test('a tool request with no tool on screen cannot strand the run',
        () async {
      // The reported freeze, at the level it actually happens: the script has
      // asked for the tool, the request is in the state, and no tool screen was
      // ever pushed — so the chat showed an idle composer and the story stopped
      // on the line after the player's reply, exactly as in the screenshots.
      final NtbParser parser = NtbParser(assetLoader: (String _) async => '');
      final NtbProgram mini = parser.parseSource(
        ':: ep1_start\n'
        '@message id="m1" chat="dm_abigail" sender="abigail" text="fix it"\n'
        '@custom action="launch_hacking_tool" puzzle_id="ep1_vid_frame_01" '
        'difficulty="easy" target_file="vid_abigail_corrupted_01.mp4"\n'
        '@if puzzle_result == "success"\n'
        '  @set hack_1_success = true\n'
        '@else\n'
        '  @set hack_1_success = false\n'
        '@endif\n'
        '@message id="m2" chat="dm_abigail" sender="abigail" text="did it work?"\n',
      );
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);

      unawaited(notifier.startNewGame(program: mini));
      for (int i = 0; i < 120; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (container.read(gameStateProvider).puzzleRequest != null) break;
      }
      final GameScreenState stuck = container.read(gameStateProvider);
      expect(stuck.puzzleRequest, isNotNull);
      // A request you can ask to reopen is one the host can be nudged into
      // showing again; the generation must move so the host re-pushes it.
      final int gen = stuck.puzzleRequestSeq;
      notifier.reopenPuzzle();
      expect(container.read(gameStateProvider).puzzleRequestSeq, gen + 1);

      // And the escape hatch: answering the orphaned request lets the script
      // finish the scene instead of parking on it.
      notifier.retryPuzzle('test: no tool on screen');
      expect(container.read(gameStateProvider).puzzleRequest, isNull);

      String bodies() => container
          .read(threadMessagesProvider('dm_abigail'))
          .map((ChatMessage m) => m.bodyText)
          .join('|');
      for (int i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (bodies().contains('did it work?')) break;
      }
      expect(bodies(), contains('did it work?'),
          reason: 'the orphaned request still parked the run: ${bodies()}');
    });

    testWidgets('a tool requested mid-session opens without a restart',
        (WidgetTester tester) async {
      // The reported symptom: the tool only ever appeared after closing and
      // reopening the game, because a restart re-issues the request from the
      // save checkpoint. A live request has to open the screen on its own, and
      // it has to do so when it arrives while the phone is in the middle of
      // something — a sheet, a route push, a rebuild — not only on a cold start.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: NtbOverlayHost(
              child: Builder(
                builder: (BuildContext context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (BuildContext _) =>
                              const Scaffold(body: Text('a sheet of paper')),
                        ),
                      ),
                      child: const Text('open something'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // The player is reading another screen when the script asks for the tool.
      await tester.tap(find.text('open something'));
      await tester.pumpAndSettle();
      expect(find.text('a sheet of paper'), findsOneWidget);

      final Completer<String> completer = Completer<String>();
      container.read(gameStateProvider.notifier).setPuzzleRequestForTest(
            HackingRequest(
              puzzleId: 'ep1_vid_frame_01',
              difficulty: 'easy',
              targetFile: 'vid_abigail_corrupted_01.mp4',
              completer: completer,
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      final Object? failure = tester.takeException();
      final GameScreenState diag = container.read(gameStateProvider);
      expect(find.byType(TerminalScreen), findsOneWidget,
          reason: 'a live request must open the tool without a restart '
              '(request=${diag.puzzleRequest != null} seq=${diag.puzzleRequestSeq} '
              'status=${diag.interpreterStatus} '
              'hosts=${find.byType(NtbOverlayHost).evaluate().length} '
              'builds=${NtbOverlayHost.debugBuilds} '
              'seen=${NtbOverlayHost.debugRequestsSeen} '
              'pushes=${NtbOverlayHost.debugPushAttempts} '
              'nav=${rootNavigatorKey.currentState != null} '
              'exception=$failure)');

      // And the same request is not opened twice, however many frames pass.
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TerminalScreen), findsOneWidget);

      // Winning it answers the script.
      container.read(gameStateProvider.notifier).resolvePuzzle('success');
      await tester.pump(const Duration(milliseconds: 100));
      expect(completer.isCompleted, isTrue);
      expect(container.read(gameStateProvider).puzzleRequest, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    testWidgets('the app shell gives every screen the full phone',
        (WidgetTester tester) async {
      // The banner host sits in `builder`, above the navigator — so if its
      // Stack collapses to zero height, every screen in the app becomes a
      // sliver at the top of the phone. The episode-end stinger is the worst
      // case: a full-screen card over black, which is exactly where a sliver
      // reads as "the ending never appeared".
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
          child: MaterialApp(
            theme: ThemeData(fontFamily: AppTypography.inter),
            builder: (BuildContext context, Widget? child) => NotificationBannerHost(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const Scaffold(body: Center(child: Text('a whole screen'))),
          ),
        ),
      );
      await tester.pump();

      // The body itself is laid out inside the banner host, so it has to fill
      // the phone: anything less means the host is sizing the app.
      final Rect body = tester.getRect(find.text('a whole screen'));
      expect(body.center.dy, greaterThan(380),
          reason: 'the screen was squashed into the top ${body.center.dy}px — '
              'the banner host is sizing the app instead of filling it');
      expect(tester.getSize(find.byType(Scaffold)).height, greaterThan(700));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the ending reaches the player even inside a conversation',
        (WidgetTester tester) async {
      // Reached the last line of the episode, and nothing happened: no
      // achievement, no title cards, no "coming soon", no waiting hub. The
      // player finishes inside a conversation, and a conversation is an opaque
      // route — the gate swapped the app underneath it, out of sight.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            home: EpisodeEndScreenGate(
              child: Builder(
                builder: (BuildContext context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (BuildContext _) => const Scaffold(
                            body: Center(child: Text('the last message')),
                          ),
                        ),
                      ),
                      child: const Text('open the conversation'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('open the conversation'));
      await tester.pumpAndSettle();
      expect(find.text('the last message'), findsOneWidget);

      // `@end_scene` fires while that conversation is the visible route.
      container.read(gameStateProvider.notifier).onEndScene(
            'END OF EPISODE 1: THE CONTRACT',
            'episode_02_part_1.ntb',
          );
      // The gate defers past the frame: one pump for the timer to fire and the
      // push to be made, another for the pushed route to build.
      for (int i = 0; i < 8 && find.byType(EpisodeEndScreen).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      final Object? failure = tester.takeException();
      expect(
        find.byType(EpisodeEndScreen),
        findsOneWidget,
        reason: 'the stinger has to open above the conversation the player is in '
            '(ending=${container.read(gameStateProvider).ending != null} '
            'trace=${EpisodeEndScreenGate.debugTrace} exception=$failure)',
      );
      expect(
        find.byType(EpisodeStinger),
        findsOneWidget,
      );

      // And it must not open itself twice.
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(EpisodeStinger), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    testWidgets('BEGIN THE NEXT CHAPTER hands off to Episode 2 live',
        (WidgetTester tester) async {
      // The live twin of episode_handoff_test: not a cold start, but the
      // player who just finished Episode 1 in this session, walked the
      // stinger to its cliffhanger card, and tapped the button that promises
      // the next chapter. The button used to only navigate to Phone Home —
      // the hand-off lives in resume(), which a live session never reached,
      // so the player was back on the finished episode's inbox with no way
      // into Episode 2 short of the title screen's Continue.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);

      late NtbProgram program;
      await tester.runAsync(() async {
        // `rootBundle` caches one pending future per key, and an earlier
        // test in this file pumped a screen whose providers kicked off
        // script loads inside the fake zone — where real IO is never
        // delivered, so those cached futures never complete and this load
        // would wait on them forever. Evicting the script keys forces a
        // fresh read here, in real time.
        for (final String locale in <String>['en', 'de', 'fr']) {
          for (final String key in AppConfig.allScriptsForLocale(locale)) {
            rootBundle.evict(key);
          }
        }
        program = (await container.read(ntbProgramProvider.future)).program;
      });
      final int endingIdx = program.instructions
          .indexWhere((NtbNode n) => n.name == 'end_scene');
      expect(endingIdx, greaterThan(0));
      expect(program.partForIndex(endingIdx), 4,
          reason: 'the first ending in the program is Episode 1\'s');
      await IsarService.instance.saveActive(
        GameSaveState.fresh.copyWith(
          slotId: 'active',
          instructionPointerIndex: endingIdx,
          partNumber: 4,
          episodeNumber: 1,
          variables: <String, dynamic>{
            'episode_complete': true,
            'multimedia_package_owned': false,
          },
        ),
      );

      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const EpisodeEndScreen(),
          ),
        ),
      );
      await tester.pump();
      notifier.onEndScene(
        'END OF EPISODE 1: THE CONTRACT',
        'episode_02_part_1.ntb',
      );

      // Walk the stinger to the cliffhanger card in fake time.
      bool buttonShown = false;
      for (int i = 0; i < 90 && !buttonShown; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        buttonShown =
            find.text('BEGIN THE NEXT CHAPTER').evaluate().isNotEmpty;
      }
      expect(buttonShown, isTrue,
          reason: 'the cliffhanger card never offered the next chapter');
      await tester.tap(find.text('BEGIN THE NEXT CHAPTER'));
      // resume() does real async work (program is cached; the mirror writes
      // are real), so let it run in real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final GameScreenState after = container.read(gameStateProvider);
      expect(after.openingEpisode, 2,
          reason: 'the live hand-off must park Episode 2 behind its chapter '
              'screen (exception=${tester.takeException()})');
      expect(after.save?.episodeNumber, 2);
      expect(after.save?.partNumber, 5);
      expect(find.byType(PhoneHomeScreen), findsOneWidget);
    });

    testWidgets('the stinger cards are not buried under the veil',
        (WidgetTester tester) async {
      // Reported: the achievement appears, then the screen goes black and the
      // "coming soon" cards never show. They were playing the whole time — the
      // scene-to-black veil was the last thing in the Stack, so once it reached
      // full alpha it painted over the cards and the toast.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: AppTypography.inter),
          home: EpisodeStinger(
            cards: defaultStingerCards,
            synced: true,
            showAchievementToast: true,
            achievementTitle: 'Episode 1: The Contract',
            achievementDescription: 'Completed Episode 1: The Contract.',
            onFinished: () {},
          ),
        ),
      );

      // Walk the opening: the veil fades in over three seconds, then two
      // seconds of black, then the wordmark.
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }

      final Finder card = find.byKey(const Key('stinger_card'));
      expect(card, findsOneWidget, reason: 'the first card should be up');
      expect(find.text('NO TIDE BACK'), findsOneWidget);

      // What matters is the layering, not the exact frame the fade is caught on:
      // the veil was opaque and painted last, which hid the card no matter how
      // far along its own fade was.
      //
      // Paint order: the veil lives under the card in the tree, so the card is
      // painted after it. If the veil moves back to the end of the Stack, this
      // is the assertion that catches it.
      final RenderObject cardObject = tester.renderObject(card);
      final RenderObject veilObject =
          tester.renderObject(find.byKey(const Key('stinger_veil')));
      final List<RenderObject> painted = <RenderObject>[];
      void walk(RenderObject node) {
        painted.add(node);
        node.visitChildren(walk);
      }
      walk(tester.renderObject(find.byType(EpisodeStinger)));
      expect(painted.indexOf(cardObject), greaterThan(painted.indexOf(veilObject)),
          reason: 'the card must paint after the veil, or the veil hides it');

      // Let the sequence finish so no timers outlive the test.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    test('the case board counts what the player received, and numbers it', () {
      // The board read "12 of 5 exhibits" and every bonus find printed
      // "exhibit 00": the total was a hardcoded 5 while the file notes were
      // filed alongside the finds, and bonus items were filed with no number.
      EvidenceItem item(String id, {bool bonus = false, int number = 0}) =>
          EvidenceItem(
            evidenceId: id,
            episodeNumber: 1,
            title: id,
            description: id,
            unlockedAt: DateTime(2026, 12, 6),
            isMultimediaBonus: bonus,
            caseNumber: number,
          );

      final List<EvidenceItem> board = <EvidenceItem>[
        item('ev_a', number: 1),
        item('ev_b', number: 2),
        item('note_1', bonus: true),
        item('note_2', bonus: true),
      ];
      final List<EvidenceItem> numbered = EvidenceItem.numbered(board);

      expect(numbered.map((EvidenceItem e) => e.caseNumber), <int>[1, 2, 3, 4],
          reason: 'every filed exhibit gets a number, bonus finds included');
      expect(EvidenceItem.boardGoal(numbered), numbered.length,
          reason: 'the denominator is the board itself');
      expect(numbered.any((EvidenceItem e) => e.caseNumber == 0), isFalse,
          reason: 'nothing may print as "exhibit 00"');
    });

    test('every audio cue in all four parts points at a file that exists', () {
      // The four parts name their audio by bare filename
      // ("notification_chime.mp3"), not by a path, so does resolution break?
      //
      // The scripts are right to be bare — a writer should not have to know
      // which folder a cue lives in — but that only works if the resolver puts
      // the file back together correctly. This walks the same mapping the app
      // uses and asserts every cue lands on a real file, for all four parts.
      final RegExp cue = RegExp(
        r'@(sound|music|audio)\b[^\n]*?file="([^"]+)"',
      );
      // Every installed script is part of the same audio contract. Validate
      // each authored cue; the source inventory, not an arbitrary cue-count
      // floor, determines how many there should be.
      final List<File> parts = <File>[
        for (final String path in AppConfig.allScripts) File(path),
      ];

      for (final File part in parts) {
        expect(part.existsSync(), isTrue, reason: '${part.path} is missing');
        for (final RegExpMatch match
            in cue.allMatches(part.readAsStringSync())) {
          final String reference = match.group(2)!;
          final String resolved = AssetCatalog.audio(reference);
          expect(
            File(resolved).existsSync(),
            isTrue,
            reason: '@${match.group(1)} file="$reference" in '
                '${part.path.split('/').last} resolves to $resolved, '
                'which does not exist',
          );
        }
      }
    });

    test('a cue with a path is left alone, and a stray name still resolves', () {
      // Two halves of the same rule. A script may name a bundle-absolute path
      // and must not have a folder pasted in front of it; a script may also
      // name a bare file and must land in a folder that exists.
      expect(AssetCatalog.audio('assets/audio/sfx/hack_fail.mp3'),
          'assets/audio/sfx/hack_fail.mp3');
      expect(AssetCatalog.audio('hack_fail.mp3'),
          'assets/audio/sfx/hack_fail.mp3');
      // The prefix trap: the routing above is only correct if the players stop
      // audioplayers from adding its own `assets/` in front, and the typing
      // player was the one left out of that list — so every typing blip asked
      // for `assets/assets/audio/sfx/...` and was silently dropped.
      final String source =
          File('lib/services/audio_service.dart').readAsStringSync();
      final RegExpMatch? covered = RegExp(
        r'List<AudioPlayer> get _everyPlayer => <AudioPlayer>\[(.*?)\]',
        dotAll: true,
      ).firstMatch(source);
      expect(covered, isNotNull,
          reason: 'the players must be listed in one place');

      // Every player the class holds must be in that list. This is the whole
      // guard: a new player that is not covered requests assets/assets/... and
      // is silently silent, which is exactly how the typing blip was lost.
      final Set<String> declared = <String>{
        for (final RegExpMatch m in RegExp(r'AudioPlayer (_\w+)\s*=')
            .allMatches(source))
          m.group(1)!,
        for (final RegExpMatch m in RegExp(r'List<AudioPlayer> (_\w+)\s*=')
            .allMatches(source))
          m.group(1)!,
      };
      expect(declared, isNotEmpty);
      final String coveredFields = covered!.group(1)!;
      for (final String field in declared) {
        // `_sfxPool` is spread rather than named; naming it directly is the
        // same statement as `..._sfxPool`.
        expect(
          coveredFields.contains(field) || coveredFields.contains('...$field'),
          isTrue,
          reason: '$field is not covered by _everyPlayer, so it will request '
              'assets/assets/... and stay silent',
        );
      }
    });

    test('the typing indicator is the typing cue, not a scene sound', () {
      // Asked for by name. The blip had been borrowing `static_glitch.mp3`,
      // which the script also plays on purpose, so the same sound meant two
      // different things.
      expect(AudioService.typingCue, 'typing_indictor.mp3');
      expect(File(AssetCatalog.audio(AudioService.typingCue)).existsSync(),
          isTrue,
          reason: '${AssetCatalog.audio(AudioService.typingCue)} is not bundled');

      // The file the game ships is spelled with a typo; a "fix" to the asset
      // name would silently un-wire this, so pin the shipped name.
      expect(
        File('assets/audio/sfx/typing_indictor.mp3').existsSync(),
        isTrue,
        reason: 'the bundled cue is spelled typing_indictor.mp3',
      );

      // It is a presence bed, not a click: the script emits a beat every one to
      // three seconds, so the service must hold it rather than restart it. The
      // provider must call the bed, not a per-beat blip, and must stop it when
      // the indicator goes away.
      final String provider =
          File('lib/providers/game_state_provider.dart').readAsStringSync();
      expect(provider, contains('.noteTyping('));
      expect(provider, contains('.stopTyping('));
      expect(provider, isNot(contains('playTypingBlip')));

      final String service =
          File('lib/services/audio_service.dart').readAsStringSync();
      expect(service, contains('ReleaseMode.loop'),
          reason: 'an eight-second cue across a chat scene has to loop');
      expect(service, contains('_typingHold'));
    });

    test('Kai shares the inlet chart and files it as story evidence', () {
      // The map asset existed without appearing in the story, so the cast
      // dossier could never reveal what Kai was holding back.
      final String part3 =
          File('assets/scripts/episode_01_part_3.ntb').readAsStringSync();
      expect(part3, contains('ev_southwest_inlet'));
      expect(
        RegExp(
          r'@add_evidence id="ev_southwest_inlet"[^\n]*image="doc_kai_inlet_map\.jpg"',
        ).hasMatch(part3),
        isTrue,
        reason: 'Kai’s map is filed as the inlet evidence',
      );
      expect(
        RegExp(
          r'@image id="m134_13"[^\n]*file="doc_kai_inlet_map\.jpg"',
        ).hasMatch(part3),
        isTrue,
        reason: 'Kai sends the map in the story conversation',
      );
      expect(
        File('assets/images/documents/doc_kai_inlet_map.jpg').existsSync(),
        isTrue,
      );
    });

    test('a dossier shows the relationship, the trust and the clue trail', () {
      // Reported: nothing told a new player Beatrice was family or Maya was the
      // oldest friend, the trust the game tracks was invisible, and the clues
      // tied to a person lived only in the case file.
      final CastMember beatrice = CastDirectory.byId('beatrice')!;
      final List<EvidenceItem> board = <EvidenceItem>[
        EvidenceItem(
          evidenceId: 'ev_bh_contract',
          episodeNumber: 1,
          title: 'Employment contract',
          description: 'Beatrices signature is on the clause about the crew.',
          unlockedAt: DateTime(2026, 12, 6),
          caseNumber: 3,
        ),
      ];

      final CharacterDossier dossier = CharacterDossier.of(
        beatrice,
        flags: const <String, dynamic>{'trust_beatrice': 9},
        evidence: board,
      );

      expect(dossier.relation.toLowerCase(), contains('cousin'));
      expect(dossier.trustWord, 'trusted');
      expect(dossier.lastSeen, isNotEmpty);
      expect(dossier.wristband, isNotEmpty);
      expect(dossier.known, hasLength(1));
      expect(dossier.known.first.caseNumber, 3);
    });

    test('the trust bar moves with the flags the scripts actually set', () {
      // The indicator is only honest if it reads the same variables the story
      // writes. These names come from the .ntb files, not from a guess.
      final CastMember jessica = CastDirectory.byId('jessica')!;
      int wordRank(String word) => <String>[
            'wary',
            'careful',
            'steady',
            'warm',
            'trusted',
          ].indexOf(word);

      final CharacterDossier low = CharacterDossier.of(
        jessica,
        flags: const <String, dynamic>{'trust_jessica': -2},
        evidence: const <EvidenceItem>[],
      );
      final CharacterDossier high = CharacterDossier.of(
        jessica,
        flags: const <String, dynamic>{'trust_jessica': 9},
        evidence: const <EvidenceItem>[],
      );

      expect(wordRank(low.trustWord), lessThan(wordRank(high.trustWord)));
      expect(low.trustWord, 'wary');
      expect(high.trustWord, 'trusted');
      // The bar is a fraction, so it can be drawn without a second mapping.
      expect(high.trustFraction, greaterThan(low.trustFraction));
      expect(high.trustFraction, lessThanOrEqualTo(1.0));
      expect(low.trustFraction, greaterThanOrEqualTo(0.0));
    });

    test('every trust variable a profile reads is one the scripts write', () {
      // A dossier pointing at `trust_jess` would show "careful" forever.
      final Set<String> written = <String>{};
      final Directory scripts = Directory('assets/scripts');
      for (final FileSystemEntity entity in scripts.listSync()) {
        if (entity is! File || !entity.path.endsWith('.ntb')) continue;
        final String text = entity.readAsStringSync();
        written.addAll(
          RegExp(r'^\s*@set\s+(trust_[a-z]+)', multiLine: true)
              .allMatches(text)
              .map((RegExpMatch m) => m.group(1)!),
        );
      }
      expect(written, isNotEmpty, reason: 'no trust flags found in the scripts');

      for (final CastMember member in CastDirectory.island) {
        if (member.secretFlag.startsWith('trust_') == false) continue;
        expect(written, contains(member.secretFlag),
            reason: '${member.name} reads ${member.secretFlag}, which no '
                'script sets');
      }
      for (final String name in <String>[
        'jessica',
        'abigail',
        'beatrice',
        'maya',
        'kai',
        'kathy',
      ]) {
        expect(written, contains('trust_$name'),
            reason: 'trust_$name is used by the dossier but never set');
      }
    });

    test('a locked line stays locked until the story reaches it', () {
      // The rule: profiles must not spoil the episode. The deeper line is gated
      // on the script's own flag, never on coins.
      final CastMember maya = CastDirectory.byId('maya')!;
      final CharacterDossier locked = CharacterDossier.of(
        maya,
        flags: const <String, dynamic>{},
        evidence: const <EvidenceItem>[],
      );
      expect(locked.secretRevealed, isFalse);
      expect(locked.secretPrompt, isNotEmpty);
      expect(locked.secretText, isNotEmpty);

      final CharacterDossier opened = CharacterDossier.of(
        maya,
        flags: const <String, dynamic>{'ev_maya_burner': true},
        evidence: const <EvidenceItem>[],
      );
      expect(opened.secretRevealed, isTrue);
      // Nothing in the prompt gives the twist away before it is earned.
      expect(locked.secretText, isNot(contains('mole')));
    });

    test('every island dossier has a relationship, a last-seen and a secret',
        () {
      // The additions are the point, so none of them may be missing from a
      // character the player can open.
      for (final CastMember member in CastDirectory.island) {
        expect(member.relation, isNotEmpty, reason: '${member.name} has no relationship');
        expect(member.lastSeen, isNotEmpty, reason: '${member.name} has no last-seen');
        expect(member.wristband, isNotEmpty, reason: '${member.name} has no wristband');
        expect(member.secretPrompt, isNotEmpty, reason: '${member.name} has no locked line');
        expect(member.secretFlag, isNotEmpty);
      }
    });

    test('the photographer does not print her job twice', () {
      // Her bio line said "photographer. Freelance photographer / videographer."
      final CastMember abigail = CastDirectory.byId('abigail')!;
      final String role = abigail.role.trim().toLowerCase();
      final int duplicates = abigail.fields
          .where((CastField f) => f.value.trim().toLowerCase() == role)
          .length;
      expect(
        duplicates,
        lessThanOrEqualTo(1),
        reason: 'the role appears in `${abigail.fields.map((f) => f.value).toList()}` '
            'and again above it',
      );
    });

    testWidgets('boot device leaves the spinner and reaches the phone',
        (WidgetTester tester) async {
      // Regression guard for the freeze the player reported: `startNewGame`
      // used to await the interpreter, which never returns while parked on the
      // first @choice, so BOOTING DEVICE... spun forever.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Skip the four-part asset parse: this test is about the boot *path*, not
      // the parser (the playthrough test owns that). A one-scene program that
      // parks on a @choice reproduces the exact shape that used to deadlock.
      final NtbParser parser = NtbParser(assetLoader: (String _) async => '');
      final NtbProgram mini = parser.parseSource(
        ':: ep1_start\n'
        '@message id="m1" chat="group_island" sender="abigail" text="you awake?"\n'
        '@choice id="c1"\n'
        '  @reply text="yeah"\n'
        '    @goto ep1_start\n',
      );
      final NtbParserResult parsed = NtbParserResult(
        program: mini,
        warnings: const <String>[],
        metadata: const <String, String>{},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gameStoreProvider.overrideWithValue(offlineStore),
            ntbProgramProvider.overrideWith((Ref ref) async => parsed),
          ],
          child: MaterialApp(
            theme: buildNoTideBackTheme(),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const PlayerSetupScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(find.byType(TextField).first, 'Stella');
      await tester.pump();
      // The form scrolls; bring the action into view like a player would.
      await tester.scrollUntilVisible(
        find.text('SIGN & BEGIN'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.text('SIGN & BEGIN'));
      await tester.pump();

      // Registration + parse + first scene. Anything longer than this means the
      // boot path is blocked again.
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(PhoneHomeScreen).evaluate().isNotEmpty) break;
      }
      // Let the fade-out of the setup route finish before asserting it left.
      // Episode 2: registration lands on the phone OS home screen, and the
      // inbox is the Messages app inside it (spec §1).
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(PhoneHomeScreen), findsOneWidget);
      await tester.tap(find.text('Messages'));
      // Pump in steps, not one long jump: a single 800 ms pump skips the
      // frame boundaries the route entry schedules its frames on, and the
      // inbox never lands (observed on CI). Same loop shape as the wait
      // for Home above.
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(PhoneInboxScreen).evaluate().isNotEmpty) break;
      }
      expect(find.byType(PhoneInboxScreen), findsOneWidget);
      // The boot plate must be off the screen entirely: no lingering spinner.
      expect(find.byType(PlayerSetupScreen), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    test('consecutive bubbles get different times, and typing is named', () {
      // The reported bug, twice: a dozen bubbles all read 07:42 AM because the
      // stamp came from the interpreter (which only moves at @environment).
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);

      // The local mirror is shared by this file, so count only the bubbles this
      // test writes. (A run is deliberately not started here: its timers would
      // outlive the test and report against a disposed container.)
      ChatMessage bubble(String id, String sender) => ChatMessage(
            scriptMessageId: id,
            threadId: 'group_island',
            senderId: sender,
            messageType: MessageType.text,
            bodyText: 'hello',
            sequenceOrder: id.hashCode,
            // Exactly what the interpreter supplies: a constant environment
            // time. It must not be honoured verbatim.
            inGameTimestamp: '07:42 AM',
          );

      // Ids unique to this test: other tests in this file write to the same
      // in-memory mirror, and the boot test's fixture uses `m1` too.
      const String a = 'stamp_a';
      const String b = 'stamp_b';
      const String c = 'stamp_c';
      notifier.onMessage(bubble(a, 'abigail'));
      notifier.onMessage(bubble(b, 'maya'));
      notifier.onMessage(bubble(c, 'maya'));

      final List<String> stamps = container
          .read(threadMessagesProvider('group_island'))
          .where((ChatMessage m) =>
              <String>{a, b, c}.contains(m.scriptMessageId))
          .map((ChatMessage m) => m.inGameTimestamp)
          .toList();
      expect(stamps.length, 3);
      expect(stamps.toSet().length, 3, reason: 'stamps were $stamps');
      expect(stamps.first, isNot('07:42 AM'));

      // The typing indicator has to name the sender, not say "Someone".
      expect(ChatThreads.displayNameForCharacter('abigail'), 'Abigail');
      expect(ChatThreads.displayNameForCharacter(''), '');

      notifier.onThreadUpdate(
        'group_island',
        status: ThreadStatus.typing,
        typingCharacter: 'maya',
      );
      expect(notifier.typingNameFor('group_island'), 'Maya');

      // A second typist stacks beside the first, in arrival order; the
      // singular accessor keeps naming the first for the inbox preview.
      notifier.onThreadUpdate(
        'group_island',
        status: ThreadStatus.typing,
        typingCharacter: 'abigail',
      );
      expect(notifier.typingNamesFor('group_island'),
          <String>['Maya', 'Abigail']);
      expect(notifier.typingNameFor('group_island'), 'Maya');

      notifier.onThreadUpdate('group_island', status: ThreadStatus.online);
      expect(notifier.typingNameFor('group_island'), isNull);
    });

    testWidgets('a pop-up queues one card per chat and shows the next on dismiss',
        (WidgetTester tester) async {
      // Nothing here mounts the banner host, so no auto-dismiss is scheduled.
      // The player asked for a chat pop-up. Two things had to be true for it to
      // ever be seen: it must be drawn above the navigator (it is wrapped there
      // in `app.dart`), and three bubbles from one person must not stack three
      // cards — one per conversation, replaced as it is dismissed.
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      // Reading the island group, so bubbles elsewhere count as "new".
      notifier.onUiOpen('group_island');

      ChatMessage line(String id, String thread, String sender) => ChatMessage(
            scriptMessageId: id,
            threadId: thread,
            senderId: sender,
            messageType: MessageType.text,
            bodyText: 'line $id',
            sequenceOrder: id.hashCode,
          );


      notifier.onMessage(line('ping_a1', 'dm_abigail', 'abigail'));
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_abigail');
      notifier.onMessage(line('ping_a2', 'dm_abigail', 'abigail'));
      // Collapsed into the one card for that conversation, not a second card.
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_abigail');
      expect(
        container.read(gameStateProvider).pendingNotification?.senderId,
        'abigail',
        reason: 'the card needs a face to show',
      );

      // A second conversation waits its turn.
      notifier.onMessage(line('ping_k1', 'dm_kai', 'kai'));
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_abigail');

      notifier.dismissNotification();
      expect(container.read(gameStateProvider).pendingNotification, isNull);
      // The queue advances on a zero-length timer so the next card animates in
      // rather than snapping into place. `pump` runs it in fake time, where a
      // real `await` would let the provider's own timers fire.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_kai',
          reason: 'the next conversation never got its card');

      // Nothing pops up for the thread the player is reading.
      notifier.dismissNotification();
      notifier.onMessage(line('ping_g1', 'group_island', 'maya'));
      expect(container.read(gameStateProvider).pendingNotification, isNull);
    });

    testWidgets('opening one chat keeps another chat\'s pending ping',
        (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');

      ChatMessage line(String id, String thread, String sender) => ChatMessage(
            scriptMessageId: id,
            threadId: thread,
            senderId: sender,
            messageType: MessageType.text,
            bodyText: id,
            sequenceOrder: id.hashCode,
          );

      notifier.onMessage(line('ping_keep_abigail', 'dm_abigail', 'abigail'));
      notifier.onMessage(line('ping_read_kai', 'dm_kai', 'kai'));
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_abigail');

      // The Kai card is queued. Opening Kai must mark that ping read, but it
      // must not erase the still-unread Abigail card already on screen.
      await notifier.openThread('dm_kai');
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_abigail');

      notifier.dismissNotification();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(gameStateProvider).pendingNotification, isNull,
          reason: 'the queued Kai card was not removed when Kai was opened');
    });

    testWidgets('opening the chat on a banner advances the queue',
        (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');

      ChatMessage line(String id, String thread, String sender) => ChatMessage(
            scriptMessageId: id,
            threadId: thread,
            senderId: sender,
            messageType: MessageType.text,
            bodyText: id,
            sequenceOrder: id.hashCode,
          );

      notifier.onMessage(line('ping_open_abigail', 'dm_abigail', 'abigail'));
      notifier.onMessage(line('ping_next_kai', 'dm_kai', 'kai'));
      await notifier.openThread('dm_abigail');
      expect(container.read(gameStateProvider).pendingNotification, isNull);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(gameStateProvider).pendingNotification?.threadId,
          'dm_kai');
      notifier.dismissNotification();
      await tester.pump();
    });

    testWidgets('the notification banner stays until the player dismisses it',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            builder: (BuildContext context, Widget? child) =>
                NotificationBannerHost(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const SizedBox.shrink(),
          ),
        ),
      );
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');

      ChatMessage line(String id, String thread, String sender, int seq) =>
          ChatMessage(
            scriptMessageId: id,
            threadId: thread,
            senderId: sender,
            messageType: MessageType.text,
            bodyText: id,
            sequenceOrder: seq,
          );

      notifier.onMessage(line('banner_stay_a', 'dm_kai', 'kai', 13579));
      await tester.pump();
      expect(container.read(gameStateProvider).pendingNotification, isNotNull);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      // No auto-dismiss: a minute of fake time changes nothing.
      await tester.pump(const Duration(seconds: 60));
      expect(
        container.read(gameStateProvider).pendingNotification?.threadId,
        'dm_kai',
        reason: 'the banner dismissed itself',
      );

      // A second conversation queues behind the visible card; it must not
      // overwrite it.
      notifier.onMessage(line('banner_stay_b', 'dm_abigail', 'abigail', 24680));
      await tester.pump();
      expect(
        container.read(gameStateProvider).pendingNotification?.threadId,
        'dm_kai',
        reason: 'the queued card overwrote the visible one',
      );

      // The close button dismisses without opening anything, and the
      // queued card takes the screen.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        container.read(gameStateProvider).openThreadId,
        'group_island',
        reason: 'the close button opened the chat',
      );
      expect(
        container.read(gameStateProvider).pendingNotification?.threadId,
        'dm_abigail',
        reason: 'the queued card never took the screen',
      );

      // The second card is just as persistent, and a swipe down dismisses
      // it the same way.
      await tester.pump(const Duration(seconds: 60));
      expect(
        container.read(gameStateProvider).pendingNotification?.threadId,
        'dm_abigail',
      );
      await tester.fling(find.byType(Dismissible), const Offset(0, 300), 1200);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        container.read(gameStateProvider).pendingNotification,
        isNull,
        reason: 'the swipe did not dismiss the banner',
      );
    });

    testWidgets('a visible notification stays above pushed chats and opens its thread',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            builder: (BuildContext context, Widget? child) =>
                NotificationBannerHost(
              child: child ?? const SizedBox.shrink(),
            ),
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => const Scaffold(
                        body: Center(child: Text('underlying route')),
                      ),
                    ),
                  ),
                  child: const Text('push a route'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('push a route'));
      await tester.pumpAndSettle();
      expect(find.text('underlying route'), findsOneWidget);

      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');
      notifier.onMessage(
        const ChatMessage(
          scriptMessageId: 'banner_route_ping',
          threadId: 'dm_abigail',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'a message from Abigail',
          sequenceOrder: 7001,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('a message from Abigail'), findsOneWidget);
      expect(find.text('underlying route'), findsOneWidget,
          reason: 'the message banner must sit above a pushed chat route');

      await tester.tap(find.text('a message from Abigail'));
      // Stepped pumps, never pumpAndSettle: the conversation's input
      // cursor blinks forever now, so a chat route never settles.
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(container.read(gameStateProvider).openThreadId, 'dm_abigail');
      expect(find.byType(ChatRoomScreen), findsOneWidget,
          reason: 'tapping the banner must open the conversation it names');
    });

    testWidgets('tapping the banner opens its thread even when opening stalls',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(
        overrides: [
          gameStoreProvider.overrideWithValue(offlineStore),
          gameStateProvider.overrideWith(() => _StalledOpenNotifier()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            builder: (BuildContext context, Widget? child) =>
                NotificationBannerHost(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const Scaffold(body: Center(child: Text('home'))),
          ),
        ),
      );
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');
      notifier.onMessage(
        const ChatMessage(
          scriptMessageId: 'banner_stall_ping',
          threadId: 'dm_abigail',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'a ping whose open stalls',
          sequenceOrder: 7002,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('a ping whose open stalls'), findsOneWidget);
      await tester.tap(find.text('a ping whose open stalls'));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ChatRoomScreen), findsOneWidget,
          reason: 'navigation must not wait on the thread-open persist tail');
      expect(tester.takeException(), isNull);
    });

    test('an answered choice persists the next resume pointer', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      final NtbProgram mini = NtbParser(
        assetLoader: (String _) async => '',
      ).parseSource('''
:: ep1_start
@choice id="persisted_choice"
  @reply text="continue"
''');

      await notifier.startNewGame(program: mini);
      for (int i = 0; i < 40; i++) {
        if (container.read(gameStateProvider).activeChoice != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final List<NtbNode>? options =
          container.read(gameStateProvider).activeChoice;
      expect(options, isNotNull,
          reason: 'the test run never reached its choice');
      final int expectedPointer = mini.length;

      await notifier.chooseOption(options!.first);
      for (int i = 0; i < 40; i++) {
        if (container.read(gameStateProvider).save?.instructionPointerIndex ==
            expectedPointer) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await notifier.waitForAutosave();
      expect(container.read(gameStateProvider).save?.instructionPointerIndex,
          expectedPointer);
      expect(IsarService.instance.activeSave?.instructionPointerIndex,
          expectedPointer,
          reason: 'the local save must not re-ask the answered choice');
    });

    test('a duplicate replay does not increase an unread badge', () async {
      await IsarService.instance.clearMessages();
      await IsarService.instance.saveThreads(ChatThreads.seed);
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      notifier.onUiOpen('group_island');

      const ChatMessage replayed = ChatMessage(
        scriptMessageId: 'resume_duplicate_unread',
        threadId: 'dm_kai',
        senderId: 'kai',
        messageType: MessageType.text,
        bodyText: 'the same line after resume',
        sequenceOrder: 7101,
      );
      void deliver() {
        notifier.onMessage(replayed);
        notifier.onThreadUpdate('dm_kai', message: replayed);
      }

      deliver();
      expect(container.read(gameStateProvider).unreadByThread['dm_kai'], 1);
      deliver();
      expect(container.read(gameStateProvider).unreadByThread['dm_kai'], 1,
          reason: 'replaying the saved bubble must not count it as new twice');
      expect(notifier.messagesFor('dm_kai'), hasLength(1));
    });

    testWidgets('a fresh run clears prior notifications, reactions and thumbnails',
        (WidgetTester tester) async {
      // A replay reuses script message ids. Every cache and pop-up tied to the
      // previous run must go too, including media-only inbox fallbacks restored
      // from disk before the player opens a chat.
      await IsarService.instance.clearMessages();
      await IsarService.instance.saveThreads(
        ChatThreads.seed.map((ChatThread thread) => thread.copyWith(
              unreadCount: thread.threadId == 'dm_kai' ? 3 : 0,
            )),
      );
      expect(IsarService.instance.unreadCountFor('dm_kai'), 3,
          reason: 'the service must read the persisted thread badge');
      await IsarService.instance.saveInboxLastMedia(<String, dynamic>{
        'dm_kai': <String, dynamic>{
          'senderId': 'kai',
          'messageType': 'image',
          'mediaFile': 'img_kai_boat.jpg',
          'sequenceOrder': 3,
        },
      });

      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      expect(notifier.lastMessageFor('dm_kai')?.mediaFile,
          'img_kai_boat.jpg');
      notifier.onUiOpen('group_island');
      notifier.onMessage(
        const ChatMessage(
          scriptMessageId: 'old_run_reaction',
          threadId: 'group_island',
          senderId: 'maya',
          messageType: MessageType.text,
          bodyText: 'old line',
          sequenceOrder: 7102,
        ),
      );
      notifier.onReaction(
        threadId: 'group_island',
        targetMessageId: 'old_run_reaction',
        senderId: 'abigail',
        emoji: '❤',
      );
      notifier.onMessage(
        const ChatMessage(
          scriptMessageId: 'old_run_ping_a',
          threadId: 'dm_abigail',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'old ping A',
          sequenceOrder: 7103,
        ),
      );
      notifier.onMessage(
        const ChatMessage(
          scriptMessageId: 'old_run_ping_b',
          threadId: 'dm_kai',
          senderId: 'kai',
          messageType: MessageType.text,
          bodyText: 'old ping B',
          sequenceOrder: 7104,
        ),
      );
      expect(notifier.reactionFor('old_run_reaction'), '❤');
      expect(container.read(gameStateProvider).pendingNotification, isNotNull);

      final NtbProgram mini = NtbParser(
        assetLoader: (String _) async => '',
      ).parseSource(
        ':: ep1_start\n'
        '@environment time="07:42 AM"\n',
      );
      await notifier.startNewGame(program: mini);
      expect(container.read(gameStateProvider).pendingNotification, isNull);
      expect(container.read(gameStateProvider).unreadTotal, 0);
      expect(IsarService.instance.unreadCountFor('dm_kai'), 0);
      expect(notifier.reactionFor('old_run_reaction'), isNull);
      expect(notifier.lastMessageFor('dm_kai'), isNull);
      expect(notifier.messagesFor('dm_abigail'), isEmpty);

      // The hidden queue is cleared too; a later dismiss cannot resurrect an
      // old run's card after the new run has begun.
      notifier.dismissNotification();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(gameStateProvider).pendingNotification, isNull);
    });

    test('a system line lands in a thread the player can open', () async {
      // Regression: every `@system_message chat="system"` line — the escrow
      // record, each MULTIMEDIA PACKAGE notice — used to be written to a bucket
      // with no thread behind it. The screen could not open 'system', so the
      // story reacted to a document the player never saw while the unread badge
      // counted a row that did not exist.
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);
      // Drive it through the real interpreter: the script owns the thread id,
      // so this fails if `_threadFor` and the inbox ever disagree again.
      await notifier.startNewGame(
        program: NtbParser(assetLoader: (String _) async => '').parseSource(
          ':: ep1_start\n'
          '@system_message chat="system" text="PUBLIC ESCROW: 1 record found."\n',
        ),
      );

      final List<ChatThread> visible =
          container.read(visibleThreadsProvider(ChatCategory.island));
      final ChatThread records = visible.firstWhere(
        (ChatThread t) => t.threadId == 'system',
        orElse: () => fail(
          'chat="system" produced a thread the inbox cannot show',
        ),
      );
      expect(records.displayName, isNotEmpty);
      expect(records.lastMessagePreview, contains('PUBLIC ESCROW'));
      // The badge is tallied on the map (what the tab strip and the tile read).
      expect(
        container.read(gameStateProvider).unreadByThread['system'],
        greaterThan(0),
      );
      expect(
        container.read(threadMessagesProvider('system')).single.bodyText,
        contains('PUBLIC ESCROW'),
      );

      // Opening it clears the badge like any other conversation.
      await notifier.openThread('system');
      expect(
        container.read(gameStateProvider).unreadByThread.containsKey('system'),
        isFalse,
      );
      expect(
        container
            .read(visibleThreadsProvider(ChatCategory.island))
            .any((ChatThread t) => t.threadId == 'system'),
        isTrue,
        reason: 'reading the line must not hide it again',
      );
    });

    test('the billing rail follows the install source, not just the build flag', () {
      // The release APK is compiled for Google Play. On a Galaxy or Amazon
      // device that used to keep the Play rail, which reported itself as Play
      // and then offered a payment sheet that could never complete.
      expect(StoreChannel.resolve('com.android.vending', StoreType.googlePlay),
          StoreType.googlePlay);
      expect(StoreChannel.resolve('com.amazon.venezia', StoreType.googlePlay),
          StoreType.amazon);
      expect(
          StoreChannel.resolve(
              'com.sec.android.app.samsungapps', StoreType.googlePlay),
          StoreType.samsung);

      // Sideloaded APKs (a browser download, a release page) have no installer:
      // keep whatever the build was compiled for.
      expect(StoreChannel.resolve(null, StoreType.amazon), StoreType.amazon);
      expect(StoreChannel.resolve('', StoreType.samsung), StoreType.samsung);
      expect(StoreChannel.resolve('com.example.filemanager', StoreType.googlePlay),
          StoreType.googlePlay);

      // One rail can charge. The other two are recognised only so the store
      // sheet can say purchases are Play-only instead of failing after a tap.
      expect(StoreType.googlePlay.canCharge, isTrue);
      expect(StoreType.amazon.canCharge, isFalse);
      expect(StoreType.samsung.canCharge, isFalse);
    });

    test('story clock advances between bubbles and honours script anchors', () {
      expect(StoryClock.format(StoryClock.parse('07:42 AM')!), '07:42 AM');
      expect(StoryClock.format(StoryClock.parse('12:05 PM')!), '12:05 PM');
      expect(StoryClock.parse('not a time'), isNull);

      // Each message adds its own minutes, so consecutive bubbles differ.
      String t = '03:15 PM';
      final List<String> stamps = <String>[];
      for (int i = 0; i < 4; i++) {
        t = StoryClock.advance(t);
        stamps.add(t);
      }
      expect(stamps, <String>['03:17 PM', '03:19 PM', '03:21 PM', '03:23 PM']);
      expect(stamps.toSet().length, 4);

      // A new conversation opens with a longer gap.
      expect(StoryClock.advance('03:15 PM', sceneChanged: true), '03:22 PM');

      // Midnight and noon roll over without inventing a date.
      expect(StoryClock.advance('11:59 PM'), '12:01 AM');
      expect(StoryClock.advance('11:58 AM'), '12:00 PM');
    });

    test('resume from the hub does not park on a choice', () async {
      // Regression guard for the reported "SYNCING..." freeze: `resume()`
      // awaited the interpreter, which stops on the first @choice. Returning
      // from that await required a choice the player could not see.
      //
      // A plain `test`, not `testWidgets`: this drives real timers, and the
      // widget tester's fake clock would never let the script advance.

      final NtbParser parser = NtbParser(assetLoader: (String _) async => '');
      final NtbProgram mini = parser.parseSource(
        ':: ep1_start\n'
        '@message id="m1" chat="group_island" sender="abigail" text="you awake?"\n'
        '@choice id="c1"\n'
        '  @reply text="yeah"\n'
        '    @goto ep1_start\n',
      );
      final NtbParserResult parsed = NtbParserResult(
        program: mini,
        warnings: const <String>[],
        metadata: const <String, String>{},
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          gameStoreProvider.overrideWithValue(offlineStore),
          ntbProgramProvider.overrideWith((Ref ref) async => parsed),
        ],
      );
      addTearDown(container.dispose);

      final GameStateNotifier notifier = container.read(gameStateProvider.notifier);
      // Collapse the delivery/typing beats: this test is about the await, not
      // the pacing.
      await notifier.setPace(100);
      await notifier.startNewGame(program: mini);

      // This is the freeze: the call must come back while the script is still
      // parked on the choice.
      final Stopwatch watch = Stopwatch()..start();
      try {
        await notifier.resume(program: mini).timeout(const Duration(seconds: 5));
      } on TimeoutException {
        fail('resume() blocked on the interpreter for 5 s — the SYNCING freeze is back');
      }
      watch.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));

      // The background drive must then actually reach the choice, and the
      // loading banner must clear there rather than waiting for run() to end.
      for (int i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (container.read(gameStateProvider).interpreterStatus ==
            InterpreterStatus.awaitingChoice) {
          break;
        }
      }
      final GameScreenState after = container.read(gameStateProvider);
      expect(after.save, isNotNull);
      expect(after.interpreterStatus, InterpreterStatus.awaitingChoice);
      expect(after.bootStatus, isNull);
      expect(after.activeChoice, isNotNull);
    });

    testWidgets('inbox starts with only the group chat; DMs appear when written',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // A brand-new game: the inbox must not spoil the cast.
      final GameStateNotifier notifier = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      ).read(gameStateProvider.notifier);

      final List<String> fresh = notifier.state
          .threadsFor(null, startedThreads: const <String>{})
          .map((ChatThread t) => t.threadId)
          .toList();
      expect(fresh, <String>['group_island']);

      // Once a character writes, their DM is revealed — and only theirs.
      final List<String> afterDm = notifier.state
          .threadsFor(null, startedThreads: const <String>{'dm_jessica'})
          .map((ChatThread t) => t.threadId)
          .toList();
      expect(afterDm, containsAll(<String>['group_island', 'dm_jessica']));
      expect(afterDm, isNot(contains('dm_kathy')));

      // The category tabs still filter the revealed set.
      expect(
        notifier.state
            .threadsFor(ChatCategory.home, startedThreads: const <String>{'dm_jessica'})
            .map((ChatThread t) => t.threadId),
        isEmpty,
      );
    });

    testWidgets('store sheet renders every row without overflowing',
        (WidgetTester tester) async {
      // The reported screenshots were layout faults: a BUY pill riding over the
      // STARTER tag, and blurbs squeezed into one word per line. Walk the whole
      // sheet at a narrow width and assert nothing overflows on the way down.
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const Scaffold(body: StoreModalSheet()), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('the relay store'), findsOneWidget);
      expect(find.textContaining('Spend once.'), findsOneWidget);
      expect(
        find.textContaining('All premium choices and Multimedia content are included'),
        findsNothing,
      );
      // The paid restore action sits below the featured package and coin packs,
      // so the lazy list does not build it until the player scrolls down. Walk
      // the actual list instead of using scrollUntilVisible: that helper can
      // lose its Scrollable finder when a lazy row is rebuilt mid-scroll.
      final Finder sheet = find.byType(ListView).first;
      final Finder restoreAction = find.textContaining('RESTORE PURCHASES');
      bool restoreBuilt = restoreAction.evaluate().isNotEmpty;
      for (int i = 0; i < 12 && !restoreBuilt; i++) {
        await tester.drag(sheet, const Offset(0, -260));
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow while revealing restore at page $i',
        );
        restoreBuilt = restoreAction.evaluate().isNotEmpty;
      }
      expect(
        restoreBuilt,
        isTrue,
        reason: 'the paid restore action should be reachable by scrolling',
      );
      expect(restoreAction, findsOneWidget);

      // Continue through the rest of the sheet to check every row for overflow.
      for (int i = 0; i < 6; i++) {
        await tester.drag(sheet, const Offset(0, -260));
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull, reason: 'overflow at page $i');
      }

      // The paid store accurately explains the signed-out state instead of
      // promising that balances sync to an account that is not connected.
      final Finder signedOutFooter =
          find.textContaining('Not signed in — coins stay on this phone only.');
      bool footerBuilt = signedOutFooter.evaluate().isNotEmpty;
      for (int i = 0; i < 12 && !footerBuilt; i++) {
        await tester.drag(sheet, const Offset(0, -260));
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow while revealing signed-out footer at page $i',
        );
        footerBuilt = signedOutFooter.evaluate().isNotEmpty;
      }
      expect(
        footerBuilt,
        isTrue,
        reason: 'the signed-out store note should be reachable by scrolling',
      );
      expect(signedOutFooter, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('phone inbox renders the thread list', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.pumpWidget(_host(const PhoneInboxScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PhoneInboxScreen), findsOneWidget);
      // Spec §1: the status bar is pure OS chrome — no coin pill, no profile
      // entry, no back arrow. Coins live on Home and in the store sheet; the
      // profile entry is the framed portrait disc on the OS home screen.
      expect(find.byIcon(Icons.toll_rounded), findsNothing);
      expect(find.text('7:42 AM'), findsOneWidget);
      expect(find.byIcon(Icons.person_outline_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    /// The asset an <Image> is displaying, unwrapped.
    ///
    /// `Image.asset(..., cacheWidth:)` — which the avatar and the thumbnail both
    /// use, to decode at the size they are drawn — wraps the provider in a
    /// [ResizeImage]. Checking `image.image is AssetImage` therefore silently
    /// reports "no image" for every thumbnail on the board.
    String? assetOf(Image image) {
      ImageProvider<Object> provider = image.image;
      if (provider is ResizeImage) provider = provider.imageProvider;
      return provider is AssetImage ? provider.assetName : null;
    }

    testWidgets('the inbox is a board of cards: cliff behind, glass panel',
        (WidgetTester tester) async {
      // The screen stopped being the phone. Three things have to stay true or
      // it silently reverts to a messaging app: the cliff is behind it, the
      // conversation list sits inside a panel that does not reach the edges,
      // and the list fills the phone edge to edge (Episode 2 OS, spec §2).
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const PhoneInboxScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // 1. The ground behind: solid charcoal now — no wallpaper plate, no
      //    glass slab over a scene (spec §2, revised).
      expect(find.byType(InboxBackdrop), findsOneWidget);
      expect(
        tester
            .widgetList<ColoredBox>(
              find.descendant(
                of: find.byType(InboxBackdrop),
                matching: find.byType(ColoredBox),
              ),
            )
            .single
            .color,
        const Color(0xFF0F0F0F),
      );
      expect(
        tester
            .widgetList<Image>(find.byType(Image))
            .map(assetOf)
            .contains(AssetCatalog.titleBackground),
        isFalse,
        reason: 'the old wallpaper plate is still in the tree',
      );

      // 2. The panel: flat and full-screen under the Episode 2 OS (spec §2),
      //    titled the way a phone titles it — one clean word.
      expect(find.text('Messenger'), findsOneWidget);
      final Rect panel = tester.getRect(find.byKey(const Key('relay_board_panel')));
      expect(panel.left, 0);
      expect(panel.right, 400);

      // 3. No location tabs any more: phones sort chats by recency, so the
      //    list is one unified chronological column.
      for (final String label in <String>['all', 'island', 'home']) {
        expect(find.text(label), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new line lights the row: charcoal fill, blue dot, no bang',
        (WidgetTester tester) async {
      // The whole point of the row: an unread conversation lights up the
      // secure-phone way (spec §2, revised): #1C1C1E fill and a small
      // static blue dot right of the avatar — never a red exclamation,
      // never a thumbnail pasted on the list. The photograph stays in
      // the conversation where it belongs.
      //
      // The message goes through the same door the interpreter uses — a direct
      // @message leaves `onMessage` and deliberately does no inbox bookkeeping
      // (the script follows it with @thread_update), so `onMessage` alone would
      // test a state the game never renders. Both calls here mirror what part
      // one actually emits for an image line.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const PhoneInboxScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));

      int unreadRows() => tester
          .widgetList<Ink>(find.byType(Ink))
          .where((Ink ink) {
            final Decoration? d = ink.decoration;
            return d is BoxDecoration && d.color == const Color(0xFF1C1C1E);
          })
          .length;

      // Nothing has written to this fresh mirror yet: no row may light up.
      expect(unreadRows(), 0);

      final ChatMessage flowers = ChatMessage(
        scriptMessageId: 'board_flowers',
        threadId: 'dm_abigail',
        senderId: 'abigail',
        messageType: MessageType.image,
        bodyText: '',
        sequenceOrder: 9001,
        mediaFile: 'img_abigail_red_flowers.jpg',
        mediaCaption: 'wound through the fence by the pier',
        inGameTimestamp: '09:14 PM',
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(PhoneInboxScreen)),
      );
      container.read(gameStateProvider.notifier).onMessage(flowers);
      container.read(gameStateProvider.notifier).onThreadUpdate(
            'dm_abigail',
            status: ThreadStatus.online,
            message: flowers,
          );
      await tester.pump(const Duration(milliseconds: 200));

      // The row exists, is lit, and the blue dot marks it unread.
      expect(find.text('Abigail'), findsOneWidget);
      expect(unreadRows(), 1);
      final bool blueDot = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .any((DecoratedBox w) {
        final Decoration? d = w.decoration;
        return d is BoxDecoration &&
            d.shape == BoxShape.circle &&
            d.color == const Color(0xFF0A84FF);
      });
      expect(blueDot, isTrue, reason: 'no blue unread dot beside the avatar');
      expect(find.text('!'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the board fits a narrow phone without overflowing',
        (WidgetTester tester) async {
      // The card is a four-part row (portrait, name, preview, photograph) and
      // the panel is inset, so the narrow case is the one that breaks first.
      // The group relay is always on the board, which gives a card to squeeze.
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // A layout fault's one-line summary ("overflowed by 8.5 pixels") never
      // says *which* row, and neither a test log nor a CI annotation gives you
      // the creator chain. Printing the detail here does: the framework's own
      // report names the widget and the file it came from.
      final void Function(FlutterErrorDetails)? previous = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        if (details.exceptionAsString().contains('overflowed')) {
          debugPrint('--- OVERFLOW DETAIL ---\n${details.toString()}');
        }
        previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);

      await tester.pumpWidget(
        _host(const PhoneInboxScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(InboxBackdrop), findsOneWidget);
      expect(find.text('Messenger'), findsOneWidget);
      expect(find.text('Island Group'), findsOneWidget);
      expect(find.textContaining('Sector Four'), findsNothing);
      expect(find.text('no active relays'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shell is full-screen and re-applies on resume',
        (WidgetTester tester) async {
      // The phone's own status bar sat on top of the game's, so there were two
      // batteries and two clocks. Immersive mode is the fix, and the part that
      // actually breaks in the field is the resume: Android puts the bars back
      // after a call or a notification. Both are asserted, because "it works
      // until you switch apps" is not a bug a widget test would otherwise see.
      final List<MethodCall> chrome = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method.startsWith('SystemChrome')) chrome.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      // `handleAppLifecycleStateChanged` lives on the concrete binding, not
      // on the WidgetTester.
      final TestWidgetsFlutterBinding fakeLifecycle = tester.binding;
      final int before = NtbSystemChrome.applied;
      await NtbSystemChrome.enterImmersive();
      expect(NtbSystemChrome.immersive, isTrue);
      expect(NtbSystemChrome.applied, before + 1);
      expect(
        chrome.where((MethodCall c) =>
            c.method == 'SystemChrome.setEnabledSystemUIMode'),
        isNotEmpty,
      );
      // immersiveSticky, not the default: `SystemUiMode.immersive` brings the
      // bars back on the first touch, and in this game the player's first touch
      // is a choice. The engine receives the enum's own name.
      expect(
        chrome
            .lastWhere((MethodCall c) =>
                c.method == 'SystemChrome.setEnabledSystemUIMode')
            .arguments,
        'SystemUiMode.immersiveSticky',
      );

      NtbSystemChrome.watchLifecycle();
      // Drive the observer the way the engine does.
      fakeLifecycle.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeLifecycle.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(NtbSystemChrome.applied, before + 2,
          reason: 'the bars are not re-hidden after a resume');
    });

    testWidgets('the inbox header is the OS bar: clock, wifi, signal, battery, nothing else',
        (WidgetTester tester) async {
      // Master spec §1: the bar is a real phone's status bar. What used to
      // sit up here — a truncated location readout, a simulated signal
      // meter, a battery percentage, a coin pill and a back arrow — was a
      // second phone drawn inside the first, and a game HUD besides. Gone:
      // the clock (from @environment), the wifi arcs, four signal bars and
      // a painted battery outline are all that remain.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const PhoneInboxScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('7:42 AM'), findsOneWidget);
      expect(find.byIcon(Icons.toll_rounded), findsNothing);
      // The old hardware readout is gone.
      expect(find.text('Home - Bedroom'), findsNothing);
      expect(find.text('ONLINE'), findsNothing);
      expect(find.text('5G'), findsNothing);
      // And no second battery percentage anywhere on the chrome.
      expect(find.textContaining('82%'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the gesture bar flies: accent pill, app dock, no fake buttons',
        (WidgetTester tester) async {
      // Master spec §1 (revised): a real phone has no floating Home/Back
      // buttons. Navigation is the native gesture bar — a 134x5 accent
      // pill (tap = home) 8px off the bottom edge and an invisible 20px
      // left-edge back strip — and the frosted dock under the grid
      // carries apps, not buttons: Messages, Notes, Files, Terminal.
      // The retired "Signal Tuner" / "Evidence" titles never reach the
      // player, and the swipe-up drawer lists the nine real apps.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));


      await tester.pumpWidget(
        _host(const PhoneHomeScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // The dock holds apps now — no Home/Back buttons anywhere.
      expect(find.byType(PhoneDock), findsOneWidget);
      expect(find.byKey(const Key('os-app-dock')), findsOneWidget);
      expect(find.byKey(const Key('phone-dock-home')), findsNothing);
      expect(find.byKey(const Key('phone-dock-back')), findsNothing);
      expect(find.text('Home'), findsNothing);
      expect(find.text('Back'), findsNothing);
      final Finder dock = find.byKey(const Key('os-app-dock'));
      for (final String label
          in <String>['Messages', 'Notes', 'Files', 'Terminal']) {
        expect(find.descendant(of: dock, matching: find.text(label)),
            findsOneWidget,
            reason: label);
      }

      // The gesture pill: exactly 134x5, accent-coloured (player pick).
      final Finder pill = find.byKey(const Key('gesture-pill-home'));
      expect(pill, findsOneWidget);
      expect(tester.getSize(pill), const Size(134, 5));

      // Home grid (launcher layout): Blue, Profile, Settings, Store on
      // row one; Dead Reckoning wraps to row two's first cell.
      for (final String label in <String>[
        'Blue',
        'Profile',
        'Settings',
        'Store',
        'Dead Reckoning'
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Signal Tuner'), findsNothing);
      expect(find.text('Evidence'), findsNothing);

      // Pill tap at Home: wakes in place (already the first route).
      await tester.tap(pill);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PhoneHomeScreen), findsOneWidget);

      // Left-edge tap: the invisible back strip answers; at Home the
      // popUntil-first is a no-op and the screen stays.
      await tester.tapAt(const Offset(6, 420));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PhoneHomeScreen), findsOneWidget);

      // The drawer: chevron tap opens the alphabetical catalogue.
      await tester.tap(find.byKey(const Key('os-drawer-handle')));
      // Stepped pumps, like a real 60fps push: one big jump can leave
      // the transition mid-flight with Home still onstage, doubling
      // every label the home grid/dock also carries.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      // Scope every label assert to the drawer subtree: while the push
      // settles, Home can still count as onstage, and its grid/dock
      // labels would double the drawer ones in a global find.
      expect(find.byKey(const Key('os-app-drawer')), findsOneWidget);
      Finder drawerText(String label) => find.descendant(
            of: find.byKey(const Key('os-app-drawer')),
            matching: find.text(label, skipOffstage: false),
          );
      for (final String label in <String>[
        'Blue',
        'Dead Reckoning',
        'Files',
        'Messages',
        'Notes',
        'Profile',
        'Settings',
        'Store',
        'Terminal',
      ]) {
        expect(drawerText(label), findsOneWidget, reason: label);
      }
      // Launcher grid (nine apps, four fixed columns, alphabetical):
      // Blue left of Dead Reckoning on row one; Terminal (ninth) wraps
      // to the first cell of row three — below Notes, left of the
      // Settings/Store row above it.
      expect(tester.getTopLeft(drawerText('Blue')).dx,
          lessThan(tester.getTopLeft(drawerText('Dead Reckoning')).dx));
      expect(tester.getTopLeft(drawerText('Terminal')).dy,
          greaterThan(tester.getTopLeft(drawerText('Settings')).dy));
      expect(tester.getTopLeft(drawerText('Terminal')).dx,
          lessThan(tester.getTopLeft(drawerText('Settings')).dx));

      // Pill tap in the drawer pops back to Home. Scoped to the drawer
      // subtree: find.byKey alone also matches Home's pill underneath
      // (the previous route stays onstage-flagged in this harness).
      await tester.tap(find.descendant(
        of: find.byKey(const Key('os-app-drawer')),
        matching: find.byKey(const Key('gesture-pill-home')),
      ));
      // Bounded pump-loop until the exit transition has fully run (the
      // exiting route stays in the tree until its animation ends).
      for (int i = 0;
          i < 24 &&
              find.byKey(const Key('os-app-drawer')).evaluate().isNotEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Drawer gone (the dock's own Terminal label, of course, stays).
      expect(find.byKey(const Key('os-app-drawer')), findsNothing);
      expect(tester.takeException(), isNull);
    });


    testWidgets('a GIF wallpaper animates via ExtendedImage; a JPG stays Image.file',
        (WidgetTester tester) async {
      // The picker used to flatten GIFs to a still JPEG (image_picker
      // recompression + a hardcoded .jpg target) and the renderer only ever
      // painted Image.file. Now file_picker preserves the bytes/extension and
      // the renderer branches on it: GIF through ExtendedImage (animated,
      // decode capped), statics untouched on Image.file.
      // Real file IO cannot complete inside testWidgets' fake-async zone
      // (it hangs to the 10-minute timeout) — stage the copies in runAsync,
      // the same pattern the capture harness uses.
      late final Directory dir;
      late final File gif;
      late final File jpg;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('wallpaper_widgets');
        gif = File('${dir.path}/anim.gif')
          ..writeAsBytesSync(
            await File('assets/images/wallpaper_capture.gif').readAsBytes(),
          );
        jpg = File('${dir.path}/still.jpg')
          ..writeAsBytesSync(
            await File('assets/images/sub_level_b_room.jpg').readAsBytes(),
          );
      });
      addTearDown(() => dir.deleteSync(recursive: true));

      await tester.pumpWidget(
        _host(
          PhoneWallpaper(
            def: WallpaperDef.byId('cliff'),
            customPath: gif.path,
          ),
          store: offlineStore,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byType(ExtendedImage),
        findsOneWidget,
        reason: 'a .gif wallpaper must render through the animated path',
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _host(
          PhoneWallpaper(
            def: WallpaperDef.byId('cliff'),
            customPath: jpg.path,
          ),
          store: offlineStore,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byType(ExtendedImage),
        findsNothing,
        reason: 'a still wallpaper must not pay for the animated path',
      );
      expect(
        find.byType(Image),
        findsWidgets,
        reason: 'a JPG wallpaper renders as a plain Image.file',
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      tester.takeException();
    });

    testWidgets('the Settings Vibration toggle gates all haptics',
        (WidgetTester tester) async {
      // Settings -> Sound -> Vibration: a real third row in the Sound
      // group, default on, persisted to vibration_enabled. Flipping it off
      // must flip the gate every haptic call site in the app checks.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(() async {
        await HapticsService.setEnabled(true);
      });

      await tester.pumpWidget(_host(const SettingsScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Vibration'), findsOneWidget);
      expect(find.text('haptic feedback and system vibration'), findsOneWidget);
      // The UMP privacy row only exists where Google requires the entry
      // point; with no platform consent runtime it stays hidden.
      expect(find.text('Manage Ad Consent'), findsNothing);
      final Finder row = find
          .ancestor(of: find.text('Vibration'), matching: find.byType(Row))
          .first;
      final Finder toggle =
          find.descendant(of: row, matching: find.byType(Switch));
      expect(tester.widget<Switch>(toggle).value, isTrue,
          reason: 'Vibration defaults on');

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
        listen: false,
      );
      await container.read(vibrationEnabledProvider.notifier).setEnabled(true);
      await tester.pump();

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(container.read(vibrationEnabledProvider), isFalse);
      expect(HapticsService.isEnabled, isFalse);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('vibration_enabled'), isFalse);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(HapticsService.isEnabled, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the wallpaper picker opens from the Settings gear',
        (WidgetTester tester) async {
      // The picker used to hide behind a long-press on the wallpaper; the
      // foundation pass puts it where a phone keeps it — behind the
      // Settings tile in the home grid. Since round 13 the gear opens the
      // Settings app, and the picker is its Wallpaper group. The picker
      // page is full-screen on #121212: My Photos (device gallery) and
      // the Default Wallpapers strip — Fog/Cliff/Ocean stills plus the two
      // animated defaults carrying the 25 Coins tag. Choosing saves
      // instantly (phoneOsProvider); the page stays open to compare, ×
      // leaves.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const PhoneHomeScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('Settings'));
      // Stepped pumps, like a real 60fps push: one big pump can leave the
      // transition mid-flight with the incoming page still offstage.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.byType(SettingsScreen), findsOneWidget);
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
      await tester.pump();

      expect(find.byType(WallpaperPickerScreen), findsOneWidget);
      expect(find.text('MY PHOTOS', skipOffstage: false), findsOneWidget);
      expect(find.text('DEFAULT WALLPAPERS', skipOffstage: false), findsOneWidget);
      expect(find.text('Fog', skipOffstage: false), findsOneWidget);
      expect(find.text('Cliff', skipOffstage: false), findsOneWidget);
      expect(find.text('Ocean', skipOffstage: false), findsOneWidget);
      // Eight defaults now: the paid thumbs (fog/neon) sit past the fold
      // of the horizontal lazy strip, so their badges are not built yet.
      // Scroll the strip until the last label is built (a unique-text
      // finder — scrollUntilVisible resolves its target with .single,
      // which the two identical badges would break), then both badges
      // in that neighbourhood exist.
      await tester.scrollUntilVisible(
        find.text('Tide neon'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('25 Coins', skipOffstage: false), findsNWidgets(2));

      // Picking a default selects it in place. The strip was scrolled to
      // the far end for the badge check, so scroll back to the first
      // thumb before tapping it (the lazy strip has unbuilt it).
      await tester.scrollUntilVisible(
        find.text('Cliff'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Cliff'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(WallpaperPickerScreen), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      // Pump in steps until the pop transition has fully run (the exiting
      // route stays in the tree until its animation completes).
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(WallpaperPickerScreen).evaluate().isEmpty) break;
      }
      expect(find.byType(WallpaperPickerScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the notch: the header clears the top inset and the art does not',
        (WidgetTester tester) async {
      // Two promises at once. The game's chrome has to stay out of the camera
      // cutout, and the cliff has to run to the physical edge — a backdrop that
      // also respected the inset would leave a black band at the top of a
      // full-screen game.
      //
      // The inset is injected as a MediaQuery inside the app rather than by
      // setting it on the test view: MaterialApp installs its own MediaQuery
      // from the view, so one placed outside it is simply replaced.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(
          const MediaQuery(
            // A modern phone's cutout.
            data: MediaQueryData(padding: EdgeInsets.only(top: 47)),
            child: PhoneInboxScreen(),
          ),
          store: offlineStore,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.getRect(find.byType(InboxBackdrop)).top, 0,
          reason: 'the cliff does not reach the top of the screen');
      expect(
        tester.getRect(find.text('7:42 AM')).top,
        greaterThan(47),
        reason: 'the clock is under the camera cutout',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('chat room opens a seeded thread', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.pumpWidget(_host(const ChatRoomScreen(threadId: 'group_island'), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ChatRoomScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a bubble arriving in the open thread raises the new-messages divider',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData(
              fontFamily: AppTypography.inter,
              scaffoldBackgroundColor: AppColors.bgVoid,
              useMaterial3: true,
            ),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const ChatRoomScreen(threadId: 'group_island'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final GameStateNotifier notifier =
          container.read(gameStateProvider.notifier);

      ChatMessage probe(int i) => ChatMessage(
            scriptMessageId: 'divider_probe_$i',
            threadId: 'group_island',
            senderId: 'maya',
            messageType: MessageType.text,
            bodyText: 'divider probe line $i',
            sequenceOrder: 77000 + i,
          );

      // One bubble first, so the opened-at snapshot exists before the live
      // run: on a thread that starts empty, the first build with bubbles
      // would otherwise snapshot the run itself and no divider could form.
      notifier.onMessage(probe(-1));
      await tester.pump(const Duration(milliseconds: 400));

      // Enough live bubbles that the list really scrolls: the divider must
      // sit above the first of them, counting the whole live run. The
      // thread opens pinned to its newest line, so the divider starts
      // above the viewport — walk up until the list builds it.
      for (int i = 0; i < 25; i++) {
        notifier.onMessage(probe(i));
      }
      await tester.pump(const Duration(milliseconds: 400));

      bool dividerBuilt() =>
          find.textContaining('NEW MESSAGES').evaluate().isNotEmpty;
      for (int i = 0; i < 20 && !dividerBuilt(); i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.textContaining('NEW MESSAGES'), findsOneWidget);
      expect(
        find.textContaining('NEW MESSAGES ·'),
        findsNothing,
        reason: 'the divider grew its count back',
      );
      expect(
        find.byIcon(Icons.chat_bubble_outline_rounded).evaluate().length,
        greaterThanOrEqualTo(1),
        reason: 'the divider lost its speech-bubble mark',
      );

      // A further bubble while the player is away from the bottom joins
      // the same unread batch: still exactly one divider, above the
      // batch's first bubble — never one per message.
      notifier.onMessage(probe(25));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('NEW MESSAGES'), findsOneWidget);

      // Dragging back to the newest line hides the jump pill, but the
      // divider STAYS above the batch's first bubble for the whole visit:
      // folding it forward on catch-up stranded it below bubbles the
      // player had never read (device report). It clears on re-entry,
      // when the opened-at snapshot covers the whole run.
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pump(const Duration(seconds: 2));
      for (int i = 0; i < 20 && !dividerBuilt(); i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.textContaining('NEW MESSAGES'), findsOneWidget,
          reason: 'the divider moved during the visit');

      // Leaving and coming back clears it: everything is read now.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData(
              fontFamily: AppTypography.inter,
              scaffoldBackgroundColor: AppColors.bgVoid,
              useMaterial3: true,
            ),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const ChatRoomScreen(threadId: 'group_island'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('NEW MESSAGES'), findsNothing,
          reason: 'the divider survived re-entry');
      expect(tester.takeException(), isNull);
    });

    test('the new-messages divider label exists in every language', () {
      const Map<String, String> expected = <String, String>{
        'en': 'NEW MESSAGES',
        'de': 'NEUE NACHRICHTEN',
        'fr': 'NOUVEAUX MESSAGES',
      };
      for (final MapEntry<String, String> entry in expected.entries) {
        final AppLocalizations l10n =
            AppLocalizations.forLocale(Locale(entry.key));
        expect(
          l10n.t('chat.new_messages').toUpperCase(),
          entry.value,
          reason: entry.key,
        );
      }
    });

    testWidgets('medium puzzles render the Ep2 signal tuner', (WidgetTester tester) async {
      // Episode 2 (§5): medium/hard run the dual-axis Signal Tuner inside the
      // same TerminalScreen contract; `easy` keeps the legacy grid (the
      // win test below).
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.pumpWidget(_host(
        const TerminalScreen(
          puzzleId: 'p_maya_vent',
          difficulty: 'medium',
          targetFile: 'img_maya_vent_hallway.jpg',
          manual: true,
        ),
        store: offlineStore,
      ));
      // The puzzle screen owns a 1 Hz countdown and starts its own game logic,
      // so this test is a mount/unmount smoke check: it must build, then
      // dispose its timer without leaving a pending frame.
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TerminalScreen), findsOneWidget);
      expect(find.text('Auto-decrypt · 10 coins'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    testWidgets('hacking tool and tuner lay out at 360x640 and tablet',
        (WidgetTester tester) async {
      // QA pass item 8: the smallest supported phone (360x640) and a tablet
      // width, for both the legacy alignment grid and the Ep2 tuner. The win
      // test below only ever ran at 400x900.
      for (final Size size in <Size>[
        const Size(360, 640),
        const Size(800, 1280),
      ]) {
        await tester.binding.setSurfaceSize(size);

        await tester.pumpWidget(
          _host(
            const TerminalScreen(
              puzzleId: 'ep1_vid_frame_01',
              difficulty: 'easy',
              targetFile: 'vid_abigail_corrupted_01.mp4',
              manual: true,
            ),
            store: offlineStore,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byType(TerminalScreen),
          findsOneWidget,
          reason: 'legacy tool at $size',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'legacy tool overflow at $size',
        );

        await tester.pumpWidget(
          _host(
            const TerminalScreen(
              puzzleId: 'p_maya_vent',
              difficulty: 'medium',
              targetFile: 'img_maya_vent_hallway.jpg',
              manual: true,
            ),
            store: offlineStore,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byType(TerminalScreen),
          findsOneWidget,
          reason: 'tuner at $size',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'tuner overflow at $size',
        );

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        tester.takeException();
      }
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('the decryption puzzle can actually be played to a win',
        (WidgetTester tester) async {
      // The reported bug was that every run ended in "partial fix · packet
      // loss". The cause was not the script. The alignment control was a
      // Material Slider whose track and thumb were both surfaceElevated on a
      // surfaceElevated page — nothing to see, a 2px thing to grab — the
      // tolerance was ±6 out of 100, and the target moved after every success.
      // This test drives the control with real taps and asserts a win.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpWatchingLayout(
        tester,
        _host(
          const TerminalScreen(
            puzzleId: 'ep1_vid_frame_01',
            difficulty: 'easy',
            targetFile: 'vid_abigail_corrupted_01.mp4',
          ),
          store: offlineStore,
        ),
        where: 'mounting',
      );

      expect(find.text('[ EXECUTE ]'), findsOneWidget,
          reason: 'the lock control has to exist to be pressable');
      expect(
        find.textContaining('attempts left'),
        findsOneWidget,
        reason: 'the run has to say how many tries are left',
      );

      // A player who looks at the wave can see where the band is, so the test
      // reads it the same way: put the carrier on the lit window and lock. The
      // band moves after every lock now, so the target is re-read each time.
      // Sweeping blindly would make the outcome depend on where the random band
      // landed, and a test that passes two runs in three is not a test.
      final FlutterExceptionHandlerCapture capture =
          FlutterExceptionHandlerCapture();
      bool won = false;
      capture.start();
      for (int attempt = 0; attempt < 12 && !won; attempt++) {
        final double? target = _carrierTarget(tester);
        if (target == null) break;
        final Rect box = tester.getRect(
          find
              .ancestor(
                of: find.byType(CustomPaint).last,
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        await tester.tapAt(Offset(
          box.left + 16 + (box.width - 32) * (target / 100),
          box.center.dy,
        ));
        await tester.pump();
        debugPrint('PUZZLE attempt $attempt target=$target '
            'readout=${_puzzleReadout(tester)}');
        await tester.tap(find.text('[ EXECUTE ]'));
        await tester.pump(const Duration(milliseconds: 60));
        // The headline reports the level's frame count, so match it loosely.
        won = find
            .textContaining('recovered')
            .evaluate()
            .isNotEmpty;
      }
      await tester.pump(const Duration(milliseconds: 800));
      capture.stop();
      if (capture.failure != null) {
        debugPrint('LAYOUT ERROR mid-play :: ${capture.failure}');
        fail('Error: LAYOUT mid-play (see the LAYOUT ERROR annotation)');
      }

      expect(
        won,
        isTrue,
        reason: 'a player who reads the band and locks must win the puzzle',
      );
      expect(find.text('Back to the conversation'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      tester.takeException();
    });

    testWidgets('system back can leave an already-resolved hacking screen',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            // Same delegate wiring as _host above: without it the tool's
            // strings resolve to their keys (the empty fallback), and the
            // abort action is unfindable by its label.
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.delegates,
            ],
            home: const Scaffold(body: Center(child: Text('phone home'))),
          ),
        ),
      );
      rootNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const TerminalScreen(
            puzzleId: 'back_after_result',
            difficulty: 'easy',
            targetFile: 'clip.mp4',
            manual: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final Finder abortAction = find.text('abort · leave it scrambled');
      expect(abortAction, findsOneWidget,
          reason: 'the unresolved puzzle should expose its abort action');
      // The full puzzle controls can scroll on a phone-sized viewport. Finder
      // text remains in the tree below the fold, but a direct tap would miss.
      await tester.ensureVisible(abortAction);
      await tester.pump();
      await tester.tap(abortAction);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Back to the conversation'), findsOneWidget,
          reason: 'aborting should show the resolved result screen');
      // The abort has already resolved the puzzle into a failure result, so
      // system back should now pop the route instead of trapping the player.
      final bool backHandled = await tester.binding.handlePopRoute();
      expect(backHandled, isTrue,
          reason: 'the navigator should consume the system-back request');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Use bounded pumps: the tool's scanline animation does not settle.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TerminalScreen), findsNothing);
      expect(find.text('phone home'), findsOneWidget);
    });

    testWidgets('winning the puzzle decrypts the attachment and files the frame',
        (WidgetTester tester) async {
      // The reported bug: the win was invisible. The attachment the player had
      // been staring at stayed encrypted, and the vault gained nothing, so the
      // only evidence of winning was a toast that vanished on pop.
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ProviderContainer container = ProviderContainer(
        overrides: [gameStoreProvider.overrideWithValue(offlineStore)],
      );
      addTearDown(container.dispose);
      final GameStateNotifier game = container.read(gameStateProvider.notifier);

      // An encrypted video in a DM, the way the script delivers it.
      game.onMessage(
        const ChatMessage(
          scriptMessageId: 'm084',
          threadId: 'dm_abigail',
          senderId: 'abigail',
          messageType: MessageType.video,
          bodyText: '',
          sequenceOrder: 1,
          mediaFile: 'vid_abigail_corrupted_01.mp4',
          mediaCaption: '[ENCRYPTED / SIGNAL INTERFERENCE - 00:04]',
          isEncrypted: true,
          inGameTimestamp: '07:42 AM',
        ),
      );
      expect(
        game.messagesFor('dm_abigail').first.needsDecryption,
        isTrue,
      );

      // The tool resolves it the way the screen does.
      final Completer<String> completer = Completer<String>();
      game.setPuzzleRequestForTest(
        HackingRequest(
          puzzleId: 'ep1_vid_frame_01',
          difficulty: 'easy',
          targetFile: 'vid_abigail_corrupted_01.mp4',
          completer: completer,
        ),
      );
      game.resolvePuzzle('success');
      expect(completer.isCompleted, isTrue);

      // Let the resolver's post-answer drive run: it is scheduled, and with no
      // interpreter behind it, it only clears state.
      await tester.pump(const Duration(milliseconds: 200));

      final GameScreenState after = container.read(gameStateProvider);
      final List<ChatMessage> thread = game.messagesFor('dm_abigail');
      debugPrint('PUZZLE after-win messages=${thread.length} '
          'files=${thread.map((ChatMessage m) => m.mediaFile).toList()} '
          'encrypted=${thread.map((ChatMessage m) => m.isEncrypted).toList()} '
          'decrypted=${thread.map((ChatMessage m) => m.isDecrypted).toList()} '
          'evidence=${after.evidence.map((EvidenceItem e) => e.evidenceId).toList()} '
          'assets=${after.evidence.map((EvidenceItem e) => e.imageAsset).toList()}');
      final ChatMessage decrypted = thread.first;
      final EvidenceItem filed = after.evidence
          .firstWhere((EvidenceItem e) => e.imageAsset == 'img_hack1_decrypted_frame.jpg');
      // Collected into locals first: if a setter re-notifies the container
      // between two `expect`s, the second assertion never runs and the failure
      // is reported as a bare "tests failed" with no reason.
      final bool stillEncrypted = decrypted.needsDecryption;
      final int caseNumber = filed.caseNumber;
      expect(
        stillEncrypted,
        isFalse,
        reason: 'the file has to stop rendering as encrypted after a win',
      );
      expect(
        caseNumber,
        greaterThan(0),
        reason: 'a filed exhibit needs a case number',
      );
    });

    testWidgets('evidence vault renders the case board', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.pumpWidget(_host(const EvidenceVaultScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(EvidenceVaultScreen), findsOneWidget);
      // The secure-locker rebuild: mono breadcrumb, dynamic lead count and
      // native tabs. The count is matched loosely: this suite shares one
      // Isar across tests, so earlier playthroughs may already have filed
      // exhibits here. The empty states themselves are proven by the
      // review-casefile-* captures in the store pipeline.
      expect(find.text('B.H. HOLDINGS · CASE FILE · SECTOR FOUR'), findsOneWidget);
      expect(find.text('Case File'), findsOneWidget);
      expect(find.textContaining('active lead'), findsOneWidget);
      expect(find.text('The Board'), findsOneWidget);
      expect(find.text('Multimedia Files'), findsOneWidget);
      // Switching tabs works and, with the pack locked, offers the unlock.
      await tester.tap(find.text('Multimedia Files'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('unlock the pack'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('waiting hub renders relay banner and status cards',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(const EpisodeWaitingScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      // Drain straight away: the first exception still carries the offending
      // widget's own message, while a later takeException() only reports that
      // several were collected.
      _drainLayout(tester, 'at 400dp');

      expect(find.byType(EpisodeWaitingScreen), findsOneWidget);
      // The relay notice and the action index are the point of the screen; both
      // must survive layout at phone width, in the same written voice the
      // dossiers use.
      expect(find.text(EpisodeWaitConfig.relayBanner), findsOneWidget);
      expect(find.text('Where everyone is'), findsOneWidget);
      // The index runs past the first screenful. What matters is that the
      // page lays out to its
      // last line, so drag it to the foot and check the end — asserting on
      // mid-page headings means scrolling each one into view, and scrolling
      // past a heading takes it out of the tree before it can be asserted.
      for (int i = 0; i < 10; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -320));
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(
        find.textContaining('NO TIDE BACK'),
        findsOneWidget,
        reason: 'the index did not lay out to its last line at 400dp',
      );
      _drainLayout(tester, 'after scrolling to the foot');

      // And the whole page must lay out at the narrowest phone, not just the
      // first screenful: the index itself is the risky part.
      await tester.binding.setSurfaceSize(const Size(320, 640));
      await tester.pump();
      _drainLayout(tester, 'at 320dp');
      // Dragging a fixed distance is deterministic where
      // scrollUntilVisible has to guess which of the page's scrollables it is
      // driving — the status carousel inside the list is one of them.
      // Drag to the very foot of the index: the studio line is the last thing
      // on the page, so reaching it means everything above it laid out.
      for (int i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -320));
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(
        find.textContaining('NO TIDE BACK'),
        findsOneWidget,
        reason: 'the index did not lay out to its last line at 320dp',
      );
      _drainLayout(tester, 'while scrolling the index');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      tester.takeException();
    });

    testWidgets('message bubble lays out each message type', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      await tester.pumpWidget(_host(
        store: offlineStore,
        Scaffold(
        backgroundColor: AppColors.bgVoid,
        body: ListView(
          children: <Widget>[
            MessageBubble(
              message: ChatMessage(
                scriptMessageId: 'm1',
                threadId: 'group_island',
                senderId: 'abigail',
                messageType: MessageType.text,
                bodyText: 'Do not go back to the pier.',
                sequenceOrder: 1,
              ),
              isGroup: true,
            ),
            MessageBubble(
              message: ChatMessage(
                scriptMessageId: 'm2',
                threadId: 'group_island',
                senderId: 'player',
                messageType: MessageType.playerReply,
                bodyText: 'I am not going anywhere.',
                sequenceOrder: 2,
              ),
              isGroup: true,
            ),
            MessageBubble(
              message: ChatMessage(
                scriptMessageId: 'mm_p1_f2_img',
                threadId: 'dm_abigail',
                senderId: 'abigail',
                messageType: MessageType.image,
                bodyText: '',
                sequenceOrder: 3,
                mediaFile: 'img_abigail_exif_pack.jpg',
                mediaCaption: 'Boat photo — Maya at the back, holding her bag',
              ),
              isGroup: false,
            ),
          ],
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byType(MessageBubble), findsNWidgets(3));
      expect(find.text('Boat photo — Maya at the back, holding her bag'), findsOneWidget);
      final Image sampleImage = tester.widget<Image>(
        find.descendant(
          of: find.byType(MessageBubble).last,
          matching: find.byType(Image),
        ).first,
      );
      expect(sampleImage.image, isA<AssetImage>());
      expect(
        (sampleImage.image as AssetImage).assetName,
        'assets/images/evidence/img_abigail_exif_pack.jpg',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('assets', () {
    test('every file in pubspec assets exists on disk', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      final List<String> missing = <String>[];
      int checked = 0;

      for (final RegExpMatch match
          in RegExp(r'^\s*-\s+(assets/[^\s#]+)', multiLine: true).allMatches(pubspec)) {
        final String entry = match.group(1)!;
        checked++;
        if (entry.endsWith('/')) {
          final Directory dir = Directory(entry);
          expect(dir.existsSync(), isTrue, reason: '$entry is missing');
          expect(dir.listSync(recursive: true).whereType<File>().toList(), isNotEmpty,
              reason: '$entry is empty');
          continue;
        }
        if (!File(entry).existsSync()) missing.add(entry);
      }

      expect(checked, greaterThan(10), reason: 'pubspec asset scan found too few entries');
      expect(missing, isEmpty, reason: 'missing assets: $missing');
    });

    test('every declared font file exists on disk', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      final List<String> fonts = RegExp(r'asset:\s+(assets/fonts/[^\s#]+)')
          .allMatches(pubspec)
          .map((RegExpMatch m) => m.group(1)!)
          .toList();
      expect(fonts.length, greaterThanOrEqualTo(8));
      for (final String font in fonts) {
        expect(File(font).existsSync(), isTrue, reason: '$font is missing');
      }
    });

    testWidgets('the profile About block mirrors the shared interests',
        (WidgetTester tester) async {
      // Interests are written by Customize through interestsProvider; the
      // Profile's About card watches the same notifier, so a save is visible
      // here in the same frame — no reload, no second read of prefs.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const PlayerProfileScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No interests added yet.'), findsOneWidget);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(PlayerProfileScreen)),
        listen: false,
      );
      await container.read(interestsProvider.notifier).save(
            movies: 'Heat',
            music: 'Kate Bush',
            love: 'Night drives',
          );
      await tester.pump();
      expect(find.text('MOVIES'), findsOneWidget);
      expect(find.text('Heat'), findsOneWidget);
      expect(find.text('MUSIC'), findsOneWidget);
      expect(find.text('Kate Bush'), findsOneWidget);
      expect(find.text('LIKES'), findsOneWidget);
      expect(find.text('Night drives'), findsOneWidget);
      expect(find.text('No interests added yet.'), findsNothing);

      // Clearing every field hides the rows and brings the muted line back.
      await container
          .read(interestsProvider.notifier)
          .save(movies: '', music: '', love: '');
      await tester.pump();
      expect(find.text('No interests added yet.'), findsOneWidget);
      expect(find.text('MOVIES'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the player profile renders and every dossier opens',
        (WidgetTester tester) async {
      // Tall: a dossier is status bar, X row, header band, trust bar and
      // every field. A lazy ListView never builds what is below the fold,
      // and an unbuilt widget is not an absent one.
      await tester.binding.setSurfaceSize(const Size(400, 4200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(const PlayerProfileScreen(), store: offlineStore));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PlayerProfileScreen), findsOneWidget);
      // The page is a written sheet now: name, pronouns, the Customize
      // button, the exported-clue shelf, and the account reference.
      // Colour and frame editing moved to the Customize sub-screen
      // (round 14) — asserting their absence keeps them from drifting
      // back inline. Episode 2 deleted the Notes section from this page —
      // notes are their own app now (spec §4). The cast list moved into the
      // chats, so there is deliberately no cast section here any more.
      expect(find.text('Notes'), findsNothing);
      expect(find.text('Your colour'), findsNothing);
      expect(find.text('Portrait frame'), findsNothing);
      expect(find.text('Customize'), findsOneWidget);
      expect(find.text('Saved to Device'), findsOneWidget);
      // Round 13: coins/multimedia moved to the Store app, sound/playback/
      // account to Settings — the modal is identity only.
      expect(find.textContaining('Multimedia included'), findsNothing);
      expect(find.textContaining('Multimedia locked'), findsNothing);
      expect(find.text('Key and text sounds'), findsNothing);
      expect(find.text('Sign out'), findsNothing);
      // The account line is the real reference: `Account ID · XXXX-XXXX`
      // from the signed-in uid, never the Google address.
      expect(find.textContaining('Account ID ·'), findsOneWidget);
      expect(find.textContaining('vault'), findsNothing);
      expect(find.text('THE PEOPLE IN THIS STORY'), findsNothing);
      expect(tester.takeException(), isNull);

      // The Customize button opens the designer sub-screen (round 14) and
      // the back chevron returns. Popped explicitly: a pushed route
      // survives the pumpWidget root swap below (MaterialApp updates in
      // place), which would bury every dossier under Customize.
      await tester.tap(find.text('Customize'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CustomizeScreen), findsOneWidget);
      expect(find.text('Chat Bubble Color'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PlayerProfileScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Every dossier still opens — round 15 (corrected): in the Player
      // Profile's field form. The bio's first paragraph lives in the
      // Summary field box (it was deliberately unprinted before), and the
      // tagline is no longer on the page at all.
      for (final CastMember member in <CastMember>[
        ...CastDirectory.island,
        ...CastDirectory.home,
      ]) {
        await tester.pumpWidget(
          _host(CharacterProfileScreen(characterId: member.id), store: offlineStore),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text(member.name), findsWidgets,
            reason: '${member.id} dossier did not render its name');
        expect(find.text(member.tagline), findsNothing,
            reason: '${member.id} dossier printed its tagline again');
        expect(find.text('Summary'), findsWidgets,
            reason: '${member.id} dossier lost its Summary card');
        // The trust bar is the hero element: Beatrice ships at trust 6 in a
        // fresh run, reading "Steady" beside the gradient.
        if (member.id == 'beatrice') {
          expect(find.text('Trust'), findsOneWidget,
              reason: 'beatrice dossier lost its trust bar');
          expect(find.text('Steady'), findsOneWidget,
              reason: 'beatrice dossier lost its trust word');
        }
        final String firstLine = member.bio.split(RegExp(r'\n+')).first.trim();
        expect(find.text(firstLine), findsWidgets,
            reason: '${member.id} dossier lost its summary bio');
        // No em dashes anywhere in the profile text (round 15 follow-up):
        // every string the dossier can print for this person is checked.
        for (final String text in <String>[
          member.bio,
          member.tagline,
          member.relation,
          member.lastSeen,
          member.wristband,
          member.secretPrompt,
          member.secretRevealed,
          if (member.voice != null) member.voice!,
          for (final CastField field in member.fields) ...<String>[
            field.label,
            field.value,
          ],
        ]) {
          expect(text.contains('—'), isFalse,
              reason: '${member.id} profile text carries an em dash: $text');
        }
        for (final String label in <String>[
          'STATUS',
          'CONNECTION',
          'LAST SEEN',
        ]) {
          expect(find.text(label), findsWidgets,
              reason: '${member.id} dossier lost the $label data point');
        }
        expect(tester.takeException(), isNull,
            reason: '${member.id} dossier overflowed');
      }
    });

    testWidgets('the customize screen holds colour, frame designer and interests',
        (WidgetTester tester) async {
      // Round 14: personalization lives here (under Profile), not in
      // Settings. Pumped directly like the Settings/Store tests below.
      // Tall surface: placeholder-font metrics run tall, and a lazy
      // ListView only builds the viewport + cache — the third interests
      // field sits past 1200.
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const CustomizeScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CustomizeScreen), findsOneWidget);
      expect(find.text('Chat Bubble Color'), findsOneWidget);
      expect(
        find.text('drives your message bubbles and system accents.'),
        findsOneWidget,
      );
      expect(find.text('Avatar Frame'), findsOneWidget);
      expect(find.text('Your Interests'), findsOneWidget);
      expect(find.text('Favorite movies'), findsOneWidget);
      expect(find.text('Favorite music'), findsOneWidget);
      expect(find.text('One thing you love'), findsOneWidget);
      expect(find.text('e.g., Blade Runner, Alien...'), findsOneWidget);
      expect(find.text('e.g., Synthwave, 80s pop...'), findsOneWidget);
      expect(find.text('e.g., Black coffee, rainy days...'), findsOneWidget);

      // The designer sliders write through to the device prefs state.
      final BuildContext context =
          tester.element(find.byType(CustomizeScreen));
      final ProviderContainer container =
          ProviderScope.containerOf(context, listen: false);
      expect(container.read(phoneOsProvider).frameShape, 0);
      await tester.tap(find.byKey(const ValueKey('frame-shape-slider')));
      await tester.pump();
      expect(container.read(phoneOsProvider).frameShape, greaterThan(0),
          reason: 'tapping the shape track should morph the frame');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the settings app holds sound, playback, wallpaper and account',
        (WidgetTester tester) async {
      // Round 13: device behaviour lives in Settings, not the profile.
      await tester.binding.setSurfaceSize(const Size(400, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const SettingsScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Key and text sounds'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(find.text('Master mute'), findsOneWidget);
      expect(find.text('Message pace'), findsOneWidget);
      expect(find.text('Wallpaper'), findsOneWidget);
      // Signed out in this harness: no account actions to offer.
      expect(find.text('Sign out'), findsNothing);
      expect(find.text('Delete my account'), findsNothing);

      // The pace selector sheet offers 1x/2x/4x/6x and writes the choice.
      await tester.tap(find.text('Message pace'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('4x'), findsOneWidget);
      await tester.tap(find.text('4x'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('4x'), findsOneWidget,
          reason: 'the pace row should show the chosen speed');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the store app shows the balance and the multimedia package',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(const StoreScreen(), store: offlineStore),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(StoreScreen), findsOneWidget);
      expect(find.text('COIN BALANCE'), findsOneWidget);
      expect(find.text('MULTIMEDIA PACKAGE'), findsOneWidget);
      expect(find.text('COIN PACKS'), findsOneWidget);
      expect(find.text('Starter Pack'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('script entity markup never reaches a bubble', () {
      // The player saw `【entity-American Horror Story¦canonical_name=…】` raw in
      // a group chat bubble. The scripts were cleaned *and* the interpreter now
      // resolves the markup, so a future export cannot reintroduce it.
      expect(
        NtbMarkup.clean(
          'let me have my 【entity-American Horror Story¦canonical_name=American Horror Story】 fantasy',
        ),
        'let me have my American Horror Story fantasy',
      );
      expect(NtbMarkup.clean('no markup here'), 'no markup here');
      expect(NtbMarkup.clean('【entity-】'), '');
      expect(NtbMarkup.clean('broken 【bracket'), 'broken bracket');
      expect(NtbMarkup.clean('**bold** text'), 'bold text');
    });

    test('the cast directory covers every character the scripts speak as', () {
      // A character with a thread but no dossier gives the player a dead row.
      const List<String> speaking = <String>[
        'abigail', 'beatrice', 'jessica', 'maya', 'kathy', 'kai', 'mom', 'sister',
      ];
      for (final String id in speaking) {
        expect(CastDirectory.byId(id), isNotNull, reason: 'no dossier for $id');
      }
      expect(CastDirectory.byId('nobody'), isNull);
    });

    /// Guards the two things the release process depends on being true.
    test('no version literal is hardcoded in the Dart source', () {
      final RegExp literal = RegExp(r'v\d+\.\d+\.\d+');
      final List<String> offenders = <String>[];
      for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        for (final String line in entity.readAsLinesSync()) {
          if (line.trimLeft().startsWith('//')) continue;
          // The version comes from ./VERSION via --dart-define only.
          if (literal.hasMatch(line)) offenders.add('${entity.path}: ${line.trim()}');
        }
      }
      expect(offenders, isEmpty,
          reason: 'use AppConfig.version, not a literal:\n${offenders.join('\n')}');
    });

    test('the season table drives episode copy', () {
      expect(AppConfig.season, hasLength(AppConfig.totalEpisodes));
      expect(AppConfig.episodeTitle, AppConfig.episode(AppConfig.currentEpisode).label);

      // No screen may hardcode which episode it is showing.
      final RegExp hardcoded = RegExp(r'(EPISODE|Episode)\s+1\b');
      final List<String> offenders = <String>[];
      for (final FileSystemEntity entity in Directory('lib/ui').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        for (final String line in entity.readAsLinesSync()) {
          if (line.trimLeft().startsWith('//')) continue;
          if (hardcoded.hasMatch(line)) offenders.add('${entity.path}: ${line.trim()}');
        }
      }
      expect(offenders, isEmpty,
          reason: 'read the number from AppConfig:\n${offenders.join('\n')}');
    });

    test('scripts referenced by the parser loader exist', () {
      // Read from the same table the parser reads. A hardcoded list here cannot
      // fail when the parser is pointed at a file that is not on disk — which is
      // precisely the mistake that would ship an unopenable episode.
      expect(AppConfig.allScripts, isNotEmpty);
      for (final String path in AppConfig.allScripts) {
        expect(File(path).existsSync(), isTrue, reason: '$path is missing');
      }
    });

    test('the declared episode table matches the scripts on disk', () {
      // Every installed script is declared, and every declared script exists. Both
      // directions matter: an undeclared file is dead content, and a declared file
      // that is absent breaks parsing for the whole season.
      final List<String> onDisk = <String>[
        for (final FileSystemEntity entity
            in Directory('assets/scripts').listSync())
          if (entity is File && entity.path.endsWith('.ntb')) entity.path,
      ]..sort();
      // Locale files are declared in localizedEpisodeScripts (structural
      // twins of the EN canonicals, parity-gated in CI), so they are part
      // of the declared set rather than undeclared dead content.
      final List<String> declared = <String>[
        ...AppConfig.allScripts,
        for (final Map<int, List<String>> byEpisode
            in AppConfig.localizedEpisodeScripts.values)
          for (final List<String> files in byEpisode.values) ...files,
      ]..sort();
      expect(declared, equals(onDisk),
          reason: 'AppConfig.episodeScripts and assets/scripts disagree');
    });
  });
}

/// GameStore with no Firebase app: every cloud call falls back to the local
/// values, which is what the app does on a signed-out device.
/// A run whose `openThread` never settles — the persist tail stalled behind
/// a mirror that is not open yet. Banner and inbox navigation must not wait
/// on it (regression: the tap used to dismiss the card and open nothing).
class _StalledOpenNotifier extends GameStateNotifier {
  @override
  Future<void> openThread(String threadId) async {
    await Completer<void>().future;
  }
}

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

/// Fails with the text of the first queued exception.
///
/// `tester.takeException()` only returns the first of a batch, and the batch
/// itself is summarised as "Multiple exceptions (N) were detected" — which
/// hides which widget actually broke. Draining immediately after a pump keeps
/// the message useful, and CI only surfaces annotations, so the message is the
/// only channel this diagnostic has.
void _drainLayout(WidgetTester tester, String where) {
  final Object? failure = tester.takeException();
  if (failure != null) fail('Error: LAYOUT $where — $failure');
}

/// Pumps a widget while collecting full layout diagnostics.
///
/// `tester.takeException()` returns the framework's short form — "a RenderFlex
/// overflowed by 46 pixels on the right" — which does not say which Row did it,
/// and CI only surfaces annotations, not stack traces. The handler is restored
/// before anything is asserted: leaving it installed trips flutter_test's own
/// `_pendingExceptionDetails` check.
Future<void> _pumpWatchingLayout(
  WidgetTester tester,
  Widget widget, {
  required String where,
}) async {
  final void Function(FlutterErrorDetails)? previous = FlutterError.onError;
  final List<String> found = <String>[];
  FlutterError.onError = (FlutterErrorDetails d) =>
      found.add(d.toString().replaceAll(RegExp(r'\s+'), ' '));
  await tester.pumpWidget(widget);
  await tester.pump(const Duration(milliseconds: 300));
  FlutterError.onError = previous;
  if (found.isNotEmpty) {
    // The workflow turns every `LAYOUT ERROR` line in the test log into a check
    // annotation, which prints it in full; the exception summary in the test
    // result is truncated to its first line.
    for (final String error in found) {
      debugPrint('LAYOUT ERROR $where :: $error');
    }
    fail('Error: LAYOUT $where (see the LAYOUT ERROR annotation)');
  }
}

/// Collects layout diagnostics for a stretch of a test, then hands the handler
/// back. Any error is reported through [failure] on [stop].
class FlutterExceptionHandlerCapture {
  FlutterExceptionHandlerCapture();

  static String? _first;
  static void Function(FlutterErrorDetails)? _previous;

  void start() {
    _first = null;
    _previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails d) {
      _first ??= d.toString().replaceAll(RegExp(r'\s+'), ' ');
    };
  }

  void stop() => FlutterError.onError = _previous;

  String? get failure => _first;
}

/// Reads a field off the waveform painter the puzzle is drawing.
///
/// The painter is private to the screen, so this goes through `dynamic` rather
/// than widening the widget's API for a test.
double? _waveValue(WidgetTester tester, String field) {
  for (final CustomPaint paint in tester.widgetList<CustomPaint>(
    find.byType(CustomPaint),
  )) {
    final Object? painter = paint.painter;
    if (painter == null) continue;
    if (!painter.runtimeType.toString().contains('Waveform')) continue;
    final dynamic wave = painter;
    return (field == 'target' ? wave.target : wave.offset) as double;
  }
  return null;
}

/// Where the hidden band is.
double? _carrierTarget(WidgetTester tester) => _waveValue(tester, 'target');

/// Where the player's carrier is.
double? _carrierOffset(WidgetTester tester) => _waveValue(tester, 'offset');

/// The puzzle's own readout, for diagnosing a test run.
String _puzzleReadout(WidgetTester tester) {
  final StringBuffer out = StringBuffer();
  final Finder counter = find.textContaining('attempts left');
  if (counter.evaluate().isNotEmpty) {
    out.write(tester.widget<Text>(counter.first).data);
  }
  final double? offset = _carrierOffset(tester);
  final double? target = _carrierTarget(tester);
  if (offset != null && target != null) {
    out.write(' carrier=${offset.toStringAsFixed(1)}'
        ' target=${target.toStringAsFixed(1)}');
  }
  return out.toString();
}
