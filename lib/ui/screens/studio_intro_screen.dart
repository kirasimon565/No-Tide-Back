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
/// Pure black, logo fade-in with a 1.0 → 1.03 slow zoom, held for ~1.5s while
/// Firebase, the local mirror and the episode scripts finish loading, then a
/// 0.8s fade directly into the auth screen. Tap anywhere after one second to
/// fast-forward.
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
    final BootState boot =
        ref.watch(bootControllerProvider).value ?? const BootState();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_allowSkip) _finish();
      },
      child: ColoredBox(
        color: AppColors.bootBlack,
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

            // Disclaimer + boot readout share one fade. This block used to read
            // `_fadeController.value` directly, which is only sampled when the
            // widget rebuilds — and nothing rebuilt it, so both stayed at
            // opacity 0 and never appeared. AnimatedBuilder is what makes the
            // fade real.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _fadeController,
                builder: (BuildContext context, Widget? _) {
                  final double t = _fadeController.value.clamp(0.0, 1.0);
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 10),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 30),
                        child: Column(
                          children: <Widget>[
                            Text(
                              'A WORK OF FICTION',
                              textAlign: TextAlign.center,
                              style: AppTypography.labelDim.copyWith(
                                fontSize: 8,
                                letterSpacing: 3.2,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'All characters, organisations, locations and events in '
                              'this game are fictional. Any resemblance to real '
                              'people, companies or events is coincidental.',
                              textAlign: TextAlign.center,
                              style: AppTypography.bodySmall.copyWith(
                                fontSize: 10.5,
                                height: 1.55,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 22),
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 10,
                                  height: 1,
                                  color: AppColors.accentTide,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    boot.status
                                        .replaceFirst('> ', '')
                                        .toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.labelDim.copyWith(
                                      fontSize: 8,
                                    ),
                                  ),
                                ),
                                if (_allowSkip)
                                  Text(
                                    'TAP TO SKIP',
                                    style: AppTypography.labelDim.copyWith(
                                      fontSize: 7,
                                      letterSpacing: 2.6,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // The footer the brief asked for: the three dots on
                            // the left, the studio and build version on the
                            // right. Full width, so neither can drift off.
                            Row(
                              children: <Widget>[
                                const TypingDots(
                                  color: AppColors.accentTide,
                                  size: 4.5,
                                  gap: 5,
                                ),
                                const Spacer(),
                                Text(
                                  '${AppConfig.studioName.toUpperCase()}  ·  '
                                  'v${AppConfig.version}',
                                  style: AppTypography.labelDim.copyWith(
                                    fontSize: 8,
                                    letterSpacing: 1.8,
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
