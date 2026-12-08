import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../services/audio_service.dart';
import '../widgets/common_widgets.dart';

/// Screen 0 — EyesWatching Games boot sequence.
///
/// A pitch-black room and a red eye opening in it. The mark comes up over two
/// seconds from nothing, holds at a slow 1.0 → 1.03 zoom while the boot work
/// finishes, then fades to the title screen.
///
/// This used to sit on `OceanBackdrop`, which tints the whole frame teal at
/// 18% — the opposite of horror. Teal light says hospital corridor; the studio
/// mark is a red eye with a dead forest inside it, and it only works if the
/// blacks around it are real. So the backdrop is #000000 with a faint noise
/// grain (a true-black field on an OLED phone is a dead screen, which is the
/// effect wanted) and a single slow breath of red behind the logo.
///
/// Tap anywhere after one second to fast-forward.
class StudioIntroScreen extends ConsumerStatefulWidget {
  const StudioIntroScreen({
    required this.onFinished,
    this.firebaseReady = true,
    super.key,
  });

  final VoidCallback onFinished;
  final bool firebaseReady;

  @override
  ConsumerState<StudioIntroScreen> createState() => _StudioIntroScreenState();
}

class _StudioIntroScreenState extends ConsumerState<StudioIntroScreen>
    with TickerProviderStateMixin {
  /// The logo's own reveal: two seconds from nothing, which is slow enough to
  /// feel like something emerging rather than a screen switching on.
  late final AnimationController _revealController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  /// Outro only. The footer used to ride this same controller, so making the
  /// logo take longer would have dragged the footer with it; they are separate
  /// now.
  late final AnimationController _fadeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  /// The heartbeat starts just before the eye is visible, so it reads as the
  /// cause of the light rather than a sound effect bolted onto it.
  Timer? _heartbeatTimer;

  late final AnimationController _zoomController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  bool _allowSkip = false;
  bool _outroStarted = false;

  @override
  void initState() {
    super.initState();
    _fadeController.value = 1.0;
    _revealController.forward();
    _zoomController.forward();
    _playBootAudio();

    Future<void>.delayed(const Duration(seconds: 1), () {
      if (mounted) setState(() => _allowSkip = true);
    });

    _driveSequence();
  }

  void _playBootAudio() {
    final AudioService audio = ref.read(audioServiceProvider);
    // Low bed, quieter than before: the room should be almost silent, and the
    // heartbeat should be the thing you notice.
    audio.playMusic('bgm_ambient_dread.mp3', loop: true, volume: 0.18);

    // One beat, 240ms into a two-second reveal - after the first frame, so it
    // lands while the eye is still barely there.
    _heartbeatTimer = Timer(const Duration(milliseconds: 240), () {
      if (_outroStarted) return;
      audio.playSfx('heartbeat_slow.mp3');
    });
  }

  Future<void> _driveSequence() async {
    // Hold the logo while the real boot work happens; never exceed 6s.
    final DateTime start = DateTime.now();
    while (mounted) {
      final BootState boot = ref.read(bootControllerProvider).value ??
          const BootState();
      final int elapsed = DateTime.now().difference(start).inMilliseconds;
      if (boot.isReady && elapsed >= 1500) break;
      if (elapsed >= 6000) break;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await _finish();
  }

  Future<void> _finish() async {
    if (_outroStarted || !mounted) return;
    _outroStarted = true;
    _heartbeatTimer?.cancel();
    await ref.read(audioServiceProvider).stopMusic(fadeOut: 0.8);
    // Both, together: the logo used to sit on this controller, so reversing it
    // alone took the footer away and left the mark up until the screen swapped.
    await Future.wait(<Future<void>>[
      _revealController.reverse().orCancel.catchError((Object _) {}),
      _fadeController.reverse().orCancel.catchError((Object _) {}),
    ]);
    if (mounted) widget.onFinished();
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _revealController.dispose();
    _fadeController.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_allowSkip) _finish();
      },
      // A dark room, not a water shot. #000000, a faint grain to keep the field
      // from looking like a dead panel on OLED, and one slow breath of red
      // behind the mark while it comes up — the eye lighting its own dark.
      child: ColoredBox(
        color: AppColors.bootBlack,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const SlateNoise(opacity: 0.04),
            AnimatedBuilder(
              animation: _revealController,
              builder: (BuildContext context, Widget? child) {
                // The glow arrives after the logo's first moments, not with it,
                // so the reveal is "something in the dark" rather than "a
                // picture appearing on a screen".
                final double t = Curves.easeIn.transform(
                  (_revealController.value * 1.4).clamp(0.0, 1.0),
                );
                return IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        radius: 0.62,
                        colors: <Color>[
                          AppColors.accentCrimson.withValues(alpha: 0.13 * t),
                          Colors.black.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            Center(
              child: AnimatedBuilder(
                animation: Listenable.merge(<Listenable>[_revealController, _zoomController]),
                builder: (BuildContext context, Widget? child) {
                  final double zoom = 1.0 + 0.03 * Curves.easeOut.transform(_zoomController.value);
                  // Opacity comes up first and quickly; the radial mask opens
                  // more slowly behind it. That combination is what makes the
                  // mark read as *emerging* — a flat Opacity ramp on its own
                  // looks like a brightness slider.
                  final double reveal = Curves.easeOutCubic
                      .transform((_revealController.value * 1.25).clamp(0.0, 1.0));
                  final double mask =
                      Curves.easeInOutCubic.transform(_revealController.value);
                  // The visible ellipse opens from a tight centre to the whole
                  // frame, so the eye surfaces out of the dark rather than
                  // sliding in over it.
                  final double radius = 0.22 + 0.78 * mask;
                  return Opacity(
                    opacity: reveal,
                    child: Transform.scale(
                      scale: zoom,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        child: ShaderMask(
                          shaderCallback: (Rect bounds) => RadialGradient(
                            radius: radius,
                            colors: const <Color>[
                              Colors.white,
                              Colors.white,
                              Colors.white,
                            ],
                            stops: <double>[0.0, (radius * 0.82).clamp(0.0, 1.0), 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: Image.asset(
                            AssetCatalog.studioLogo,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // The footer has its own fade, held apart from the logo's two-second
            // reveal so the mark and the studio name do not move as one block.
            // It reads `_fadeController.value` inside an AnimatedBuilder: sampled
            // outside one, the value never changes between rebuilds and the
            // footer stays invisible, which it once did.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _fadeController,
                builder: (BuildContext context, Widget? _) {
                  final double t = _fadeController.value.clamp(0.0, 1.0);
                  // The brief: the intro carries the three dots and the version,
                  // exactly like the splash footer — no disclaimer, no boot
                  // readout, no "reply online" line.
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 10),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 0, 24, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              AppConfig.studioName,
                              style: AppTypography.scriptCaption.copyWith(
                                fontSize: 15,
                                color: Colors.white.withValues(alpha: 0.62),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                const TypingDots(
                                  color: AppColors.accentTide,
                                  size: 4.5,
                                  gap: 5,
                                ),
                                const Spacer(),
                                Text(
                                  'v${AppConfig.version}',
                                  style: AppTypography.scriptCaption.copyWith(
                                    fontSize: 13,
                                    color: Colors.white.withValues(alpha: 0.45),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
