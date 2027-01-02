import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/i18n/app_localizations.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_typography.dart';
import 'providers/app_providers.dart';
import 'services/audio_service.dart';
import 'providers/game_state_provider.dart';
import 'providers/language_provider.dart';
import 'ui/screens/episode_end_screen.dart';
import 'ui/screens/language_picker_screen.dart';
import 'ui/screens/splash_auth_screen.dart';
import 'ui/screens/studio_intro_screen.dart';
import 'ui/widgets/notification_banner.dart';
import 'ui/widgets/ntb_overlay_host.dart';
import 'ui/widgets/phone_navigator.dart';

/// Root widget: studio boot → title screen, with a global observer that swaps to
/// the stinger screen when `@end_scene` resolves.
class NoTideBackApp extends ConsumerWidget {
  const NoTideBackApp({required this.firebaseReady, super.key});

  final bool firebaseReady;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Phase 1: the locale is just another watched provider — changing
    // it in Settings rebuilds the whole tree in the new language,
    // no restart. Strings come from assets/translations/*.json.
    final Locale locale = ref.watch(languageProvider);
    return MaterialApp(
      title: 'No Tide Back',
      debugShowCheckedModeBanner: false,
      theme: buildNoTideBackTheme(),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.delegates,
      ],
      navigatorKey: rootNavigatorKey,
      navigatorObservers: <NavigatorObserver>[ref.watch(phoneRouteObserverProvider)],
      home: EpisodeEndScreenGate(
        child: RootRouter(firebaseReady: firebaseReady),
      ),
      builder: (BuildContext context, Widget? child) {
        // Clamp text scaling so the chat layout never breaks.
        final MediaQueryData media = MediaQuery.of(context);
        // The notification pop-up is wrapped around the *navigator* here, not
        // placed in `home`. Every conversation is an opaque pushed route, so a
        // banner living inside the root route was drawn underneath whichever
        // chat the player had open — which is exactly where a new-message pop-up
        // is needed, and exactly where it never appeared.
        return NotificationBannerHost(
          child: MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.3,
              ),
            ),
            child: DefaultTextStyle(
              style: AppTypography.body,
              // The overlay host sits above the Navigator, not inside
              // `home`: every screen in this app is a pushed route, so
              // inside `home` its chapter gate (assemble/arrival) was
              // buried under the first route anyone pushed. The Ep1→Ep2
              // hand-off parked Episode 2, BEGIN pushed Phone Home over
              // `home`, and the player landed on a wiped inbox with no
              // assemble screen and no way in. Above the Navigator the
              // gate paints over pushed routes, as designed — the same
              // lesson the puzzle push learned.
              child: NtbOverlayHost(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
    );
  }
}

// `rootNavigatorKey` is declared in `ui/widgets/notification_banner.dart` with
// its host: the host sits above the navigator and has to reach it by key.

/// Studio intro → (first launch only) language picker → splash.
///
/// Public only so widget tests can pump the real gate: fresh installs
/// must see the picker, returning players must not.
class RootRouter extends ConsumerStatefulWidget {
  const RootRouter({required this.firebaseReady, super.key});

  final bool firebaseReady;

  @override
  ConsumerState<RootRouter> createState() => _RootRouterState();
}

class _RootRouterState extends ConsumerState<RootRouter>
    with WidgetsBindingObserver {
  bool _introFinished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Commit the run when the app goes to the background.
  ///
  /// Android gives no reliable callback before a process is killed, so
  /// `paused` is the last guaranteed moment: without this a player who closed
  /// the game mid-scene had nothing written for that scene, and CONTINUE
  /// replayed from the previous forced checkpoint.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onResumed();
      return;
    }
    if (state != AppLifecycleState.paused &&
        state != AppLifecycleState.inactive) {
      return;
    }
    // `ref` is safe here: the widget is alive, this is not a dispose path.
    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    // Freeze story time with the shade/screen: no bubbles land and no
    // typing indicators run while the player is away (setChatPaused).
    notifier.setChatPaused(true);
    unawaited(notifier.persistNow());
    // Silence before the process is frozen. Android does not stop an
    // `audioplayers` player when the app leaves the foreground, so without this
    // the typing bed kept humming under whatever the player switched to.
    if (AudioService.canUsePlatform) {
      unawaited(ref.read(audioServiceProvider).handleLifecycle(true));
    }
  }

  /// Back in front: the music bed returns, a sound effect does not, and the
  /// typing bed restarts only when the script is typing again.
  void _onResumed() {
    // Story time resumes first: queued lines deliver behind the
    // NEW MESSAGES divider and typing indicators pick back up.
    ref.read(gameStateProvider.notifier).setChatPaused(false);
    if (!AudioService.canUsePlatform) return;
    unawaited(ref.read(audioServiceProvider).handleLifecycle(false));
  }

  @override
  Widget build(BuildContext context) {
    if (!_introFinished) {
      return StudioIntroScreen(
        firebaseReady: widget.firebaseReady,
        onFinished: () => setState(() => _introFinished = true),
      );
    }
    // First launch only: no saved language preference yet. The picker
    // writes the preference (and marks it chosen) before this rebuilds,
    // so the splash mounts under a MaterialApp already speaking the
    // chosen language. While the preference read is still in flight,
    // hold on the boot black rather than flashing the splash in the
    // device default and being wrong a frame later.
    final bool? chosen = ref.watch(languagePreferenceProvider);
    if (chosen == null) {
      return const ColoredBox(color: AppColors.bootBlack);
    }
    if (!chosen) {
      return const LanguagePickerScreen();
    }
    return const SplashAuthScreen();
  }
}

ThemeData buildNoTideBackTheme() {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accentTide,
    brightness: Brightness.dark,
  ).copyWith(
    primary: AppColors.accentTide,
    onPrimary: AppColors.slateHeader,
    secondary: AppColors.accentTide,
    surface: AppColors.surfaceCard,
    onSurface: AppColors.textPrimary,
    error: AppColors.accentCrimson,
  );

  // Flat, square, hairline. One accent. No ripples, no elevation, no rounded
  // "app card" language — the UI is a terminal, not a dashboard.
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bgVoid,
    canvasColor: AppColors.bgVoid,
    fontFamily: AppTypography.inter,
    textTheme: AppTypography.textTheme(),
    dividerColor: AppColors.divider,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: _FadeThroughBuilder(),
        TargetPlatform.iOS: _FadeThroughBuilder(),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bgVoid,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: AppTypography.label,
      iconTheme: IconThemeData(color: AppColors.textSecondary),
    ),
    iconTheme: const IconThemeData(color: AppColors.textSecondary),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surfacePhone,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: AppColors.divider, width: 0.8),
      ),
      titleTextStyle: AppTypography.label,
      contentTextStyle: AppTypography.bodySmall,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.surfaceCard,
      contentTextStyle: AppTypography.systemBanner,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: AppColors.divider, width: 0.8),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.accentTide,
      selectionColor: Color(0x3300ACC1),
      selectionHandleColor: AppColors.accentTide,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.accentTide,
      linearTrackColor: AppColors.divider,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceCard.withValues(alpha: 0.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      hintStyle: AppTypography.body.copyWith(color: AppColors.textMuted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3),
        borderSide: const BorderSide(color: AppColors.divider, width: 0.8),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3),
        borderSide: const BorderSide(color: AppColors.divider, width: 0.8),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(3),
        borderSide: const BorderSide(color: AppColors.accentTide, width: 1),
      ),
    ),
  );
}

/// Hard cut between screens — an OS, not a slideshow.
class _FadeThroughBuilder extends PageTransitionsBuilder {
  const _FadeThroughBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;
}
