import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_localizations.dart';
import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import 'episode_waiting_screen.dart';
import 'phone_home_screen.dart';
import 'player_setup_screen.dart';

/// Screen 1 — the cinematic title screen the player lands on every time the
/// app opens, between the studio intro and the phone boot-up.
///
/// This is the *only* front door: there is no separate hub. From here the
/// player either starts a new run (→ device registration), continues the run in
/// progress, or opens the phone.
///
/// Layout, top to bottom:
///   • the supplied window artwork full-bleed, title baked into the art
///     itself — no separate wordmark widget, no phone chrome;
///   • the outlined primary button lower-middle: "Start Game" until the story
///     has actually begun, then "Continue";
///   • the standard white Google button under it, only while signed out;
///   • studio signature bottom-left, animated dots bottom-right.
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
        _note = economy.lastErrorKey != null
            ? context.tr(economy.lastErrorKey!)
            : (economy.lastError ?? context.tr('auth.signin_incomplete'));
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
    // the Google button below is the only way to do it, and the note says why.
    if (!ref.read(economyProvider).isSignedIn) {
      setState(() {
        _noteIsError = true;
        _note = context.tr('auth.connect_first');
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
        _note = context.tr('auth.connect_first');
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
    final save = game.save;
    // "Continue" only once the story has actually begun. Neither a chosen
    // name nor the mere existence of a save proves that:
    // `startNewGame` writes a fresh save parked exactly at its part's opening
    // checkpoint during registration, and `autosaveNow` can persist that same
    // pristine state. The story has begun only when the interpreter's bookmark
    // has moved past the opening checkpoint of the save's current part. Until
    // the parsed program is available the comparison cannot be made, so the
    // button stays on "Start Game" — the safe first-arrival offer.
    final int? partStart = ref
        .watch(ntbProgramProvider)
        .value
        ?.program
        .partStartIndex[save?.partNumber];
    final bool storyBegun = signedIn &&
        !restoringAccount &&
        save != null &&
        partStart != null &&
        save.instructionPointerIndex > partStart;
    final bool primaryBusy = _busy || restoringAccount;

    return Scaffold(
      backgroundColor: Colors.black,
      body: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOut,
        builder: (BuildContext context, double opacity, Widget? child) =>
            Opacity(opacity: opacity, child: child),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // The title is part of the artwork: there is deliberately no
            // wordmark widget on top of it.
            Image.asset(
              AssetCatalog.splashWindow,
              fit: BoxFit.cover,
              errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                  const ColoredBox(color: Colors.black),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  const Spacer(),
                  _PrimaryButton(
                    label: storyBegun
                        ? context.tr('common.continue')
                        : context.tr('common.start_game'),
                    busy: primaryBusy,
                    onPressed: primaryBusy
                        ? null
                        : (storyBegun ? _continue : _startGame),
                  ),
                  // The Google button exists only for players who have never
                  // signed in. Once the uid is known it never appears again.
                  if (!signedIn) ...<Widget>[
                    const SizedBox(height: 24),
                    _GoogleButton(
                      busy: _busy,
                      onPressed: _busy ? null : _signIn,
                    ),
                  ],
                  if (_note != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 0, 32, 0),
                      child: Text(
                        _note!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: _noteIsError
                              ? AppColors.accentCrimson
                              : Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 56),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                    child: Row(
                      children: <Widget>[
                        const Flexible(
                          fit: FlexFit.loose,
                          child: Text(
                            AppConfig.studioName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: Color(0xFF8E8E93),
                            ),
                          ),
                        ),
                        const Spacer(),
                        const _FooterDots(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one hero action: a contained 54px outlined plate with a play glyph
/// and a lid of clean sans-serif — "Start Game" on first arrival, "Continue"
/// once the story has begun. The plate hugs its label (32px of padding a
/// side, capped at 300px wide, never edge-to-edge) so it reads as a button
/// on the art, not a band across it. Pressing it scales briefly to 0.96×
/// with a medium haptic, then the splash's navigation takes over.
class _PrimaryButton extends StatefulWidget {
  const _PrimaryButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _pressed = false;

  void _handleTap() {
    if (widget.onPressed == null || widget.busy) return;
    unawaited(HapticFeedback.mediumImpact());
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onPressed != null && !widget.busy;
    final Color border = const Color(0xFF7DD3FC)
        .withValues(alpha: enabled ? 1 : 0.35);
    final Color ink = Colors.white.withValues(alpha: enabled ? 1 : 0.5);
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: _pressed && enabled ? 0.96 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: 300,
              minHeight: 54,
              maxHeight: 54,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 32),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              border: Border.all(color: border, width: 1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (widget.busy)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(ink),
                      ),
                    )
                  else
                    Icon(Icons.play_arrow_rounded, size: 14, color: ink),
                  const SizedBox(width: 10),
                  // Loose flex: at real font metrics the label simply takes
                  // its width, but the row can never overflow its plate.
                  Flexible(
                    fit: FlexFit.loose,
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The standard white Google sign-in button: 240×48, 8px radius, the "G" on
/// the left. Shown only while signed out — once the account is known, the
/// press of it is never needed again.
class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr('auth.sign_in_google'),
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 240,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Colors.black54),
                    ),
                  )
                else
                  // The Google "G" drawn with four arcs: no bundled brand
                  // asset and no network fetch on the first screen.
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CustomPaint(painter: _GooglePainter()),
                  ),
                const SizedBox(width: 10),
                Flexible(
                  fit: FlexFit.loose,
                  child: Text(
                    context.tr('auth.sign_in_google'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                ),
              ],
            ),
          ),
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

/// The footer's three signature dots: 6px circles, 8px apart, one lit white at
/// a time while the others rest at 40% — a slow pulse travelling left to
/// right, for as long as the title screen is up.
class _FooterDots extends StatefulWidget {
  const _FooterDots();

  @override
  State<_FooterDots> createState() => _FooterDotsState();
}

class _FooterDotsState extends State<_FooterDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Opacity of dot [index]: 1.0 at its peak, 0.4 anywhere a full step away,
  /// easing between as the pulse slides from one dot to the next.
  double _dotAlpha(int index) {
    final double step = _controller.value * 3;
    double distance = (step - index).abs() % 3;
    if (distance > 1.5) distance = 3 - distance;
    final double glow = distance >= 1 ? 0 : 1 - distance;
    return 0.4 + 0.6 * glow;
  }

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < 3; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 8),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: still ? 0.7 : _dotAlpha(i),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
