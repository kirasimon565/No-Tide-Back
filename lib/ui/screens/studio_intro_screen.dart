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
/// The same dark water the story opens on, the logo fading in over it with a
/// 1.0 → 1.03 slow zoom, held for ~1.5s while Firebase, the local mirror and the
/// episode scripts finish loading, then a 0.8s fade straight into the title
/// screen. Tap anywhere after one second to fast-forward.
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
  late final AnimationController _fadeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  late final AnimationController _zoomController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  bool _allowSkip = false;
  bool _outroStarted = false;

  @override
  void initState() {
    super.initState();
    _fadeController.forward();
    _zoomController.forward();
    _playBootAudio();

    Future<void>.delayed(const Duration(seconds: 1), () {
      if (mounted) setState(() => _allowSkip = true);
    });

    _driveSequence();
  }

  void _playBootAudio() {
    final AudioService audio = ref.read(audioServiceProvider);
    // Low sonar/ocean pulse: reuse the ambient dread bed at low volume.
    audio.playMusic('bgm_ambient_dread.mp3', loop: true, volume: 0.25);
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
    await ref.read(audioServiceProvider).stopMusic(fadeOut: 0.8);
    await _fadeController.reverse().orCancel.catchError((Object _) {});
    if (mounted) widget.onFinished();
  }

  @override
  void dispose() {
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
      // The water, barely there. The boot shares the game's page rather than
      // opening on a different black and then cutting to it.
      child: OceanBackdrop(
        intensity: 0.18,
        child: Stack(
          children: <Widget>[
            Center(
              child: AnimatedBuilder(
                animation: Listenable.merge(<Listenable>[_fadeController, _zoomController]),
                builder: (BuildContext context, Widget? child) {
                  final double zoom = 1.0 + 0.03 * Curves.easeOut.transform(_zoomController.value);
                  return Opacity(
                    opacity: _fadeController.value.clamp(0.0, 1.0),
                    child: Transform.scale(scale: zoom, child: child),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: ShaderMask(
                    shaderCallback: (Rect bounds) => RadialGradient(
                      colors: <Color>[
                        Colors.white,
                        Colors.white.withValues(alpha: 0.82),
                        Colors.white.withValues(alpha: 0.25),
                      ],
                      stops: const <double>[0.55, 0.82, 1],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: Image.asset(
                      AssetCatalog.studioLogo,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),

            // The footer rides the same fade as the logo. It used to read
            // `_fadeController.value` directly, which is only sampled when the
            // widget rebuilds — and nothing rebuilt it, so it stayed at opacity
            // 0 and never appeared. AnimatedBuilder is what makes it real.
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
