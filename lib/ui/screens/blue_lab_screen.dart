import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/app_providers.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../widgets/phone_dock.dart';
import '../widgets/ntb_status_bar.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/store_modal_sheet.dart';

/// One of Blue's four bottles. Viscosity is the pour feel: thin fluids run,
/// gels stretch (spec §8). Verdant is the gel.
@immutable
class BlueBottle {
  const BlueBottle({
    required this.id,
    required this.glyph,
    required this.color,
    required this.viscosity,
    this.isGel = false,
  });

  final String id;
  final String glyph;
  final Color color;

  /// 0 = water-thin, 1 = gel. Scales pour duration 0.7s → 2.2s.
  final double viscosity;
  final bool isGel;
}

const List<BlueBottle> blueBottles = <BlueBottle>[
  BlueBottle(id: 'azure', glyph: 'AZ', color: Color(0xFF2E7CF6), viscosity: 0.22),
  BlueBottle(id: 'amber', glyph: 'AM', color: Color(0xFFF2A93B), viscosity: 0.45),
  BlueBottle(id: 'verdant', glyph: 'VE', color: Color(0xFF35C759), viscosity: 1.0, isGel: true),
  BlueBottle(id: 'crimson', glyph: 'CR', color: Color(0xFFD92B2B), viscosity: 0.8),
];

BlueBottle bottleById(String id) => blueBottles.firstWhere(
      (BlueBottle b) => b.id == id,
      orElse: () => blueBottles.first,
    );

/// Volume-weighted colour blend (spec: "colors blend dynamically based on
/// volume. No rigid formulas."). Pure, so the mixing feel is testable.
Color blendMix(Map<String, double> volumes) {
  double total = 0;
  double r = 0, g = 0, b = 0;
  volumes.forEach((String id, double v) {
    if (v <= 0) return;
    final Color c = bottleById(id).color;
    r += c.r * 255 * v;
    g += c.g * 255 * v;
    b += c.b * 255 * v;
    total += v;
  });
  if (total <= 0) return Colors.transparent;
  return Color.fromARGB(
    255,
    (r / total).round().clamp(0, 255).toInt(),
    (g / total).round().clamp(0, 255).toInt(),
    (b / total).round().clamp(0, 255).toInt(),
  );
}

/// Stability ruling for a settled mix. `unstable` buzzes; `harmonious`
/// chimes; `hiddenAnomaly` is the undocumented echo (crimson + verdant
/// muddying toward black) — flicker and scrambled state text, never
/// announced. See docs/phone-os-episode2.md.
({bool unstable, bool harmonious, bool hiddenAnomaly}) judgeMix(
  Map<String, double> volumes,
) {
  double total = 0;
  volumes.forEach((String _, double v) => total += v);
  if (total <= 0) {
    return (unstable: false, harmonious: false, hiddenAnomaly: false);
  }
  double share(String id) => (volumes[id] ?? 0) / total;
  final bool unstable =
      (share('crimson') > 0.3 && share('azure') > 0.3) ||
          (share('amber') > 0.4 && share('crimson') > 0.4);
  final bool harmonious = share('verdant') > 0 && share('amber') > 0 && !unstable;
  final bool hiddenAnomaly =
      share('crimson') >= 0.25 && share('verdant') >= 0.25;
  return (
    unstable: unstable,
    harmonious: harmonious,
    hiddenAnomaly: hiddenAnomaly,
  );
}

/// Blue — Maya's chemistry sim (spec §8 + the Blue design document).
///
/// Matte charcoal, 1px silver glassware, monospaced state text, no labels,
/// no instructions, no score. Drag a bottle into the beaker (or tap it) and
/// watch viscosity, blending and settlement. Wrong combinations whisper
/// instead of explaining themselves.
class BlueLabScreen extends ConsumerStatefulWidget {
  const BlueLabScreen({super.key});

  @override
  ConsumerState<BlueLabScreen> createState() => _BlueLabScreenState();
}

class _BlueLabScreenState extends ConsumerState<BlueLabScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  String? _pouringId;
  double _pourProgress = 0;
  Map<String, double> _fromMix = const <String, double>{};
  Map<String, double> _toMix = const <String, double>{};
  bool _anomaly = false;
  String _stateText = 'IDLE';
  Timer? _anomalyTimer;
  bool _reactionPlate = false;
  Timer? _reactionTimer;

  Map<String, double> get _mix {
    if (_pouringId == null) return ref.read(phoneOsProvider).blueMix;
    // Interpolate volumes during the pour (gel stretches: ease with a lag).
    final BlueBottle bottle = bottleById(_pouringId!);
    final double t = bottle.isGel
        ? Curves.easeOut.transform(_pourProgress)
        : Curves.easeIn.transform(_pourProgress);
    return <String, double>{
      for (final String id in <String>{
        ..._fromMix.keys,
        ..._toMix.keys,
      })
        id: ((_fromMix[id] ?? 0) + ((_toMix[id] ?? 0) - (_fromMix[id] ?? 0)) * t)
            .clamp(0.0, 1.0).toDouble(),
    };
  }

  late final AudioService _audio;

  @override
  void initState() {
    super.initState();
    _audio = ref.read(audioServiceProvider);
    if (AudioService.canUsePlatform) {
      unawaited(_audio.playLoop('lab_hum.wav', volume: 0.35));
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _anomalyTimer?.cancel();
    _reactionTimer?.cancel();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    super.dispose();
  }

  Future<void> _pour(String bottleId) async {
    if (_pouringId != null) return;
    final BlueBottle bottle = bottleById(bottleId);
    final Map<String, double> current =
        Map<String, double>.from(ref.read(phoneOsProvider).blueMix);
    final double total = current.values.fold<double>(0, (double a, double b) => a + b);
    const double dose = 0.34;
    final Map<String, double> target = Map<String, double>.from(current);
    target[bottleId] = ((target[bottleId] ?? 0) + dose).clamp(0.0, 1.0).toDouble();
    double targetTotal = target.values.fold<double>(0, (double a, double b) => a + b);
    if (targetTotal > 1) {
      // A full beaker takes no more: scale every share down proportionally.
      final double scale = 1 / targetTotal;
      target.updateAll((String _, double v) => v * scale);
      targetTotal = 1;
    }
    if (targetTotal <= total && (target[bottleId] ?? 0) <= (current[bottleId] ?? 0)) {
      return; // beaker already full of this — nothing pours
    }

    setState(() {
      _pouringId = bottleId;
      _fromMix = current;
      _toMix = target;
      _pourProgress = 0;
      _stateText = 'MIXING';
      _anomaly = false;
    });
    unawaited(ref.read(hapticsServiceProvider).pickup());
    if (AudioService.canUsePlatform) {
      unawaited(_audio.playLoop2('pour.wav', volume: 0.4));
    }

    final Duration duration =
        Duration(milliseconds: (700 + bottle.viscosity * 1500).round());
    final Stopwatch watch = Stopwatch()..start();
    while (watch.elapsed < duration) {
      await Future<void>.delayed(const Duration(milliseconds: 33));
      if (!mounted) return;
      setState(() => _pourProgress =
          (watch.elapsed.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0));
      if (watch.elapsed.inMilliseconds % 132 < 33) {
        unawaited(ref.read(hapticsServiceProvider).checkClick());
      }
    }
    if (!mounted) return;

    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop2());
    }
    final PhoneOsState os = ref.read(phoneOsProvider);
    ref.read(phoneOsProvider.notifier).setBlueMix(target);
    final verdict = judgeMix(target);
    setState(() {
      _pouringId = null;
      _pourProgress = 0;
      _stateText = verdict.unstable ? 'UNSTABLE' : 'STABLE';
    });

    if (AudioService.canUsePlatform) {
      final AudioService audio = ref.read(audioServiceProvider);
      if (verdict.unstable) {
        unawaited(audio.playSfx('hack_fail.mp3'));
      } else if (verdict.harmonious) {
        unawaited(audio.playSfx('hack_success.mp3', volume: 0.55));
      }
    }
    if (verdict.unstable) {
      unawaited(ref.read(hapticsServiceProvider).vibrate('error'));
    } else {
      unawaited(ref.read(hapticsServiceProvider).settleThud());
    }

    if (verdict.hiddenAnomaly) {
      // The echo: half a second of flicker and scrambled state text. Nothing
      // in the UI names it, which is the point (spec §8 hidden texture).
      setState(() => _anomaly = true);
      if (AudioService.canUsePlatform) {
        unawaited(ref.read(audioServiceProvider).playSfx('static_glitch.mp3', volume: 0.5));
      }
      _anomalyTimer?.cancel();
      _anomalyTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _anomaly = false);
      });
    }

    // The single silent notification after extended play (Blue design doc).
    if (!os.blueReactionNotified && os.bluePours + 1 >= 10) {
      ref.read(phoneOsProvider.notifier).markBlueReactionNotified();
      setState(() => _reactionPlate = true);
      _reactionTimer?.cancel();
      _reactionTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _reactionPlate = false);
      });
    }
  }

  void _rinse() {
    if (_pouringId != null) return;
    ref.read(phoneOsProvider.notifier).setBlueMix(const <String, double>{}, countPour: false);
    setState(() => _stateText = 'IDLE');
  }

  String get _displayState {
    if (_anomaly) {
      // Scrambled readout: same length, vowels swapped for digits.
      return _stateText
          .replaceAll('A', '4')
          .replaceAll('E', '3')
          .replaceAll('I', '1')
          .replaceAll('O', '0');
    }
    return _stateText;
  }

  @override
  Widget build(BuildContext context) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final Map<String, double> mix = _pouringId == null
        ? os.blueMix
        : _mix;
    final Color liquid = blendMix(mix);
    final double fill = mix.values.fold<double>(0, (double a, double b) => a + b).clamp(0.0, 1.0);
    final bool mixing = _pouringId != null;

    return Scaffold(
      backgroundColor: AppColors.blueBackground,
      body: Stack(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                _BlueStatusBar(onRinse: _rinse),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _displayState,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 13,
                          letterSpacing: 3,
                          color: _anomaly
                              ? const Color(0xFFFF5A5A)
                              : mixing
                                  ? const Color(0xFF8E8E93)
                                  : _stateText == 'UNSTABLE'
                                      ? const Color(0xFFE5484D)
                                      : const Color(0xFFC9D2D9),
                        ),
                      ),
                      if (_reactionPlate)
                        Text(
                          'Reaction Complete.',
                          style: TextStyle(
                            fontFamily: 'JetBrainsMono',
                            fontSize: 11,
                            letterSpacing: 1.4,
                            color: const Color(0xFF8E8E93).withValues(alpha: 0.85),
                          ),
                        ),
                      Expanded(
                        child: Center(
                          child: DragTarget<String>(
                            onWillAcceptWithDetails: (DragTargetDetails<String> d) =>
                                _pouringId == null,
                            onAcceptWithDetails: (DragTargetDetails<String> d) =>
                                _pour(d.data),
                            builder: (BuildContext context,
                                List<String?> candidates, List<dynamic> rejected) {
                              return AnimatedBuilder(
                                animation: _anim,
                                builder: (BuildContext context, Widget? child) {
                                  return CustomPaint(
                                    size: const Size(210, 270),
                                    painter: _BeakerPainter(
                                      fill: candidates.isNotEmpty
                                          ? (fill + 0.06).clamp(0.0, 1.0).toDouble()
                                          : fill,
                                      color: liquid,
                                      t: _anim.value,
                                      agitation: mixing ? 1.0 : 0.25,
                                      anomaly: _anomaly,
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ),
                      // The pouring stream, when a gel is stretching.
                      SizedBox(
                        height: 26,
                        child: mixing
                            ? _PourStream(
                                bottle: bottleById(_pouringId!),
                                progress: _pourProgress,
                              )
                            : null,
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: <Widget>[
                            for (final BlueBottle bottle in blueBottles)
                              _BottleChip(
                                bottle: bottle,
                                onPour: () => _pour(bottle.id),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_anomaly)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(color: const Color(0x14FF2B2B)),
              ),
            ),
        ],
      ),
      bottomNavigationBar: PhoneDock(
        accent: os.accentColor,
        onHome: () => Navigator.of(context).maybePop(),
        onBack: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// Status chrome for Blue: the full OS status bar (clock, signal, coins —
/// the story still owns the top of the phone), plus the one control Maya's
/// page allows itself: a mono `rinse` word under the bar, small enough to
/// read as part of the bench rather than as a button. No label explains it;
/// rinsing an empty beaker does nothing, which teaches the gesture.
class _BlueStatusBar extends ConsumerWidget {
  const _BlueStatusBar({required this.onRinse});

  final VoidCallback onRinse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        NtbStatusBar(
          game: game,
          coins: economy.coins,
          onStore: () => showStoreModalSheet(context),
          onClose: () {
            unawaited(ref.read(hapticsServiceProvider).closeThud());
            Navigator.of(context).maybePop();
          },
        ),
        Positioned(
          top: 58,
          right: 16,
          child: GestureDetector(
            onTap: onRinse,
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                'rinse',
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 11,
                  letterSpacing: 1.6,
                  color: Color(0xFF636366),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BottleChip extends ConsumerWidget {
  const _BottleChip({required this.bottle, required this.onPour});

  final BlueBottle bottle;
  final VoidCallback onPour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget chip = GestureDetector(
      onTap: onPour,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CustomPaint(
            size: const Size(52, 74),
            painter: _BottlePainter(bottle: bottle),
          ),
          const SizedBox(height: 5),
          Text(
            bottle.glyph,
            style: const TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 10,
              letterSpacing: 1.6,
              color: Color(0xFF8E8E93),
            ),
          ),
        ],
      ),
    );
    return Draggable<String>(
      data: bottle.id,
      feedback: Material(
        color: Colors.transparent,
        child: Transform.rotate(
          angle: -0.18,
          child: CustomPaint(
            size: const Size(52, 74),
            painter: _BottlePainter(bottle: bottle, tiltGlow: true),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: chip),
      onDragStarted: () => unawaited(ref.read(hapticsServiceProvider).pickup()),
      child: chip,
    );
  }
}

class _BottlePainter extends CustomPainter {
  const _BottlePainter({required this.bottle, this.tiltGlow = false});

  final BlueBottle bottle;
  final bool tiltGlow;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Path body = Path()
      ..moveTo(w * 0.38, h * 0.06)
      ..lineTo(w * 0.62, h * 0.06)
      ..lineTo(w * 0.62, h * 0.24)
      ..lineTo(w * 0.80, h * 0.48)
      ..quadraticBezierTo(w * 0.84, h * 0.94, w * 0.62, h * 0.94)
      ..lineTo(w * 0.38, h * 0.94)
      ..quadraticBezierTo(w * 0.16, h * 0.94, w * 0.20, h * 0.48)
      ..lineTo(w * 0.38, h * 0.24)
      ..close();
    // Liquid: gels sit higher and slower-looking (flatter meniscus).
    final Path liquid = Path()
      ..moveTo(w * 0.27, h * (bottle.isGel ? 0.52 : 0.44))
      ..quadraticBezierTo(
        w * 0.5,
        h * (bottle.isGel ? 0.47 : 0.39),
        w * 0.73,
        h * (bottle.isGel ? 0.52 : 0.44),
      )
      ..lineTo(w * 0.78, h * 0.90)
      ..quadraticBezierTo(w * 0.5, h * 0.96, w * 0.22, h * 0.90)
      ..close();
    canvas.drawPath(
      liquid,
      Paint()
        ..color = bottle.color.withValues(alpha: tiltGlow ? 0.95 : 0.85)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = const Color(0xFFC9D2D9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // Cap.
    canvas.drawRect(
      Rect.fromLTWH(w * 0.36, 0, w * 0.28, h * 0.08),
      Paint()..color = const Color(0xFF8E8E93),
    );
  }

  @override
  bool shouldRepaint(_BottlePainter old) =>
      old.bottle.id != bottle.id || old.tiltGlow != tiltGlow;
}

class _BeakerPainter extends CustomPainter {
  const _BeakerPainter({
    required this.fill,
    required this.color,
    required this.t,
    required this.agitation,
    required this.anomaly,
  });

  final double fill;
  final Color color;
  final double t;
  final double agitation;
  final bool anomaly;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    // Glass: simple white vector outline with a soft inner glow when filled.
    final Path glass = Path()
      ..moveTo(w * 0.16, h * 0.06)
      ..lineTo(w * 0.84, h * 0.06)
      ..lineTo(w * 0.76, h * 0.88)
      ..quadraticBezierTo(w * 0.74, h * 0.97, w * 0.58, h * 0.97)
      ..lineTo(w * 0.42, h * 0.97)
      ..quadraticBezierTo(w * 0.26, h * 0.97, w * 0.24, h * 0.88)
      ..close();
    if (fill > 0.004 && color.a > 0) {
      final double liquidTop = h * (0.94 - fill * 0.8);
      final Path liquid = Path()
        ..moveTo(w * 0.24, h * 0.94);
      // Wavy meniscus: calmer when settled, choppy while mixing.
      final int steps = 24;
      for (int i = 0; i <= steps; i++) {
        final double nx = i / steps;
        final double x = w * (0.24 + nx * 0.52);
        final double wave = math.sin(nx * 9 + t * (4 + agitation * 10)) *
            (2 + agitation * 7) *
            (1 - fill * 0.4);
        // Width follows the taper: interpolate glass edges at this height.
        final double yTop = liquidTop + wave;
        liquid.lineTo(x, yTop);
      }
      liquid
        ..lineTo(w * 0.76, h * 0.94)
        ..close();
      // Soft inner glow matching the liquid colour.
      canvas.drawPath(
        liquid,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
      canvas.drawPath(
        liquid,
        Paint()..color = color.withValues(alpha: anomaly ? 0.65 : 0.88),
      );
      // Bubbles: deterministic drift upward, denser while agitated.
      final math.Random rng = math.Random(41);
      final Paint bubblePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      final int bubbleCount = (6 + agitation * 16).round();
      for (int i = 0; i < bubbleCount; i++) {
        final double bx = w * (0.30 + rng.nextDouble() * 0.40);
        final double rise = (rng.nextDouble() + t * (0.15 + agitation * 0.5)) % 1;
        final double by = h * 0.94 - rise * fill * h * 0.78;
        if (by < liquidTop + 6) continue;
        canvas.drawCircle(Offset(bx, by), 1.5 + rng.nextDouble() * 2.6, bubblePaint);
      }
    }
    canvas.drawPath(
      glass,
      Paint()
        ..color = anomaly
            ? const Color(0xFFFF5A5A)
            : const Color(0xFFEDEFF1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    // Measurement ticks (unlabelled, per the design doc: state text only).
    final Paint tick = Paint()
      ..color = const Color(0xFF8E8E93)
      ..strokeWidth = 1;
    for (int i = 0; i < 4; i++) {
      final double y = h * (0.30 + i * 0.16);
      canvas.drawLine(Offset(w * 0.70, y), Offset(w * 0.78, y), tick);
    }
  }

  @override
  bool shouldRepaint(_BeakerPainter old) =>
      old.fill != fill ||
      old.color != color ||
      old.t != t ||
      old.agitation != agitation ||
      old.anomaly != anomaly;
}

class _PourStream extends StatelessWidget {
  const _PourStream({required this.bottle, required this.progress});

  final BlueBottle bottle;
  final double progress;

  @override
  Widget build(BuildContext context) {
    // Thin fluids: a straight stream. Gels: a stretching neck that thins
    // before it drops (viscosity made visible, spec §8).
    final double thickness = bottle.isGel
        ? 3 + 9 * math.sin(progress * math.pi)
        : 5;
    return Center(
      child: Container(
        width: thickness,
        height: 26,
        decoration: BoxDecoration(
          color: bottle.color.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(thickness / 2),
        ),
      ),
    );
  }
}
