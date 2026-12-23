import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import 'episode_waiting_screen.dart';
import 'phone_home_screen.dart';
import 'player_setup_screen.dart';

/// Screen 1 — the title screen the player lands on every time the app opens.
///
/// This is the *only* front door: there is no separate hub. From here the
/// player either starts a new run (→ device registration), continues the run in
/// progress, or opens the phone.
///
/// Layout, top to bottom:
///   • `bg_title_screen.png` full-bleed behind everything;
///   • the wordmark, centred (the art already carries `HORROR STORY`, so it is
///     not printed a second time underneath);
///   • one hero line of writing — "start the story", or "continue" once a run
///     exists — with an arrow after it and a rule under it;
///   • the Google line, once, under it (medium, not a hero), with a lock so the
///     reason for asking is visible;
///   • studio name bottom-left, animated dots bottom-right.
class SplashAuthScreen extends ConsumerStatefulWidget {
  const SplashAuthScreen({super.key});

  @override
  ConsumerState<SplashAuthScreen> createState() => _SplashAuthScreenState();
}

class _SplashAuthScreenState extends ConsumerState<SplashAuthScreen> {
  bool _busy = false;
  String? _note;
  bool _noteIsError = false;

  /// True once the bed has been handed over to another screen. Without it the
  /// title theme would restart on the way back (or worse, play over a scene
  /// bed) because this route stays underneath the phone.
  bool _handedOff = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _playTitleTheme());
  }

  // No dispose override on purpose: `ref` must not be used while a
  // ConsumerState is being disposed, and stopping the bed there is also wrong —
  // the service is owned by the provider and outlives this route. Every exit
  // path already stops the music through `_leaveTitleScreen`.

  /// Looped, low in the mix: it is atmosphere under the title, not the
  /// subject. A missing asset is handled inside the service, so the title
  /// screen is simply silent until the file exists.
  void _playTitleTheme() {
    if (!mounted) return;
    ref.read(audioServiceProvider).playMusicAsset(
          AssetCatalog.titleTheme,
          loop: true,
          volume: 0.32,
        );
  }

  /// Restores the title state after a pushed screen pops back.
  ///
  /// Pushing does not dispose this route, so `initState` never runs again and
  /// the bed would otherwise stay stopped for the life of the app.
  void _resumeTitleScreen() {
    if (!mounted) return;
    setState(() => _busy = false);
    _handedOff = false;
    _playTitleTheme();
  }

  /// Called before any navigation away from the title screen.
  Future<void> _leaveTitleScreen() async {
    if (_handedOff) return;
    _handedOff = true;
    await ref.read(audioServiceProvider).stopMusic(fadeOut: 1.2);
  }

  /// True when this account has never registered a character on any device.
  ///
  /// Decided from the *restored* state, not from the Google profile: the cloud
  /// profile is pulled during sign-in, so a returning player already has their
  /// chosen name here and a brand-new account only has the `'Player'` sentinel.
  /// In paid-economy builds, a balance or entitlement can also identify a known
  /// account; the current free mode must not treat its universal entitlement as
  /// a substitute for registering the player's name.
  bool _needsRegistration() {
    if (ref.read(gameStateProvider).profile.hasChosenName) return false;
    final PlayerEconomyState economy = ref.read(economyProvider);
    if (StoreSkus.paidEconomyEnabled &&
        (economy.multimediaUnlocked || economy.coins > 0)) {
      return false;
    }
    return true;
  }

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    await ref.read(economyProvider.notifier).signIn();
    if (!mounted) return;
    final PlayerEconomyState economy = ref.read(economyProvider);
    if (!economy.isSignedIn) {
      setState(() {
        _busy = false;
        _noteIsError = true;
        _note = economy.lastError ?? 'Sign-in did not complete. Try again.';
      });
      return;
    }

    // The account is authenticated and its cloud state has been pulled.
    // A brand-new account registers a character; a returning one goes straight
    // into the run they left.
    if (_needsRegistration()) {
      await _leaveTitleScreen();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _noteIsError = false;
        _note = null;
      });
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const PlayerSetupScreen(),
        ),
      );
      if (!mounted) return;
      _resumeTitleScreen();
      return;
    }

    setState(() {
      _busy = false;
      _noteIsError = false;
      _note = null;
    });
  }

  Future<void> _startGame() async {
    if (_busy) return;
    // Purchases, saves and the balance all key off the Firebase uid, so a run
    // started signed-out can never be recovered. Sign-in is required to start;
    // the banner below is the only way to do it, and it says why.
    if (!ref.read(economyProvider).isSignedIn) {
      setState(() {
        _noteIsError = true;
        _note = 'Connect your Google account first — after that you are never '
            'asked on this screen again.';
      });
      return;
    }
    await _leaveTitleScreen();
    if (!mounted) return;
    setState(() => _busy = true);
    // Registration is the splash's own next step, but only for an account that
    // has no character yet. A returning player whose cloud save has not arrived
    // must not be asked to name themselves again — their history already uses
    // the name they chose.
    if (!_needsRegistration() && ref.read(gameStateProvider).save != null) {
      await ref.read(gameStateProvider.notifier).resume();
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(settings: const RouteSettings(name: 'phone'), builder: (BuildContext _) => const PhoneHomeScreen()),
      );
      if (!mounted) return;
      _resumeTitleScreen();
      return;
    }
    // The name and pronouns captured here are the ones the scripts interpolate.
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (BuildContext _) => const PlayerSetupScreen()),
    );
    _resumeTitleScreen();
  }

  Future<void> _continue() async {
    if (_busy) return;
    if (!ref.read(economyProvider).isSignedIn) {
      setState(() {
        _noteIsError = true;
        _note = 'Connect your Google account first — after that you are never '
            'asked on this screen again.';
      });
      return;
    }
    await _leaveTitleScreen();
    if (!mounted) return;
    setState(() => _busy = true);
    // Ask first whether a chapter arrived while the player was away. The gate it
    // raises sits above every route (see `NtbOverlayHost`), which is deliberate: a
    // hand-off parks the run until the chapter screen has handed it back, so the
    // screen cannot be something this particular route forgets to show.
    await ref.read(gameStateProvider.notifier).noteEpisodeArrival(
          ref.read(gameStateProvider).save,
        );
    if (!mounted) return;
    // Let the reader's bookmark decide: the interpreter resumes at its saved
    // checkpoint rather than replaying the episode. A run that has finished its
    // shipped episodes resumes into the waiting relay instead, which is the only
    // screen that offers REPLAY.
    await ref.read(gameStateProvider.notifier).resume();
    if (!mounted) return;
    setState(() => _busy = false);

    // **Ask the game what it just did.** A save standing on an `@end_scene` with the
    // next episode installed is handed off to that episode by `resume()`, and it
    // lands the player on the new chapter's first line. Deciding from the save's
    // `episodeNumber` and the cleared achievement — what this used to do — sent that
    // player to the waiting screen instead, where the only way back into the story
    // was REPLAY: the hand-off ran and nobody saw it. The relay is for a live
    // ending, and for the end of the installed season.
    final GameScreenState after = ref.read(gameStateProvider);
    final bool atLiveEnding = after.ending != null;
    final bool atEndOfSeason = AppConfig.isEndOfInstalledSeason(
      episodeNumber: after.save?.episodeNumber,
      episodeComplete: after.save?.variables['episode_complete'] == true,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'phone'),
        builder: (BuildContext _) =>
            atLiveEnding || atEndOfSeason
                ? const EpisodeWaitingScreen()
                : const PhoneHomeScreen(),
      ),
    );
    _resumeTitleScreen();
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final GameScreenState game = ref.watch(gameStateProvider);
    final bool signedIn = economy.isSignedIn;
    final bool restoringAccount = signedIn && economy.isLoading;
    // GameState is hydrated synchronously from device storage. Until the
    // authenticated UID has selected its own namespace, do not treat that
    // pre-restore snapshot as this account's save.
    // A local mirror can still contain the last signed-in account after
    // sign-out or process restart. It is not a resumable session without Auth.
    final bool hasRun = signedIn && !restoringAccount && game.save != null;
    final double width = MediaQuery.of(context).size.width;
    // The wordmark is 2:1; clamp so it never crowds the plate on a short phone.
    final double logoWidth = (width * 0.78).clamp(200.0, 420.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(
            AssetCatalog.titleBackground,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                const ColoredBox(color: AppColors.bgVoid),
          ),
          // Darken the top and bottom only: the photo stays readable, the text
          // stays legible.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Colors.black.withValues(alpha: 0.72),
                  Colors.black.withValues(alpha: 0.18),
                  Colors.black.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.92),
                ],
                stops: const <double>[0, 0.32, 0.7, 1],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                const Spacer(flex: 3),
                Image.asset(
                  AssetCatalog.titleLogo,
                  width: logoWidth,
                  fit: BoxFit.contain,
                  errorBuilder: (BuildContext c, Object e, StackTrace? s) => Text(
                    AppConfig.appName,
                    style: AppTypography.wordmark.copyWith(fontSize: 34),
                  ),
                ),
                // No tagline row here: the wordmark asset already carries
                // "HORROR STORY" under the title, and printing it again read as
                // two different subtitles.
                const Spacer(flex: 4),
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 0, 30, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // Where in the story this is — the one piece of context
                      // the old plate never gave.
                      Text(
                        hasRun
                            ? 'the story so far is saved'
                            : 'a story told through your phone',
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 15,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _StartLine(
                        // A signed-in account that already has a character is
                        // returning, not new: the line resumes rather than
                        // offering registration again.
                        label: restoringAccount
                            ? 'restoring your relay...'
                            : hasRun || (signedIn && !_needsRegistration())
                                ? 'continue'
                                : 'start the story',
                        busy: _busy || restoringAccount,
                        // `_startGame` handles both remaining cases: it resumes
                        // for a returning account and opens registration for a
                        // new one. Never enter a game before account activation.
                        onPressed: _busy || restoringAccount
                            ? null
                            : (hasRun ? _continue : _startGame),
                      ),
                      // The login line is only for players who have never
                      // signed in. Once the uid is known it never appears again.
                      if (!signedIn) ...<Widget>[
                        const SizedBox(height: 14),
                        _GoogleLine(
                          busy: _busy,
                          onPressed: _busy ? null : _signIn,
                        ),
                      ],
                      if (_note != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _note!,
                          style: AppTypography.scriptBody.copyWith(
                            fontSize: 16,
                            height: 1.4,
                            color: _noteIsError
                                ? AppColors.accentCrimson
                                : Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Spacer(flex: 2),
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 0, 24, 18),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          AppConfig.studioName,
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 14,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                      const TypingDots(color: Colors.white54, size: 3, gap: 4),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one hero action: a line of writing with an arrow after it and a rule
/// under it, rather than a boxed plate.
///
/// A title screen is the cover of the thing; a bordered button with lettering
/// tracked out to 3.4px was the only place in the app that read as software.
class _StartLine extends StatelessWidget {
  const _StartLine({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !busy;
    final Color ink = Colors.white.withValues(alpha: enabled ? 1 : 0.42);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 34,
                      height: 1.05,
                      color: ink,
                    ),
                  ),
                ),
                if (busy)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 12),
                    child: SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.4,
                        valueColor: AlwaysStoppedAnimation<Color>(ink),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4, left: 12),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 22,
                      color: ink,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              height: 1,
              color: Colors.white.withValues(alpha: enabled ? 0.45 : 0.16),
            ),
          ],
        ),
      ),
    );
  }
}

/// Medium, not hero: the Google line exists to be found once, not to compete
/// with the story line above it.
class _GoogleLine extends StatelessWidget {
  const _GoogleLine({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !busy;
    return GestureDetector(
      onTap: onPressed,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            // The Google "G" drawn with four arcs: no bundled brand asset and
            // no network fetch on the first screen.
            SizedBox(
              width: 18,
              height: 18,
              child: CustomPaint(painter: _GooglePainter()),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'connect with google',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 17,
                  color: Colors.white.withValues(alpha: enabled ? 0.9 : 0.4),
                ),
              ),
            ),
            // Why it is being asked for, without a paragraph of copy.
            const SizedBox(width: 8),
            Icon(
              Icons.lock_outline_rounded,
              size: 12,
              color: Colors.white.withValues(alpha: 0.35),
            ),
          ],
        ),
      ),
    );
  }
}

class _GooglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.width * 0.34;
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.22
      ..strokeCap = StrokeCap.butt;

    const List<Color> colors = <Color>[
      Color(0xFF4285F4), // blue
      Color(0xFF34A853), // green
      Color(0xFFFBBC05), // yellow
      Color(0xFFEA4335), // red
    ];
    for (int i = 0; i < 4; i++) {
      stroke.color = colors[i];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -1.9 + i * 1.57,
        1.42,
        false,
        stroke,
      );
    }
    // The blue bar of the G.
    final Paint bar = Paint()..color = colors[0];
    canvas.drawRect(
      Rect.fromLTWH(
        center.dx,
        center.dy - size.height * 0.11,
        size.width * 0.44,
        size.height * 0.22,
      ),
      bar,
    );
  }

  @override
  bool shouldRepaint(_GooglePainter oldDelegate) => false;
}
