import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/i18n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../../services/haptics_service.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';
import '../../providers/game_state_provider.dart';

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

/// A discovered compound (the reaction genome): an exact reagent set, the
/// hue the liquid morphs to — a NEW substance, not a blend of its sources —
/// and the spectacle its synthesis earns. Pure data plus one pure matcher,
/// so the table is unit-testable without pumping the lab.
enum ReactionSpectacle { smokeFog, explosion, humGlow, bloom, gentleRise, flickerMud }

@immutable
class ReactionDef {
  const ReactionDef({
    required this.id,
    required this.name,
    required this.reagents,
    required this.hue,
    required this.spectacle,
  });

  final String id;
  final String name;
  final Set<String> reagents;
  final Color hue;
  final ReactionSpectacle spectacle;
}

const List<ReactionDef> reactionTable = <ReactionDef>[
  ReactionDef(
    id: 'SEQ-01',
    name: 'Teal Hum',
    reagents: <String>{'azure', 'verdant'},
    hue: Color(0xFF17C3B2),
    spectacle: ReactionSpectacle.humGlow,
  ),
  ReactionDef(
    id: 'SEQ-02',
    name: 'Violet Fume',
    reagents: <String>{'azure', 'crimson'},
    hue: Color(0xFF8B5CF6),
    spectacle: ReactionSpectacle.smokeFog,
  ),
  ReactionDef(
    id: 'SEQ-03',
    name: 'Flashpoint',
    reagents: <String>{'amber', 'crimson'},
    hue: Color(0xFFEF4B2A),
    spectacle: ReactionSpectacle.explosion,
  ),
  ReactionDef(
    id: 'SEQ-04',
    name: 'Prism Bloom',
    reagents: <String>{'azure', 'amber', 'verdant'},
    hue: Color(0xFFB4F224),
    spectacle: ReactionSpectacle.bloom,
  ),
  ReactionDef(
    id: 'SEQ-05',
    name: 'Solar Nectar',
    reagents: <String>{'amber', 'verdant'},
    hue: Color(0xFFD8E24B),
    spectacle: ReactionSpectacle.gentleRise,
  ),
  ReactionDef(
    id: 'SEQ-06',
    name: 'Umbral Mud',
    reagents: <String>{'crimson', 'verdant'},
    hue: Color(0xFF463A5E),
    spectacle: ReactionSpectacle.flickerMud,
  ),
  ReactionDef(
    id: 'SEQ-07',
    name: 'Copper Sky',
    reagents: <String>{'azure', 'amber'},
    hue: Color(0xFF2FBF9B),
    spectacle: ReactionSpectacle.gentleRise,
  ),
  ReactionDef(
    id: 'SEQ-08',
    name: 'Grand Synthesis',
    reagents: <String>{'azure', 'amber', 'verdant', 'crimson'},
    hue: Color(0xFFF26DAD),
    spectacle: ReactionSpectacle.bloom,
  ),
];

/// The reaction a settled mix earns, if the reagents present (above a
/// whisper of volume) exactly match a genome entry.
ReactionDef? reactionForMix(Map<String, double> volumes) {
  final Set<String> present = <String>{
    for (final MapEntry<String, double> e in volumes.entries)
      if (e.value > 0.02) e.key,
  };
  if (present.isEmpty) return null;
  for (final ReactionDef def in reactionTable) {
    if (def.reagents.length == present.length &&
        def.reagents.containsAll(present)) {
      return def;
    }
  }
  return null;
}

/// The resting liquid: translucent cool blue (Blue's identity), held in an
/// untouched beaker and tinting every settled blend a whisper toward home.
const Color kRestingBlue = Color(0xFF2F81F7);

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
    with TickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  /// The pour itself (~400ms class, gel-stretched) and the reaction
  /// spectacle clock. Controller-driven, so pours settle deterministically
  /// under fake async — the old Stopwatch loop never advanced there.
  late final AnimationController _pourAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final AnimationController _fx = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  String? _pouringId;
  double _pourProgress = 0;
  Map<String, double> _fromMix = const <String, double>{};
  Map<String, double> _toMix = const <String, double>{};
  bool _anomaly = false;
  String _stateText = 'IDLE';
  Timer? _anomalyTimer;
  bool _reactionPlate = false;
  Timer? _reactionTimer;

  ReactionDef? _spectacle;
  Color? _reactionHue;
  Color? _hueFrom;
  Color _fromColor = kRestingBlue;
  Offset? _arcStart;
  Offset? _arcEnd;
  final GlobalKey _beakerKey = GlobalKey();
  final Map<String, GlobalKey> _bottleKeys = <String, GlobalKey>{
    for (final BlueBottle b in blueBottles) b.id: GlobalKey(),
  };
  Set<String> _discovered = <String>{};
  String? _logLine;
  Timer? _logTimer;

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
    _pourAnim.addListener(() {
      if (mounted) setState(() => _pourProgress = _pourAnim.value);
    });
    _pourAnim.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed) _settlePour();
    });
    _fx.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          _spectacle != null) {
        setState(() {
          _spectacle = null;
          _stateText = 'STABLE';
        });
      }
    });
    unawaited(_loadDiscoveries());
    if (AudioService.canUsePlatform) {
      unawaited(_audio.playLoop('lab_hum.wav', volume: 0.35));
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _pourAnim.dispose();
    _fx.dispose();
    _logTimer?.cancel();
    _anomalyTimer?.cancel();
    _reactionTimer?.cancel();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    super.dispose();
  }

  double get _pourEase {
    final BlueBottle bottle = bottleById(_pouringId!);
    return (bottle.isGel ? Curves.easeOut : Curves.easeIn)
        .transform(_pourProgress);
  }

  void _pour(String bottleId) {
    if (_pouringId != null) return;
    final BlueBottle bottle = bottleById(bottleId);
    final Map<String, double> current =
        Map<String, double>.from(ref.read(phoneOsProvider).blueMix);
    final double total =
        current.values.fold<double>(0, (double a, double b) => a + b);
    const double dose = 0.34;
    final Map<String, double> target = Map<String, double>.from(current);
    target[bottleId] =
        ((target[bottleId] ?? 0) + dose).clamp(0.0, 1.0).toDouble();
    double targetTotal =
        target.values.fold<double>(0, (double a, double b) => a + b);
    if (targetTotal > 1) {
      // A full beaker takes no more: scale every share down proportionally.
      final double scale = 1 / targetTotal;
      target.updateAll((String _, double v) => v * scale);
      targetTotal = 1;
    }
    if (targetTotal <= total &&
        (target[bottleId] ?? 0) <= (current[bottleId] ?? 0)) {
      return; // beaker already full of this — nothing pours
    }

    _measureArc(bottleId);
    // Re-measure after the frame settles: the first attempt can race the
    // layout that follows a state change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pouringId == bottleId) {
        _measureArc(bottleId);
        setState(() {});
      }
    });
    setState(() {
      _pouringId = bottleId;
      _fromMix = current;
      _toMix = target;
      _pourProgress = 0;
      // The tint starts where the liquid IS (a reaction hue, the resting
      // pool, or the current blend) so the pour never flashes a new colour.
      _fromColor = _reactionHue ??
          (total <= 0.001 ? kRestingBlue : blendMix(current));
      _reactionHue = null;
      _hueFrom = null;
      _spectacle = null;
      _stateText = 'MIXING';
      _anomaly = false;
    });
    _fx.stop();
    _fx.value = 0;
    unawaited(ref.read(hapticsServiceProvider).pickup());
    if (AudioService.canUsePlatform) {
      unawaited(_audio.playLoop2('pour.wav', volume: 0.4));
    }
    // ~400ms-class pours, gel-stretched: thin fluids land fast, the gel
    // stretches (0.50s azure → 0.80s verdant).
    _pourAnim.duration =
        Duration(milliseconds: (420 + bottle.viscosity * 380).round());
    _pourAnim.forward(from: 0);
  }

  /// The pour landed: persist the mix, then either trigger the genome
  /// reaction it completed or fall back to the older stability verdicts.
  void _settlePour() {
    if (_pouringId == null || !mounted) return;
    final Map<String, double> target = _toMix;
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop2());
    }
    final PhoneOsState os = ref.read(phoneOsProvider);
    ref.read(phoneOsProvider.notifier).setBlueMix(target);
    final verdict = judgeMix(target);
    final ReactionDef? recipe = reactionForMix(target);
    setState(() {
      _pouringId = null;
      _pourProgress = 0;
    });

    if (recipe != null) {
      _triggerReaction(recipe, blendMix(target));
    } else {
      setState(() => _stateText = verdict.unstable ? 'UNSTABLE' : 'STABLE');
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
      if (verdict.hiddenAnomaly) _flickerAnomaly();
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

  void _flickerAnomaly() {
    // The echo: half a second of flicker and scrambled state text. Nothing
    // in the UI names it, which is the point (spec §8 hidden texture).
    setState(() => _anomaly = true);
    if (AudioService.canUsePlatform) {
      unawaited(
          ref.read(audioServiceProvider).playSfx('static_glitch.mp3', volume: 0.5));
    }
    _anomalyTimer?.cancel();
    _anomalyTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _anomaly = false);
    });
  }

  /// A genome entry matched: morph the liquid to its hue, run its
  /// spectacle, and — the first time — log the discovery in the Field
  /// Notes and persist it. Repeat syntheses still perform; only the
  /// codex entry is earned once. Device-local only: no save flags, no
  /// story, no trust.
  void _triggerReaction(ReactionDef def, Color fromColor) {
    setState(() {
      _spectacle = def;
      _reactionHue = def.hue;
      _hueFrom = fromColor;
      _stateText = 'REACTING';
    });
    _fx.duration = switch (def.spectacle) {
      ReactionSpectacle.explosion => const Duration(milliseconds: 1100),
      ReactionSpectacle.smokeFog => const Duration(milliseconds: 2600),
      ReactionSpectacle.humGlow => const Duration(milliseconds: 2200),
      ReactionSpectacle.bloom => const Duration(milliseconds: 2400),
      ReactionSpectacle.gentleRise => const Duration(milliseconds: 1800),
      ReactionSpectacle.flickerMud => const Duration(milliseconds: 1200),
    };
    _fx.forward(from: 0);

    if (!_discovered.contains(def.id)) {
      unawaited(_recordDiscovery(def.id));
      setState(
        () => _logLine = context.l10n.tf(
          'blue.synthesized_log',
          <String, Object?>{'id': def.id, 'name': def.name},
        ),
      );
      _logTimer?.cancel();
      _logTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _logLine = null);
      });
    }

    final HapticsService haptics = ref.read(hapticsServiceProvider);
    final bool sound = AudioService.canUsePlatform;
    switch (def.spectacle) {
      case ReactionSpectacle.explosion:
        if (sound) {
          unawaited(ref.read(audioServiceProvider).playSfx('hack_fail.mp3'));
        }
        unawaited(haptics.vibrate('error'));
      case ReactionSpectacle.smokeFog:
        if (sound) {
          unawaited(ref.read(audioServiceProvider)
              .playSfx('static_glitch.mp3', volume: 0.5));
        }
        unawaited(haptics.vibrate('short'));
      case ReactionSpectacle.humGlow:
        if (sound) {
          unawaited(ref.read(audioServiceProvider)
              .playSfx('hack_success.mp3', volume: 0.4));
        }
        unawaited(haptics.vibrate('light'));
      case ReactionSpectacle.bloom:
        if (sound) {
          unawaited(ref.read(audioServiceProvider)
              .playSfx('hack_success.mp3', volume: 0.55));
        }
        unawaited(haptics.vibrate('double'));
      case ReactionSpectacle.gentleRise:
        if (sound) {
          unawaited(ref.read(audioServiceProvider)
              .playSfx('hack_success.mp3', volume: 0.35));
        }
        unawaited(haptics.settleThud());
      case ReactionSpectacle.flickerMud:
        _flickerAnomaly();
        unawaited(haptics.vibrate('short'));
    }
  }

  /// Where the arc runs from (the tapped bottle's mouth) and to (the
  /// beaker's mouth), in screen coordinates — the overlay that draws the
  /// stream sits at the body origin, so global == local there.
  void _measureArc(String bottleId) {
    final BuildContext? bottleCtx = _bottleKeys[bottleId]?.currentContext;
    final BuildContext? beakerCtx = _beakerKey.currentContext;
    if (bottleCtx == null || beakerCtx == null) return;
    final RenderObject? bottleRo = bottleCtx.findRenderObject();
    final RenderObject? beakerRo = beakerCtx.findRenderObject();
    if (bottleRo is! RenderBox || beakerRo is! RenderBox) return;
    _arcStart = bottleRo.localToGlobal(Offset(bottleRo.size.width / 2, 2));
    _arcEnd = beakerRo.localToGlobal(
        Offset(beakerRo.size.width / 2, beakerRo.size.height * 0.12));
  }

  static const String _kSynthesizedKey = 'blue.synthesized';

  Future<void> _loadDiscoveries() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_kSynthesizedKey);
      if (!mounted || raw == null) return;
      setState(() => _discovered =
          raw.split(',').where((String s) => s.isNotEmpty).toSet());
    } catch (_) {
      // A bench that forgets is still a bench.
    }
  }

  Future<void> _recordDiscovery(String id) async {
    setState(() => _discovered = <String>{..._discovered, id});
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSynthesizedKey, _discovered.join(','));
    } catch (_) {
      // The discovery lives for this session at least.
    }
  }

  void _rinse() {
    if (_pouringId != null) return;
    ref.read(phoneOsProvider.notifier).setBlueMix(const <String, double>{}, countPour: false);
    _fx.stop();
    _fx.value = 0;
    setState(() {
      _stateText = 'IDLE';
      _reactionHue = null;
      _hueFrom = null;
      _spectacle = null;
      _anomaly = false;
    });
  }

  /// The readout word in the reader's language. The internal state
  /// names stay English constants (the colour logic compares them);
  /// only the display maps through the strings.
  String _stateLabel(BuildContext context) => switch (_stateText) {
        'MIXING' => context.tr('blue.state_mixing'),
        'REACTING' => context.tr('blue.state_reacting'),
        'UNSTABLE' => context.tr('blue.state_unstable'),
        'STABLE' => context.tr('blue.state_stable'),
        _ => context.tr('blue.state_idle'),
      };

  String _displayStateFor(BuildContext context) {
    final String label = _stateLabel(context);
    if (_anomaly) {
      // Scrambled readout: same length, vowels swapped for digits.
      return label
          .replaceAll('A', '4')
          .replaceAll('E', '3')
          .replaceAll('I', '1')
          .replaceAll('O', '0');
    }
    return label;
  }

  @override
  Widget build(BuildContext context) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final Map<String, double> mix = _pouringId == null
        ? os.blueMix
        : _mix;
    final Color blended = blendMix(mix);
    final double fill = mix.values.fold<double>(0, (double a, double b) => a + b).clamp(0.0, 1.0);
    final bool mixing = _pouringId != null;
    // An untouched beaker holds the resting blue pool; a settled blend
    // keeps a whisper of it so it never reads dead.
    final bool resting = fill <= 0.001 && _reactionHue == null && !mixing;
    // A fresh pour into an empty beaker keeps the resting pool as its
    // base instead of showing a dry glass until the dose lands.
    final double fromFill = _fromMix.values
        .fold<double>(0, (double a, double b) => a + b);
    final double shelfFill = resting
        ? 0.22
        : (mixing && fromFill <= 0.001)
            ? (0.22 + fill).clamp(0.0, 1.0).toDouble()
            : fill;

    return Scaffold(
      backgroundColor: AppColors.blueBackground,
      body: Stack(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: AnimatedBuilder(
              animation: _fx,
              builder: (BuildContext context, Widget? child) {
                // Explosion shake: hard kick decaying over the burst.
                final double p = _fx.value;
                final bool boom =
                    _spectacle?.spectacle == ReactionSpectacle.explosion;
                final double amp = boom ? (1 - p) * (1 - p) * 10 : 0;
                return Transform.translate(
                  offset: Offset(
                      math.sin(p * 46) * amp, math.cos(p * 39) * amp * 0.7),
                  child: child,
                );
              },
              child: Column(
              children: <Widget>[
                _BlueStatusBar(onRinse: _rinse),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _displayStateFor(context),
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
                          context.tr('blue.reaction_complete'),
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
                            key: _beakerKey,
                            onWillAcceptWithDetails: (DragTargetDetails<String> d) =>
                                _pouringId == null,
                            onAcceptWithDetails: (DragTargetDetails<String> d) =>
                                _pour(d.data),
                            builder: (BuildContext context,
                                List<String?> candidates, List<dynamic> rejected) {
                              return Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  AnimatedBuilder(
                                    animation: Listenable.merge(
                                        <Listenable>[_anim, _fx]),
                                    builder:
                                        (BuildContext context, Widget? child) {
                                      // Liquid colour, resolved per frame
                                      // so the reaction morph and the pour
                                      // tint animate with their clocks: a
                                      // reacting hue wins, mid-pour tints
                                      // from where it was, rest is the
                                      // blue pool, settled blends keep a
                                      // whisper of blue.
                                      final Color liquid;
                                      final double liquidAlpha;
                                      if (_spectacle != null &&
                                          _reactionHue != null) {
                                        final double mp = math.min(
                                            1.0, _fx.value * 2.4);
                                        liquid = Color.lerp(
                                            _hueFrom ?? blended,
                                            _reactionHue!,
                                            Curves.easeInOut.transform(mp))!;
                                        liquidAlpha = 0.9;
                                      } else if (_reactionHue != null) {
                                        liquid = _reactionHue!;
                                        liquidAlpha = 0.9;
                                      } else if (mixing) {
                                        liquid = Color.lerp(_fromColor,
                                            blended, _pourEase)!;
                                        liquidAlpha = 0.88;
                                      } else if (resting) {
                                        liquid = kRestingBlue;
                                        liquidAlpha = 0.55;
                                      } else {
                                        liquid = Color.lerp(
                                            blended, kRestingBlue, 0.10)!;
                                        liquidAlpha = 0.88;
                                      }
                                      return CustomPaint(
                                        size: const Size(190, 244),
                                        painter: _BeakerPainter(
                                          fill: candidates.isNotEmpty
                                              ? (shelfFill + 0.06)
                                                  .clamp(0.0, 1.0)
                                                  .toDouble()
                                              : shelfFill,
                                          color: liquid,
                                          alpha: liquidAlpha,
                                          t: _anim.value,
                                          agitation: mixing ||
                                                  _spectacle != null
                                              ? (_spectacle?.spectacle ==
                                                      ReactionSpectacle
                                                          .explosion
                                                  ? 1.5
                                                  : 1.0)
                                              : 0.25,
                                          anomaly: _anomaly,
                                        ),
                                      );
                                    },
                                  ),
                                  if (_spectacle != null)
                                    IgnorePointer(
                                      child: AnimatedBuilder(
                                        animation: _fx,
                                        builder:
                                            (BuildContext context, Widget? child) {
                                          return CustomPaint(
                                            size: const Size(280, 340),
                                            painter: _ReactionPainter(
                                              kind: _spectacle!.spectacle,
                                              progress: _fx.value,
                                              hue: _spectacle!.hue,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      _CodexPanel(
                        discovered: _discovered,
                        logLine: _logLine,
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 22, 36),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: <Widget>[
                            for (final BlueBottle bottle in blueBottles)
                              _BottleChip(
                                key: _bottleKeys[bottle.id],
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
          ),
          if (_anomaly)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(color: const Color(0x14FF2B2B)),
              ),
            ),
          if (_spectacle?.spectacle == ReactionSpectacle.explosion)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _fx,
                  builder: (BuildContext context, Widget? child) {
                    final double p = _fx.value;
                    if (p >= 0.35) return const SizedBox.shrink();
                    return Container(
                      color: const Color(0xFFFF2B2B).withValues(
                        alpha: (0.35 - p) / 0.35 * 0.32,
                      ),
                    );
                  },
                ),
              ),
            ),
          if (_pouringId != null && _arcStart != null && _arcEnd != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _PourArcPainter(
                    start: _arcStart!,
                    end: _arcEnd!,
                    progress: _pourProgress,
                    color: bottleById(_pouringId!).color,
                    isGel: bottleById(_pouringId!).isGel,
                  ),
                ),
              ),
            ),
          // The native gesture bar replaces the old frosted dock
          // (spec §1, revised): accent pill tap = Home, invisible
          // left-edge strip = back. Blue has no EdgeSwipeBack — the
          // bench owns the left edge — so the strip takes drags too.
          Positioned.fill(
            child: GestureBar(
              onHome: () => Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Status chrome for Blue: the pure OS status bar (clock, signal, battery;
/// spec §1 took the coins out of the phone's top), plus the one control Maya's
/// page allows itself: a mono `rinse` word under the bar, small enough to
/// read as part of the bench rather than as a button. No label explains it;
/// rinsing an empty beaker does nothing, which teaches the gesture.
class _BlueStatusBar extends ConsumerWidget {
  const _BlueStatusBar({required this.onRinse});

  final VoidCallback onRinse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GameScreenState game = ref.watch(gameStateProvider);
    // Sized to contain the rinse word: a Stack sizes to its non-
    // positioned children (the 44px status bar), so the rinse at
    // top:58 would paint outside the bounds (Clip.none) yet never
    // receive a tap — hit testing stops at the Stack's edge.
    return SizedBox(
      height: 84,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          NtbStatusBar(
            game: game),
        Positioned(
          top: 58,
          right: 16,
          child: GestureDetector(
            onTap: onRinse,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                context.tr('blue.rinse'),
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
      ),
    );
  }
}

class _BottleChip extends ConsumerWidget {
  const _BottleChip({super.key, required this.bottle, required this.onPour});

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
    required this.alpha,
    required this.t,
    required this.agitation,
    required this.anomaly,
  });

  final double fill;
  final Color color;
  final double alpha;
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
        Paint()..color = color.withValues(alpha: anomaly ? 0.65 : alpha),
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
      old.alpha != alpha ||
      old.t != t ||
      old.agitation != agitation ||
      old.anomaly != anomaly;
}

/// The pour itself: a coloured stream arcing from the tapped bottle's
/// mouth into the beaker. The head races out along the curve, droplets
/// trail it, gels pour wider and stretch thinner, and a splash ring
/// lands where the stream meets the liquid.
class _PourArcPainter extends CustomPainter {
  const _PourArcPainter({
    required this.start,
    required this.end,
    required this.progress,
    required this.color,
    required this.isGel,
  });

  final Offset start;
  final Offset end;
  final double progress;
  final Color color;
  final bool isGel;

  Offset _quad(Offset a, Offset c, Offset b, double t) {
    final double u = 1 - t;
    return Offset(
      u * u * a.dx + 2 * u * t * c.dx + t * t * b.dx,
      u * u * a.dy + 2 * u * t * c.dy + t * t * b.dy,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double p = progress.clamp(0.0, 1.0);
    if (p <= 0.001) return;
    // Bow the stream outward, away from the beaker's centre line: a
    // near-straight control point reads as a stick, not a pour.
    final double bow = (start.dx <= end.dx ? -1.0 : 1.0) *
        (72 + (end.dx - start.dx).abs() * 0.10);
    final Offset control = Offset(
      start.dx + (end.dx - start.dx) * 0.25 + bow,
      start.dy + (end.dy - start.dy) * 0.45,
    );
    final double head =
        Curves.easeOutCubic.transform((p * 1.45).clamp(0.0, 1.0));
    final Path path = Path()..moveTo(start.dx, start.dy);
    const int steps = 24;
    final int upto = (steps * head).round().clamp(0, steps);
    for (int i = 1; i <= upto; i++) {
      final Offset pt = _quad(start, control, end, i / steps);
      path.lineTo(pt.dx, pt.dy);
    }
    final double swell =
        math.sin(math.pi * (p * 1.15).clamp(0.0, 1.0));
    final double width = isGel ? 3 + 4 * swell : 2 + 2.2 * swell;
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width * 2.4,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
    final Paint drop = Paint()..color = color.withValues(alpha: 0.9);
    for (int i = 0; i < 3; i++) {
      final double t = head - i * 0.13;
      if (t <= 0.02) continue;
      canvas.drawCircle(_quad(start, control, end, t), 3.4 - i * 0.8, drop);
    }
    if (p > 0.8) {
      final double a = ((p - 0.8) / 0.2).clamp(0.0, 1.0);
      canvas.drawOval(
        Rect.fromCenter(
          center: end,
          width: 26 * a + 8,
          height: 6 + 4 * a,
        ),
        Paint()..color = color.withValues(alpha: 0.5 * (1 - a)),
      );
    }
  }

  @override
  bool shouldRepaint(_PourArcPainter old) =>
      old.start != start ||
      old.end != end ||
      old.progress != progress ||
      old.color != color ||
      old.isGel != isGel;
}

/// A reaction's spectacle, drawn over the beaker mouth: smoke and fogged
/// glass, an explosion burst, expanding hum rings, a particle bloom, a
/// gentle rise of sparks, or the mud's dark wisps. Particles are seeded
/// per kind, so the show is deterministic frame to frame.
class _ReactionPainter extends CustomPainter {
  const _ReactionPainter({
    required this.kind,
    required this.progress,
    required this.hue,
  });

  final ReactionSpectacle kind;
  final double progress;
  final Color hue;

  @override
  void paint(Canvas canvas, Size size) {
    final double p = progress.clamp(0.0, 1.0);
    if (p <= 0.001 || p >= 1.0) return;
    final Offset origin = Offset(size.width / 2, size.height * 0.27);
    final math.Random rng = math.Random(9100 + kind.index * 131);
    switch (kind) {
      case ReactionSpectacle.smokeFog:
        final double fog =
            math.sin(math.pi * math.min(1.0, p * 1.25));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(size.width * 0.18, size.height * 0.16,
                size.width * 0.64, size.height * 0.72),
            const Radius.circular(18),
          ),
          Paint()
            ..color = Colors.white.withValues(alpha: fog * 0.30)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
        );
        for (int i = 0; i < 9; i++) {
          final double life = (p * 1.5 - i * 0.11) % 1.0;
          final Offset c =
              origin + Offset(math.sin(i * 2.4) * 20, -life * 130);
          canvas.drawCircle(
            c,
            7 + life * 24,
            Paint()
              ..color =
                  const Color(0xFFB9C0C7).withValues(alpha: (1 - life) * 0.30)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
        }
      case ReactionSpectacle.explosion:
        final double ease = 1 - math.pow(1 - p, 3).toDouble();
        canvas.drawCircle(
          origin,
          16 + ease * 54,
          Paint()
            ..color =
                const Color(0xFFFFD9B0).withValues(alpha: (1 - p) * 0.85)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        );
        for (int i = 0; i < 38; i++) {
          final double ang = rng.nextDouble() * math.pi * 2;
          final double dist = ease * (46 + rng.nextDouble() * 96);
          final Offset c = origin +
              Offset(math.cos(ang) * dist, math.sin(ang) * dist * 0.82);
          canvas.drawCircle(
            c,
            1.2 + rng.nextDouble() * 2.6,
            Paint()
              ..color = (i % 3 == 0
                      ? const Color(0xFFFFE08A)
                      : hue)
                  .withValues(alpha: (1 - p) * 0.95),
          );
        }
      case ReactionSpectacle.humGlow:
        for (int i = 0; i < 3; i++) {
          final double r = ((p * 1.6 + i * 0.33) % 1.0) * 150;
          canvas.drawCircle(
            origin,
            r,
            Paint()
              ..color = hue.withValues(alpha: (1 - r / 150) * 0.45)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }
        canvas.drawCircle(
          origin,
          34,
          Paint()
            ..color = hue.withValues(alpha: 0.30 + 0.12 * math.sin(p * 22))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
        );
      case ReactionSpectacle.bloom:
        canvas.drawCircle(
          origin,
          46,
          Paint()
            ..color = hue.withValues(alpha: (1 - p) * 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
        );
        final HSVColor base = HSVColor.fromColor(hue);
        for (int i = 0; i < 44; i++) {
          final double ang =
              -math.pi / 2 + (rng.nextDouble() - 0.5) * 2.2;
          final double dist =
              (1 - math.pow(1 - p, 2).toDouble()) *
                  (36 + rng.nextDouble() * 130);
          final Offset c = origin +
              Offset(math.cos(ang) * dist, math.sin(ang) * dist);
          final HSVColor hsv =
              base.withHue((base.hue + i * 24) % 360);
          canvas.drawCircle(
            c,
            1.4 + rng.nextDouble() * 2.8,
            Paint()
              ..color = hsv.toColor().withValues(alpha: (1 - p * 0.75) * 0.95),
          );
        }
      case ReactionSpectacle.gentleRise:
        for (int i = 0; i < 14; i++) {
          final double life = (p * 1.3 - i * 0.09) % 1.0;
          final Offset c = origin +
              Offset(math.sin(i * 1.7 + life * 5) * 26, -life * 110);
          canvas.drawCircle(
            c,
            1.6 + life * 2,
            Paint()..color = hue.withValues(alpha: (1 - life) * 0.8),
          );
        }
      case ReactionSpectacle.flickerMud:
        for (int i = 0; i < 5; i++) {
          final double life = (p * 1.6 - i * 0.19) % 1.0;
          final Offset c =
              origin + Offset(math.cos(i * 2.1) * 16, -life * 80);
          canvas.drawCircle(
            c,
            5 + life * 14,
            Paint()
              ..color =
                  const Color(0xFF4A4458).withValues(alpha: (1 - life) * 0.35)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
          );
        }
    }
  }

  @override
  bool shouldRepaint(_ReactionPainter old) =>
      old.kind != kind || old.progress != progress || old.hue != hue;
}

/// The Field Notes codex: every compound in the genome, discovered or
/// still ???. Monospaced lab-readout chrome; the counter never leaves
/// the header, and a fresh synthesis logs itself on the line beneath it.
class _CodexPanel extends StatelessWidget {
  const _CodexPanel({required this.discovered, required this.logLine});

  final Set<String> discovered;
  final String? logLine;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 22),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1218),
        border: Border.all(color: const Color(0xFF22303C)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                context.tr('blue.field_notes'),
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 11,
                  letterSpacing: 2.4,
                  color: Color(0xFF8E9BA6),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.tf(
                    'blue.synthesized_count',
                    <String, Object?>{
                      'n': discovered.length,
                      'total': reactionTable.length,
                    },
                  ),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 11,
                    color: Color(0xFFC9D2D9),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 16,
            child: logLine == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      logLine!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 11,
                        color: Color(0xFF7CF29C),
                      ),
                    ),
                  ),
          ),
          for (final ReactionDef def in reactionTable)
            SizedBox(
              height: 17,
              child: Row(
                children: <Widget>[
                  if (discovered.contains(def.id)) ...<Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: def.hue,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    discovered.contains(def.id)
                        ? '${def.id} · ${def.name}'
                        : context.tr('blue.unknown_compound'),
                    style: TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 11,
                      color: discovered.contains(def.id)
                          ? const Color(0xFFC9D2D9)
                          : const Color(0xFF5A6068),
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
