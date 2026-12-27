import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, SystemSound, SystemSoundType;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';

/// These styles deliberately omit fontFamily: the screen root wraps
/// everything in a DefaultTextStyle carrying the app's prose face
/// (see build), and inline styles inherit the family from it. Naming
/// the family on each style instead made the capture harness fall
/// back (placeholder boxes / fallback-underlined glyphs), and
/// inheriting from the app theme's built-in default style alone
/// rendered the placeholder font in captures — the explicit wrapper
/// is the construction that resolves real faces everywhere.

/// DEAD RECKONING — Kai's boat minigame, treated as a phone app (the OS
/// catalogue entry lives in `phone_home_screen.dart`, behind
/// `AppConfig.deadReckoningEnabled`).
///
/// A chart, a boat, and a far light. Drag on the chart to set a heading;
/// the boat sails its course, the tide vectors push it sideways and fog
/// banks slow it down. Rocks turn the run back. Reaching the light logs
/// the wake — every completed crossing's wake line is persisted and
/// redrawn faintly on later runs, so the chart book fills up over time.
///
/// Deliberately walled off from the story: no flags, no saves, no
/// providers beyond the ticker. Everything it writes lives under its own
/// `ntb.dead_reckoning.*` SharedPreferences namespace, and removing the
/// app (the feature flag) cannot strand any story state.
class DeadReckoningScreen extends ConsumerStatefulWidget {
  const DeadReckoningScreen({super.key});

  @override
  ConsumerState<DeadReckoningScreen> createState() =>
      _DeadReckoningScreenState();
}

/// Where every crossing begins (the south cove) and ends (the far light),
/// in chart-normalized coordinates: x east, y south, both 0..1.
const Offset _kStart = Offset(0.08, 0.86);
const Offset _kGoal = Offset(0.90, 0.14);

const Color _amber = Color(0xFFF0A92E);
const Color _paper = Color(0xFFE8EEF2);
const Color _muted = Color(0xFF9DB4C0);

enum _Phase { idle, sailing, aground, complete }

/// Top-level modes: the menu first, the crossing ("Set Sail") inside it.
enum _DrMode { menu, sail, fishing, chart, settings }

enum _FishPhase { waiting, dipped, reeling }

/// Fishing catch table: item key -> localized name key.
const Map<String, String> _kFishNameKeys = <String, String>{
  'boot': 'dr.fish_boot',
  'key': 'dr.fish_key',
  'fish': 'dr.fish_small',
  'shiny': 'dr.fish_shiny',
};

/// Tackle-box dot colours per catch.
const Map<String, Color> _kFishDots = <String, Color>{
  'boot': Color(0xFF8A6D4B),
  'key': Color(0xFFC7A33B),
  'fish': Color(0xFF7FB4C7),
  'shiny': Color(0xFFFFE9B0),
};

class _FogBank {
  const _FogBank(this.center, this.radius);
  final Offset center;
  final double radius;
}

class _Rock {
  const _Rock(this.center, this.radius);
  final Offset center;
  final double radius;
}

/// One crossing's water: fog, rocks and the day's tide. Generated from a
/// fixed seed per crossing index, so a crossing is the same water every
/// time it is attempted — and the test can sail the straight line.
class _Crossing {
  const _Crossing({
    required this.fogs,
    required this.rocks,
    required this.tideAngle,
    required this.tideStrength,
  });

  final List<_FogBank> fogs;
  final List<_Rock> rocks;
  final double tideAngle;
  final double tideStrength;

  Offset get tideVector =>
      Offset(math.cos(tideAngle), math.sin(tideAngle)) * tideStrength;
}

class _DeadReckoningScreenState extends ConsumerState<DeadReckoningScreen>
    with SingleTickerProviderStateMixin {
  static const String _kCrossings = 'ntb.dead_reckoning.crossings.v1';
  static const String _kWakes = 'ntb.dead_reckoning.wakes.v1';
  static const String _kFish = 'ntb.dead_reckoning.fishing.v1';
  static const String _kSound = 'ntb.dead_reckoning.sound.v1';
  static const String _kHaptics = 'ntb.dead_reckoning.haptics.v1';
  static const int _kReelTaps = 5;

  /// Chart widths per second at full sail (fog banks apply their factor).
  static const double _kBoatSpeed = 0.10;
  static const double _kFogFactor = 0.45;
  static const double _kTurnRate = 2.2; // radians per second
  static const int _kMaxStoredWakes = 5;

  late final AnimationController _ticker = AnimationController(
    vsync: this,
    duration: const Duration(days: 1),
  );
  Duration _lastTick = Duration.zero;

  _DrMode _mode = _DrMode.menu;
  bool _soundOn = true;
  bool _hapticsOn = true;

  _FishPhase _fishPhase = _FishPhase.waiting;
  int _reelDone = 0;
  String? _caughtItemKey;
  final Map<String, int> _fishCounts = <String, int>{
    'boot': 0,
    'key': 0,
    'fish': 0,
    'shiny': 0,
  };
  Timer? _dipTimer;
  Timer? _caughtTimer;
  Timer? _noticeTimer;

  // Reel tension: each tap hauls (+21), the ticker bleeds it off
  // (60/s). Reach 100 and the line snaps; land the fifth tap under
  // 100 and the catch comes up. Steady rhythm catches, mashing snaps.
  double _tension = 0;
  double _shake = 0;
  double? _dipAtElapsed;
  double? _catchAtElapsed;
  double? _splashAtElapsed;
  String? _noticeKey;
  final math.Random _fishRandom = math.Random();

  _Phase _phase = _Phase.idle;
  _Crossing _crossing = _layoutFor(0);
  int _crossingsDone = 0;
  List<List<Offset>> _storedWakes = <List<Offset>>[];

  Offset _boat = _kStart;
  double _heading = _angleToward(_kStart, _kGoal);
  Offset? _targetPoint;
  double _elapsed = 0;
  List<Offset> _wake = <Offset>[_kStart];

  static double _angleToward(Offset from, Offset to) =>
      math.atan2(to.dy - from.dy, to.dx - from.dx);

  /// Shortest signed turn from [from] to [to], in (-pi, pi].
  static double _turnDelta(double from, double to) {
    double d = (to - from) % (math.pi * 2);
    if (d > math.pi) d -= math.pi * 2;
    if (d < -math.pi) d += math.pi * 2;
    return d;
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    double t = len2 == 0
        ? 0
        : (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2)
            .clamp(0.0, 1.0);
    final Offset proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  /// Deterministic water for crossing [index]: fog may sit anywhere (it
  /// only slows you), but rocks keep clear of the start, the light and
  /// the direct line between them, so a straight course is always
  /// sailable and only the tide argues with it.
  static _Crossing _layoutFor(int index) {
    final math.Random rnd = math.Random(0xD34D + index * 7919);
    Offset scatter() =>
        Offset(0.10 + rnd.nextDouble() * 0.80, 0.10 + rnd.nextDouble() * 0.80);

    final List<_FogBank> fogs = <_FogBank>[];
    int guard = 0;
    while (fogs.length < 3 && guard++ < 200) {
      final Offset c = scatter();
      if ((c - _kStart).distance < 0.20 || (c - _kGoal).distance < 0.22) {
        continue;
      }
      if (fogs.any((_FogBank f) => (f.center - c).distance < 0.30)) continue;
      fogs.add(_FogBank(c, 0.13 + rnd.nextDouble() * 0.06));
    }

    final List<_Rock> rocks = <_Rock>[];
    guard = 0;
    while (rocks.length < 3 && guard++ < 300) {
      final Offset c = scatter();
      if ((c - _kStart).distance < 0.12 || (c - _kGoal).distance < 0.16) {
        continue;
      }
      if (_distanceToSegment(c, _kStart, _kGoal) < 0.085) continue;
      if (rocks.any((_Rock r) => (r.center - c).distance < 0.18)) continue;
      rocks.add(_Rock(c, 0.032 + rnd.nextDouble() * 0.016));
    }

    return _Crossing(
      fogs: fogs,
      rocks: rocks,
      tideAngle: -0.6 + index * 0.55 + rnd.nextDouble() * 0.5,
      tideStrength: 0.024 + rnd.nextDouble() * 0.012,
    );
  }

  @override
  void initState() {
    super.initState();
    _ticker.addListener(_onTick);
    _ticker.repeat();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final int done = prefs.getInt(_kCrossings) ?? 0;
      List<List<Offset>> wakes = <List<Offset>>[];
      final String? raw = prefs.getString(_kWakes);
      if (raw != null) {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is List) {
          wakes = <List<Offset>>[
            for (final dynamic run in decoded)
              if (run is List)
                <Offset>[
                  for (final dynamic pt in run)
                    if (pt is List && pt.length == 2)
                      Offset((pt[0] as num).toDouble(),
                          (pt[1] as num).toDouble()),
                ],
          ];
        }
      }
      final Map<String, int> counts = <String, int>{
        'boot': 0,
        'key': 0,
        'fish': 0,
        'shiny': 0,
      };
      final String? fishRaw = prefs.getString(_kFish);
      if (fishRaw != null) {
        final dynamic decodedFish = jsonDecode(fishRaw);
        if (decodedFish is Map) {
          for (final String key in counts.keys) {
            final dynamic v = decodedFish[key];
            if (v is num) counts[key] = v.toInt();
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _crossingsDone = done;
        _storedWakes = wakes;
        _crossing = _layoutFor(done);
        _fishCounts.addAll(counts);
        _soundOn = prefs.getBool(_kSound) ?? true;
        _hapticsOn = prefs.getBool(_kHaptics) ?? true;
      });
    } catch (_) {
      // Unreadable prefs: sail with an empty chart book.
    }
  }

  /// kind: 0 light, 1 medium, 2 heavy. Gated by the settings toggle.
  /// Fire-and-forget, errors swallowed: a missing plugin (tests, web)
  /// must never take the chart down with it.
  void _buzz(int kind) {
    if (!_hapticsOn) return;
    unawaited(_swallow(switch (kind) {
      2 => HapticFeedback.heavyImpact(),
      1 => HapticFeedback.mediumImpact(),
      _ => HapticFeedback.lightImpact(),
    }));
  }

  void _tickSound() {
    if (!_soundOn) return;
    unawaited(_swallow(SystemSound.play(SystemSoundType.click)));
  }

  /// Splash for the bite / snap / catch, through the app's pooled SFX
  /// service (which swallows its own errors). Gated by the same sound
  /// toggle as the clicks.
  void _splashSound() {
    if (!_soundOn) return;
    try {
      unawaited(
        ProviderScope.containerOf(context)
            .read(audioServiceProvider)
            .playSfx('splash_bite.wav', volume: 0.85),
      );
    } catch (_) {
      // No audio reach on this platform; the water still splashes.
    }
  }

  Future<void> _swallow(Future<void> future) async {
    try {
      await future;
    } catch (_) {
      // No haptics/sound on this platform; the chart sails on.
    }
  }

  Future<void> _persistFish() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kFish, jsonEncode(_fishCounts));
    } catch (_) {
      // The catch still counts in memory; the box just gaps.
    }
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kCrossings, _crossingsDone);
      await prefs.setString(
        _kWakes,
        jsonEncode(<List<List<double>>>[
          for (final List<Offset> run in _storedWakes)
            <List<double>>[
              for (final Offset p in run)
                <double>[
                  double.parse(p.dx.toStringAsFixed(4)),
                  double.parse(p.dy.toStringAsFixed(4)),
                ],
            ],
        ]),
      );
    } catch (_) {
      // The crossing still counts in memory; the book just gaps.
    }
  }

  @override
  void dispose() {
    _dipTimer?.cancel();
    _caughtTimer?.cancel();
    _noticeTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final Duration now = _ticker.lastElapsedDuration ?? Duration.zero;
    final Duration delta = now - _lastTick;
    _lastTick = now;
    final double dt =
        delta.inMicroseconds / Duration.microsecondsPerSecond;
    _elapsed += dt.clamp(0.0, 0.05);
    if (_mode == _DrMode.fishing) {
      final double step = dt.clamp(0.0, 0.05);
      if (_fishPhase == _FishPhase.reeling && _tension > 0) {
        _tension = math.max(0.0, _tension - 60 * step);
      }
      if (_shake > 0) {
        _shake = math.max(0.0, _shake - 1.7 * step);
      }
    }
    if (_phase == _Phase.sailing) {
      _step(dt.clamp(0.0, 0.05));
    }
    if (mounted) setState(() {});
  }

  void _step(double dt) {
    if (dt <= 0) return;
    // Turn toward the touched heading, then sail it plus the tide.
    final Offset? target = _targetPoint;
    if (target != null) {
      final double want = _angleToward(_boat, target);
      final double turn = _turnDelta(_heading, want);
      final double maxTurn = _kTurnRate * dt;
      _heading += turn.clamp(-maxTurn, maxTurn);
    }
    final bool inFog = _crossing.fogs.any(
      (_FogBank f) => (_boat - f.center).distance < f.radius,
    );
    final Offset sail = Offset(math.cos(_heading), math.sin(_heading)) *
        _kBoatSpeed *
        (inFog ? _kFogFactor : 1.0);
    final Offset next = _boat + (sail + _crossing.tideVector) * dt;
    _boat = Offset(
      next.dx.clamp(0.015, 0.985),
      next.dy.clamp(0.015, 0.985),
    );
    if ((_boat - _wake.last).distance > 0.01) {
      _wake = <Offset>[..._wake, _boat];
    }
    for (final _Rock rock in _crossing.rocks) {
      if ((_boat - rock.center).distance < rock.radius + 0.010) {
        _phase = _Phase.aground;
        _buzz(2);
        _tickSound();
        return;
      }
    }
    if ((_boat - _kGoal).distance < 0.045) {
      _completeCrossing();
    }
  }

  void _completeCrossing() {
    _phase = _Phase.complete;
    _buzz(1);
    _tickSound();
    _crossingsDone += 1;
    _storedWakes = <List<Offset>>[
      ..._storedWakes,
      List<Offset>.of(_wake),
    ];
    if (_storedWakes.length > _kMaxStoredWakes) {
      _storedWakes =
          _storedWakes.sublist(_storedWakes.length - _kMaxStoredWakes);
    }
    unawaited(_persist());
  }

  void _startSailing() {
    setState(() {
      _boat = _kStart;
      _wake = <Offset>[_kStart];
      _heading = _targetPoint != null
          ? _angleToward(_kStart, _targetPoint!)
          : _angleToward(_kStart, _kGoal);
      _phase = _Phase.sailing;
    });
  }

  void _nextCrossing() {
    setState(() {
      _crossing = _layoutFor(_crossingsDone);
      _boat = _kStart;
      _wake = <Offset>[_kStart];
      _targetPoint = null;
      _heading = _angleToward(_kStart, _kGoal);
      _phase = _Phase.sailing;
    });
  }

  void _aimAt(Offset local, Size chart) {
    if (_phase != _Phase.sailing || chart.width == 0) return;
    final Offset point = Offset(
      (local.dx / chart.width).clamp(0.0, 1.0),
      (local.dy / chart.height).clamp(0.0, 1.0),
    );
    setState(() => _targetPoint = point);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ColoredBox(
      color: const Color(0xFF0A141E),
      child: SafeArea(
        child: DefaultTextStyle(
          style: AppTypography.body,
          child: switch (_mode) {
          _DrMode.menu => _menu(l10n),
          _DrMode.sail => _sail(l10n),
          _DrMode.fishing => _fishing(l10n),
          _DrMode.chart => _chartView(l10n),
          _DrMode.settings => _settings(l10n),
          },
        ),
      ),
    );
  }

  Widget _sail(AppLocalizations l10n) {
    return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 16, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: _amber),
                    onPressed: () => setState(() => _mode = _DrMode.menu),
                  ),
                  Expanded(
                    child: Text(
                      l10n.t('app.dead_reckoning'),
                      style: const TextStyle(
                        color: _amber,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (_crossingsDone > 0)
                    Text(
                      _crossingsDone == 1
                          ? l10n.t('dr.crossing_one')
                          : l10n.tf('dr.crossings_done', <String, Object?>{
                              'count': _crossingsDone,
                            }),
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                l10n.t('dr.tagline'),
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _amber.withValues(alpha: 0.45)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints c) {
                        final Size chart = Size(c.maxWidth, c.maxHeight);
                        return GestureDetector(
                          key: const Key('dr_chart'),
                          behavior: HitTestBehavior.opaque,
                          onPanDown: (DragDownDetails d) =>
                              _aimAt(d.localPosition, chart),
                          onPanUpdate: (DragUpdateDetails d) =>
                              _aimAt(d.localPosition, chart),
                          onTapDown: (TapDownDetails d) =>
                              _aimAt(d.localPosition, chart),
                          child: CustomPaint(
                            painter: _ChartPainter(
                              crossing: _crossing,
                              storedWakes: _storedWakes,
                              wake: _wake,
                              boat: _boat,
                              heading: _heading,
                              targetPoint:
                                  _phase == _Phase.sailing ? _targetPoint : null,
                              elapsed: _elapsed,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Wrap(
                spacing: 16,
                children: <Widget>[
                  _legend(l10n.t('dr.legend_tide'),
                      const Color(0xFF7FB4C7)),
                  _legend(l10n.t('dr.legend_fog'),
                      const Color(0xFFB9C4CC)),
                  _legend(l10n.t('dr.legend_rock'),
                      const Color(0xFF5B6B78)),
                  _legend(l10n.t('dr.legend_goal'), _amber),
                ],
              ),
            ),
            _panel(l10n),
          ],
    );
  }

  // ---------------------------------------------------------------- modes

  void _enterSail() {
    setState(() => _mode = _DrMode.sail);
    if (_phase == _Phase.idle) _startSailing();
  }

  void _leaveToMenu() {
    _dipTimer?.cancel();
    _caughtTimer?.cancel();
    _noticeTimer?.cancel();
    setState(() => _mode = _DrMode.menu);
  }

  void _enterFishing() {
    _caughtTimer?.cancel();
    _noticeTimer?.cancel();
    setState(() {
      _mode = _DrMode.fishing;
      _fishPhase = _FishPhase.waiting;
      _reelDone = 0;
      _caughtItemKey = null;
      _tension = 0;
      _shake = 0;
      _noticeKey = null;
      _dipAtElapsed = null;
      _catchAtElapsed = null;
      _splashAtElapsed = null;
    });
    _scheduleDip();
  }

  void _scheduleDip() {
    _dipTimer?.cancel();
    final int delayMs = 2200 + _fishRandom.nextInt(2800);
    _dipTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || _mode != _DrMode.fishing) return;
      if (_fishPhase != _FishPhase.waiting) return;
      setState(() {
        _fishPhase = _FishPhase.dipped;
        _caughtItemKey = null;
        _noticeKey = null;
        _dipAtElapsed = _elapsed;
        _splashAtElapsed = _elapsed;
        _shake = 1;
      });
      _buzz(2);
      _splashSound();
    });
  }

  void _onFishingTap() {
    if (_fishPhase == _FishPhase.dipped) {
      setState(() {
        _fishPhase = _FishPhase.reeling;
        _reelDone = 0;
        _tension = 0;
      });
      _buzz(1);
      _tickSound();
    } else if (_fishPhase == _FishPhase.reeling) {
      // Each tap hauls line in but spikes tension; the ticker bleeds
      // tension off between taps. Mash heedlessly and the line snaps
      // before the fifth tap can land the catch.
      setState(() {
        _reelDone += 1;
        _tension += 21;
      });
      _buzz(0);
      _tickSound();
      if (_tension >= 100) {
        _snapLine();
      } else if (_reelDone >= _kReelTaps) {
        _landCatch();
      }
    }
  }

  void _snapLine() {
    setState(() {
      _fishPhase = _FishPhase.waiting;
      _reelDone = 0;
      _tension = 0;
      _noticeKey = 'dr.fishing.snapped';
      _splashAtElapsed = _elapsed;
      _shake = 1;
    });
    _buzz(2);
    _splashSound();
    _scheduleDip();
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _noticeKey = null);
    });
  }

  void _landCatch() {
    final double roll = _fishRandom.nextDouble();
    final String item =
        roll < 0.45 ? 'fish' : roll < 0.70 ? 'boot' : roll < 0.90 ? 'key' : 'shiny';
    setState(() {
      _fishCounts[item] = (_fishCounts[item] ?? 0) + 1;
      _caughtItemKey = item;
      _fishPhase = _FishPhase.waiting;
      _reelDone = 0;
      _tension = 0;
      _catchAtElapsed = _elapsed;
      _splashAtElapsed = _elapsed;
      _shake = 0.55;
    });
    unawaited(_persistFish());
    _buzz(1);
    _splashSound();
    _scheduleDip();
    _caughtTimer?.cancel();
    _caughtTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      setState(() => _caughtItemKey = null);
    });
  }

  void _showTackleBox(AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0E1A24),
      builder: (BuildContext sheetContext) {
        return DefaultTextStyle(
          style: AppTypography.body,
          child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  l10n.t('dr.tackle_box'),
                  style: const TextStyle(
                    color: _amber,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                for (final String key in _kFishNameKeys.keys)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: _kFishDots[key],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.t(_kFishNameKeys[key]!),
                            style: const TextStyle(color: _paper, fontSize: 15),
                          ),
                        ),
                        Text(
                          '×${_fishCounts[key] ?? 0}',
                          style: const TextStyle(color: _muted, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _modeHeader(
    AppLocalizations l10n,
    String title,
    VoidCallback onBack, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 16, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            icon: const Icon(Icons.arrow_back, color: _amber),
            onPressed: onBack,
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _amber,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
          if (trailing != null)
            Flexible(
              child: trailing is Text
                  ? Text(
                      trailing.data ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: trailing.style,
                    )
                  : trailing,
            ),
        ],
      ),
    );
  }

  Widget _menuButton(
    String label, {
    required VoidCallback onPressed,
    bool primary = false,
    Key? buttonKey,
  }) {
    final ButtonStyle style = primary
        ? ElevatedButton.styleFrom(
            backgroundColor: _amber,
            foregroundColor: const Color(0xFF14100A),
            minimumSize: const Size(228, 52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          )
        : OutlinedButton.styleFrom(
            foregroundColor: _amber,
            side: BorderSide(color: _amber.withValues(alpha: 0.55)),
            minimumSize: const Size(228, 52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          );
    // The label carries its own base voice: buttons impose their own
    // DefaultTextStyle (theme label), which resolves to the harness
    // placeholder font in captures; an explicit wrapper with the
    // console face inherits cleanly, same as the screen root wrap.
    final Widget buttonLabel = DefaultTextStyle(
      style: AppTypography.label.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
        color: primary ? const Color(0xFF14100A) : _amber,
      ),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: primary
          ? ElevatedButton(
              key: buttonKey,
              style: style,
              onPressed: onPressed,
              child: buttonLabel,
            )
          : OutlinedButton(
              key: buttonKey,
              style: style,
              onPressed: onPressed,
              child: buttonLabel,
            ),
    );
  }

  Widget _menu(AppLocalizations l10n) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: CustomPaint(painter: _MenuWaterPainter(elapsed: _elapsed)),
        ),
        Column(
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: const Icon(Icons.arrow_back, color: _amber),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text(
                      'DEAD RECKONING',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _amber,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.t('dr.subtitle'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        letterSpacing: 2,
                      ),
                    ),
                    if (_crossingsDone > 0) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _crossingsDone == 1
                            ? l10n.t('dr.crossing_one')
                            : l10n.tf(
                                'dr.crossings_done',
                                <String, Object?>{'count': _crossingsDone},
                              ),
                        style: TextStyle(
                          color: _amber.withValues(alpha: 0.75),
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 36),
                    _menuButton(
                      l10n.t('dr.start').toUpperCase(),
                      primary: true,
                      onPressed: _enterSail,
                    ),
                    _menuButton(
                      l10n.t('dr.menu_fishing').toUpperCase(),
                      onPressed: _enterFishing,
                    ),
                    _menuButton(
                      l10n.t('dr.menu_chart').toUpperCase(),
                      onPressed: () =>
                          setState(() => _mode = _DrMode.chart),
                    ),
                    _menuButton(
                      l10n.t('app.settings').toUpperCase(),
                      onPressed: () =>
                          setState(() => _mode = _DrMode.settings),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _chartView(AppLocalizations l10n) {
    // The boat rides the newest logged wake out of the cove, bow along
    // its first leg — the chart book is her logbook, boat included.
    final List<Offset> newestWake =
        _storedWakes.isEmpty ? const <Offset>[] : _storedWakes.last;
    final Offset boatPos = newestWake.isEmpty ? _kStart : newestWake.first;
    final double boatHead = newestWake.length > 1
        ? _angleToward(newestWake.first, newestWake[1])
        : _angleToward(_kStart, _kGoal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _modeHeader(
          l10n,
          l10n.t('dr.menu_chart'),
          _leaveToMenu,
          trailing: _crossingsDone == 0
              ? null
              : Text(
                  _crossingsDone == 1
                      ? l10n.t('dr.crossing_one')
                      : l10n.tf(
                          'dr.crossings_done',
                          <String, Object?>{'count': _crossingsDone},
                        ),
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _amber.withValues(alpha: 0.45)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: CustomPaint(
                  key: const Key('dr_chart_view'),
                  painter: _ChartPainter(
                    crossing: _crossing,
                    storedWakes: _storedWakes,
                    wake: const <Offset>[_kStart],
                    boat: boatPos,
                    heading: boatHead,
                    targetPoint: null,
                    elapsed: _elapsed,
                    chartOnly: true,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Wrap(
            spacing: 16,
            children: <Widget>[
              _legend(l10n.t('dr.legend_tide'), const Color(0xFF7FB4C7)),
              _legend(l10n.t('dr.legend_fog'), const Color(0xFFB9C4CC)),
              _legend(l10n.t('dr.legend_rock'), const Color(0xFF5B6B78)),
              _legend(l10n.t('dr.legend_goal'), _amber),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fishing(AppLocalizations l10n) {
    final bool dipped = _fishPhase == _FishPhase.dipped;
    final bool reeling = _fishPhase == _FishPhase.reeling;
    final String? caught = _caughtItemKey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _modeHeader(
          l10n,
          l10n.t('dr.menu_fishing'),
          _leaveToMenu,
          trailing: TextButton(
            onPressed: () => _showTackleBox(l10n),
            child: Text(
              l10n.t('dr.tackle_box'),
              style: const TextStyle(color: _amber, fontSize: 14),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _amber.withValues(alpha: 0.45)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: GestureDetector(
                  key: const Key('dr_fishing_water'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _onFishingTap,
                  child: CustomPaint(
                    painter: _FishingPainter(
                      elapsed: _elapsed,
                      phase: _fishPhase,
                      reelDone: _reelDone,
                      tension: _tension,
                      shake: _shake,
                      dipAge: _dipAtElapsed == null
                          ? -1
                          : _elapsed - _dipAtElapsed!,
                      splashAge: _splashAtElapsed == null
                          ? -1
                          : _elapsed - _splashAtElapsed!,
                      catchAge: (_caughtItemKey != null &&
                              _catchAtElapsed != null)
                          ? _elapsed - _catchAtElapsed!
                          : -1,
                      caughtItem: _caughtItemKey,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            children: <Widget>[
              if (caught != null)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const Icon(Icons.check_circle_outline,
                        color: _amber, size: 17),
                    const SizedBox(width: 7),
                    Text(
                      l10n.tf(
                        'dr.fishing.caught',
                        <String, Object?>{
                          'item': l10n.t(_kFishNameKeys[caught]!),
                        },
                      ),
                      style: const TextStyle(color: _paper, fontSize: 15),
                    ),
                  ],
                )
              else if (_noticeKey != null)
                Text(
                  l10n.t(_noticeKey!),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _paper, fontSize: 13.5),
                )
              else
                Text(
                  dipped
                      ? l10n.t('dr.fishing.hook')
                      : reeling
                          ? l10n.t('dr.fishing.reel')
                          : l10n.t('dr.fishing.idle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted, fontSize: 13.5),
                ),
              if (dipped || reeling) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  l10n.t('dr.fishing.tension'),
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  width: 220,
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    border:
                        Border.all(color: _amber.withValues(alpha: 0.45)),
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (_tension / 100).clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                          color: _tension < 55
                              ? const Color(0xFF7FB069)
                              : _tension < 80
                                  ? _amber
                                  : const Color(0xFFE2684B),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _menuButton(
                dipped
                    ? l10n.t('dr.fishing.hook')
                    : reeling
                        ? l10n.t('dr.fishing.reel')
                        : l10n.t('dr.fishing.wait'),
                primary: dipped || reeling,
                buttonKey: const Key('dr_fishing_action'),
                onPressed:
                    _fishPhase == _FishPhase.waiting ? () {} : _onFishingTap,
              ),
              if (reeling) ...<Widget>[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    for (int i = 0; i < _kReelTaps; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: i < _reelDone
                              ? _amber
                              : _amber.withValues(alpha: 0.25),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _settings(AppLocalizations l10n) {
    // A hand-painted toggle row (the whole row is the tap target): the
    // stock Material Switch fights the chart aesthetic — and its
    // element geometry in widget tests resolves to the full-area
    // painter inside the M3 switch, making it untappable in tests.
    Widget row(String label, bool value, ValueChanged<bool> onChanged) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Semantics(
          label: label,
          toggled: value,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(!value),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      style: const TextStyle(color: _paper, fontSize: 16),
                    ),
                  ),
                ),
                Container(
                  width: 52,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    color: value
                        ? _amber.withValues(alpha: 0.85)
                        : Colors.white.withValues(alpha: 0.10),
                    border: Border.all(
                      color: value
                          ? _amber
                          : Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Align(
                    alignment:
                        value ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: value ? const Color(0xFF14100A) : _muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _modeHeader(l10n, l10n.t('app.settings'), _leaveToMenu),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            children: <Widget>[
              row(l10n.t('dr.sound'), _soundOn, (bool v) async {
                setState(() => _soundOn = v);
                final SharedPreferences prefs =
                    await SharedPreferences.getInstance();
                await prefs.setBool(_kSound, v);
              }),
              row(l10n.t('dr.haptics'), _hapticsOn, (bool v) async {
                setState(() => _hapticsOn = v);
                final SharedPreferences prefs =
                    await SharedPreferences.getInstance();
                await prefs.setBool(_kHaptics, v);
                if (v) _buzz(1);
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legend(String label, Color dot) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _panel(AppLocalizations l10n) {
    final ButtonStyle buttonStyle = ElevatedButton.styleFrom(
      backgroundColor: _amber,
      foregroundColor: const Color(0xFF14100A),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
    );
    final Widget body = switch (_phase) {
      _Phase.idle => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.t('dr.howto'),
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                style: buttonStyle,
                onPressed: _startSailing,
                child: Text(l10n.t('dr.start')),
              ),
            ),
          ],
        ),
      _Phase.sailing => Text(
          l10n.t('dr.howto'),
          style: const TextStyle(color: _muted, fontSize: 12.5),
        ),
      _Phase.aground => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.t('dr.aground'),
              style: const TextStyle(
                color: Color(0xFFE2684B),
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.t('dr.aground_body'),
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                style: buttonStyle,
                onPressed: _startSailing,
                child: Text(l10n.t('dr.retry')),
              ),
            ),
          ],
        ),
      _Phase.complete => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.t('dr.crossing_done'),
              style: const TextStyle(
                color: _amber,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.t('dr.crossing_done_body'),
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                const Icon(Icons.check_circle_outline,
                    color: _amber, size: 16),
                const SizedBox(width: 6),
                Text(
                  l10n.t('dr.wake_saved'),
                  style: const TextStyle(color: _paper, fontSize: 12.5),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                style: buttonStyle,
                onPressed: _nextCrossing,
                child: Text(l10n.t('dr.next_crossing')),
              ),
            ),
          ],
        ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      child: body,
    );
  }
}

/// The chart: a tactical radar plot — dark water, graticule with corner
/// coordinates, a teal tide-vector field (direction rotates and strength
/// scales per region), fog banks, jagged rock hazards, the chart-book
/// wakes fading by age, a 4-second radar sweep that lights whatever it
/// passes, the lighthouse with its turning beam, and Kai's boat.
class _ChartPainter extends CustomPainter {
  const _ChartPainter({
    required this.crossing,
    required this.storedWakes,
    required this.wake,
    required this.boat,
    required this.heading,
    required this.targetPoint,
    required this.elapsed,
    this.chartOnly = false,
  });

  final _Crossing crossing;
  final List<List<Offset>> storedWakes;
  final List<Offset> wake;
  final Offset boat;
  final double heading;
  final Offset? targetPoint;
  final double elapsed;

  /// Chart-book view: wakes and water only — no boat, no live wake.
  final bool chartOnly;

  Offset _px(Offset normalized, Size size) =>
      Offset(normalized.dx * size.width, normalized.dy * size.height);

  /// One sweep revolution every four seconds.
  double get _sweepAngle =>
      (elapsed % 4.0) / 4.0 * math.pi * 2 - math.pi / 2;

  /// 0..1: how strongly the sweep's trailing wedge has just passed [px]
  /// (1 = right on the leading edge, 0 = not lit).
  double _sweepGlow(Offset px, Size size) {
    final Offset c = size.center(Offset.zero);
    final double bearing = math.atan2(px.dy - c.dy, px.dx - c.dx);
    double diff = (bearing - _sweepAngle) % (math.pi * 2);
    if (diff > math.pi) diff -= math.pi * 2;
    if (diff < -math.pi) diff += math.pi * 2;
    if (diff > 0 || diff < -0.6) return 0;
    return 1 + diff / 0.6;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    // Water.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF10222F), Color(0xFF070F16)],
        ).createShader(rect),
    );
    _drawGrid(canvas, size);
    _drawTide(canvas, size);
    _drawFog(canvas, size);
    _drawRocks(canvas, size);
    _drawStoredWakes(canvas, size);
    _drawSweep(canvas, size);
    if (!chartOnly) {
      if (targetPoint != null) _drawHeadingGuide(canvas, size);
      _drawWake(canvas, size);
    }
    _drawHarbor(canvas, size);
    _drawLighthouse(canvas, size);
    // The vessel rides every chart — in the book she sits at the head
    // of the newest wake, bow along its first leg.
    _drawBoat(canvas, size);
  }

  void _drawGrid(Canvas canvas, Size size) {
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (int i = 1; i < 10; i++) {
      final double x = size.width * i / 10;
      final double y = size.height * i / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // Chart frame + corner coordinates, the way a plotted sheet carries them.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.10)
        ..style = PaintingStyle.stroke,
    );
    void corner(String text, Offset pos, {bool rightAligned = false}) {
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 9,
            fontFamily: 'JetBrainsMono',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, rightAligned ? pos - Offset(tp.width, 0) : pos);
    }

    corner("54°41'N", const Offset(6, 5));
    corner("18°22'E", Offset(size.width - 6, 5), rightAligned: true);
    corner("54°38'N", Offset(6, size.height - 15));
    corner("18°26'E", Offset(size.width - 6, size.height - 15),
        rightAligned: true);
  }

  /// Tide as a field, not wallpaper: each chevron rotates with the local
  /// current (the crossing's tide deflected by a smooth regional swirl)
  /// and stretches/brightens with local strength. The mean vector still
  /// agrees with the push the boat actually feels.
  void _drawTide(Canvas canvas, Size size) {
    final double phase = crossing.tideAngle * 2.7;
    for (double gx = 0.055; gx < 1; gx += 0.11) {
      for (double gy = 0.055; gy < 1; gy += 0.11) {
        final Offset n = Offset(gx, gy);
        final double rot =
            0.45 * math.sin(n.dx * 5.0 - n.dy * 3.5 + phase) +
                0.22 * math.sin(n.dy * 7.0 + n.dx * 2.0 - phase);
        final double scale =
            0.9 + 0.45 * math.sin(n.dx * 9.0 + n.dy * 6.0 + phase * 1.7);
        final double t = ((scale - 0.45) / 0.9).clamp(0.0, 1.0);
        final Paint chevron = Paint()
          ..color =
              const Color(0xFF7FB4C7).withValues(alpha: 0.16 + 0.52 * t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 + 0.8 * t
          ..strokeCap = StrokeCap.round;
        final double arm = size.width * 0.016 * (0.55 + 0.65 * t);
        final Offset c = _px(n, size);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(crossing.tideAngle + rot);
        final Path p = Path()
          ..moveTo(-arm * 0.6, -arm)
          ..lineTo(arm * 0.7, 0)
          ..lineTo(-arm * 0.6, arm);
        canvas.drawPath(p, chevron);
        canvas.restore();
      }
    }
  }

  void _drawFog(Canvas canvas, Size size) {
    for (final _FogBank fog in crossing.fogs) {
      final Offset c = _px(fog.center, size);
      final double r = fog.radius * size.width;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              const Color(0xFFB9C4CC).withValues(alpha: 0.50),
              const Color(0xFFB9C4CC).withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  /// Jagged rock silhouettes with a chart rim and danger ticks — a hazard
  /// mark, never a dark hole. When the sweep passes, the rim flares amber.
  void _drawRocks(Canvas canvas, Size size) {
    for (final _Rock rock in crossing.rocks) {
      final Offset c = _px(rock.center, size);
      final double r = rock.radius * size.width;
      final double glow = _sweepGlow(c, size);
      if (glow > 0) {
        canvas.drawCircle(
          c,
          r * 2.4,
          Paint()
            ..shader = RadialGradient(
              colors: <Color>[
                _amber.withValues(alpha: 0.30 * glow),
                _amber.withValues(alpha: 0.0),
              ],
            ).createShader(Rect.fromCircle(center: c, radius: r * 2.4)),
        );
      }
      // Foam ring where the water breaks.
      canvas.drawCircle(
        c,
        r + 3,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      // Deterministic jagged outline from the rock's own position.
      final math.Random rnd = math.Random(
        (rock.center.dx * 10000).round() * 131 +
            (rock.center.dy * 10000).round(),
      );
      const int spikes = 8;
      final List<Offset> verts = <Offset>[];
      for (int i = 0; i < spikes; i++) {
        final double a = (i / spikes) * math.pi * 2 + rnd.nextDouble() * 0.4;
        final double rr = r * (0.62 + rnd.nextDouble() * 0.55);
        verts.add(c + Offset(math.cos(a), math.sin(a)) * rr);
      }
      final Path rockPath = Path()..moveTo(verts.first.dx, verts.first.dy);
      for (final Offset v in verts.skip(1)) {
        rockPath.lineTo(v.dx, v.dy);
      }
      rockPath.close();
      canvas.drawPath(rockPath, Paint()..color = const Color(0xFF232E38));
      // Lit facet toward the light.
      final Path facet = Path();
      for (int i = 0; i < verts.length; i++) {
        final Offset v = c + (verts[i] - c) * 0.52 + Offset(-r * 0.16, -r * 0.16);
        if (i == 0) {
          facet.moveTo(v.dx, v.dy);
        } else {
          facet.lineTo(v.dx, v.dy);
        }
      }
      facet.close();
      canvas.drawPath(
        facet,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.07 + 0.10 * glow),
      );
      // Chart rim: pale normally, flaring amber under the sweep.
      canvas.drawPath(
        rockPath,
        Paint()
          ..color = glow > 0
              ? _amber.withValues(alpha: 0.35 + 0.5 * glow)
              : Colors.white.withValues(alpha: 0.26)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..strokeJoin = StrokeJoin.round,
      );
      // Danger ticks at the diagonals.
      final Paint tick = Paint()
        ..color = _paper.withValues(alpha: 0.35 + 0.4 * glow)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      for (final double a in <double>[0.78, 2.36, 3.93, 5.50]) {
        final Offset dir = Offset(math.cos(a), math.sin(a));
        canvas.drawLine(c + dir * r * 1.35, c + dir * r * 1.72, tick);
      }
    }
  }

  /// Chart-book wakes fade by age: newest at full amber, each older run
  /// stepping down, so the book reads as growing history, not one knot.
  void _drawStoredWakes(Canvas canvas, Size size) {
    for (int i = 0; i < storedWakes.length; i++) {
      final List<Offset> run = storedWakes[i];
      if (run.length < 2) continue;
      final int rank = storedWakes.length - 1 - i;
      final double alpha =
          rank == 0 ? 0.95 : rank == 1 ? 0.64 : rank == 2 ? 0.42 : 0.24;
      final Paint paint = Paint()
        ..color = _amber.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rank == 0 ? 2.4 : 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final Offset first = _px(run.first, size);
      final Path p = Path()..moveTo(first.dx, first.dy);
      for (final Offset pt in run) {
        final Offset q = _px(pt, size);
        p.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(p, paint);
    }
  }

  /// The radar sweep: a translucent amber wedge trailing the leading
  /// edge, drawn over fog and rock alike so the plot lights as it turns.
  void _drawSweep(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double radius =
        math.sqrt(size.width * size.width + size.height * size.height) / 2 *
            1.05;
    final double start = _sweepAngle - 0.6;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final Path wedge = Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(
        Rect.fromCircle(center: c, radius: radius),
        start,
        0.6,
        false,
      )
      ..close();
    canvas.drawPath(
      wedge,
      Paint()
        ..shader = SweepGradient(
          colors: <Color>[
            _amber.withValues(alpha: 0.0),
            _amber.withValues(alpha: 0.13),
          ],
          transform: GradientRotation(start),
        ).createShader(Offset.zero & size),
    );
    canvas.drawLine(
      c,
      c + Offset(math.cos(_sweepAngle), math.sin(_sweepAngle)) * radius,
      Paint()
        ..color = _amber.withValues(alpha: 0.45)
        ..strokeWidth = 1.5,
    );
    canvas.restore();
  }

  void _drawHeadingGuide(Canvas canvas, Size size) {
    final Offset from = _px(boat, size);
    final Offset to = _px(targetPoint!, size);
    final Paint paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    // Dashes by hand: a dotted course line toward the touched point.
    final Offset dir = to - from;
    final double len = dir.distance;
    if (len < 2) return;
    final Offset unit = dir / len;
    for (double d = 8; d < len; d += 12) {
      canvas.drawLine(from + unit * d, from + unit * (d + 6), paint);
    }
    canvas.drawCircle(to, 4, Paint()..color = Colors.white.withValues(alpha: 0.5));
  }

  void _drawWake(Canvas canvas, Size size) {
    if (wake.length < 2) return;
    final Path p = Path();
    for (int i = 0; i < wake.length; i++) {
      final Offset q = _px(wake[i], size);
      if (i == 0) {
        p.moveTo(q.dx, q.dy);
      } else {
        p.lineTo(q.dx, q.dy);
      }
    }
    canvas.drawPath(
      p,
      Paint()
        ..color = _amber.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      p,
      Paint()
        ..color = _amber.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawHarbor(Canvas canvas, Size size) {
    final Offset c = _px(_kStart, size);
    canvas.drawCircle(
      c,
      7,
      Paint()
        ..color = _paper.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(c, 2.5, Paint()..color = _paper.withValues(alpha: 0.7));
  }

  void _drawLighthouse(Canvas canvas, Size size) {
    final Offset c = _px(_kGoal, size);
    final double beamLen = size.width * 0.55;
    // Turning double beam.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(elapsed * 0.45);
    final Paint beamPaint = Paint()
      ..color = const Color(0xFFFFE9B0).withValues(alpha: 0.10);
    for (final double flip in <double>[0, math.pi]) {
      canvas.save();
      canvas.rotate(flip);
      final Path beam = Path()
        ..moveTo(0, 0)
        ..lineTo(beamLen, -beamLen * 0.16)
        ..lineTo(beamLen, beamLen * 0.16)
        ..close();
      canvas.drawPath(beam, beamPaint);
      canvas.restore();
    }
    canvas.restore();
    // Pulse ring marking the goal.
    final double pulse = 0.030 + 0.008 * math.sin(elapsed * 2);
    canvas.drawCircle(
      c,
      pulse * size.width,
      Paint()
        ..color = _amber.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    // Tower: striped, with the lamp lit.
    final double tw = size.width * 0.016;
    final double th = size.height * 0.055;
    final Rect tower = Rect.fromCenter(
      center: c - Offset(0, th / 2),
      width: tw,
      height: th,
    );
    canvas.drawRect(tower, Paint()..color = const Color(0xFFD8DEE4));
    canvas.drawRect(
      Rect.fromCenter(center: c - Offset(0, th * 0.68), width: tw, height: th * 0.22),
      Paint()..color = const Color(0xFFB03A2E),
    );
    canvas.drawRect(
      Rect.fromCenter(center: c - Offset(0, th * 0.28), width: tw, height: th * 0.22),
      Paint()..color = const Color(0xFFB03A2E),
    );
    canvas.drawCircle(
      c,
      size.width * 0.010,
      Paint()..color = const Color(0xFFFFE9B0),
    );
  }

  Path _hullPath(double length, double beam) {
    final Path p = Path();
    p.moveTo(length * 0.52, 0);
    p.quadraticBezierTo(
        length * 0.32, beam * 0.52, -length * 0.08, beam * 0.50);
    p.lineTo(-length * 0.42, beam * 0.40);
    p.quadraticBezierTo(-length * 0.54, beam * 0.18, -length * 0.54, 0);
    p.quadraticBezierTo(-length * 0.54, -beam * 0.18, -length * 0.42, -beam * 0.40);
    p.lineTo(-length * 0.08, -beam * 0.50);
    p.quadraticBezierTo(length * 0.32, -beam * 0.52, length * 0.52, 0);
    p.close();
    return p;
  }

  /// Kai's boat, drawn as a vessel on a chart plot: weathered white
  /// hull, grey deck, dark wheelhouse with a window band and amber
  /// roof stripe, fore mast with its lamp, boom, crates, net drum and
  /// tyre fenders — plus the foam V she throws off the stern. Rotated
  /// to the heading; in the chart book she rides the newest wake.
  void _drawBoat(Canvas canvas, Size size) {
    final Offset c = _px(boat, size);
    final double L = size.width * 0.10; // hull length
    final double B = L * 0.40; // beam
    final double glow = _sweepGlow(c, size);
    if (glow > 0) {
      canvas.drawCircle(
        c,
        L * 0.95,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              _amber.withValues(alpha: 0.32 * glow),
              _amber.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: L * 0.95)),
      );
    }
    // Soft shadow under the hull so she sits in the water.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(heading);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(L * 0.03, B * 0.10),
        width: L * 1.12,
        height: B * 1.18,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    // Stern wake: churn patch and a diverging foam V.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-L * 0.66, 0),
        width: L * 0.42,
        height: B * 0.62,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.10),
    );
    final Paint foam = Paint()
      ..color = Colors.white.withValues(alpha: 0.32)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        Offset(-L * 0.48, B * 0.30), Offset(-L * 1.08, B * 0.98), foam);
    canvas.drawLine(
        Offset(-L * 0.48, -B * 0.30), Offset(-L * 1.08, -B * 0.98), foam);
    final Paint foamSoft = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        Offset(-L * 0.50, B * 0.16), Offset(-L * 0.92, B * 0.62), foamSoft);
    canvas.drawLine(
        Offset(-L * 0.50, -B * 0.16), Offset(-L * 0.92, -B * 0.62), foamSoft);

    // Hull and deck.
    final Path hull = _hullPath(L, B);
    canvas.drawPath(hull, Paint()..color = const Color(0xFFCBD6DF));
    canvas.drawPath(
      hull,
      Paint()
        ..color = const Color(0xFF10161D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.save();
    canvas.translate(-L * 0.03, 0);
    canvas.drawPath(
      _hullPath(L * 0.80, B * 0.80),
      Paint()..color = const Color(0xFF8FA3B0),
    );
    canvas.drawPath(
      _hullPath(L * 0.90, B * 0.90),
      Paint()
        ..color = _amber.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.restore();

    // Wheelhouse: dark block, window band forward, amber roof stripe.
    final Rect cabin = Rect.fromCenter(
      center: Offset(-L * 0.02, 0),
      width: L * 0.36,
      height: B * 0.66,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(cabin, const Radius.circular(2.5)),
      Paint()..color = const Color(0xFF22303C),
    );
    canvas.drawRect(
      Rect.fromLTWH(L * 0.09, -B * 0.24, L * 0.055, B * 0.48),
      Paint()..color = const Color(0xFF0A0F14),
    );
    canvas.drawRect(
      Rect.fromLTWH(-L * 0.14, -B * 0.33, L * 0.24, B * 0.10),
      Paint()..color = _amber.withValues(alpha: 0.85),
    );
    canvas.drawRect(
      Rect.fromLTWH(-L * 0.14, B * 0.23, L * 0.24, B * 0.10),
      Paint()..color = _amber.withValues(alpha: 0.85),
    );

    // Fore mast, its lamp, and the boom running aft.
    final Paint spar = Paint()
      ..color = const Color(0xFF10161D)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(L * 0.28, 0), Offset(-L * 0.30, B * 0.30), spar);
    canvas.drawCircle(Offset(L * 0.28, 0), 2.0,
        Paint()..color = const Color(0xFF10161D));
    canvas.drawCircle(Offset(L * 0.28, 0), 1.5,
        Paint()..color = const Color(0xFFFFE9B0));

    // Foredeck crate and the aft net drum.
    canvas.drawRect(
      Rect.fromLTWH(L * 0.30, -B * 0.20, L * 0.11, B * 0.22),
      Paint()..color = const Color(0xFF7A8B99),
    );
    canvas.drawRect(
      Rect.fromLTWH(L * 0.30, -B * 0.20, L * 0.11, B * 0.22),
      Paint()
        ..color = const Color(0xFF10161D).withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
    canvas.drawCircle(
      Offset(-L * 0.38, 0),
      B * 0.20,
      Paint()..color = const Color(0xFF54626E),
    );
    canvas.drawCircle(
      Offset(-L * 0.38, 0),
      B * 0.20,
      Paint()
        ..color = const Color(0xFF10161D).withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    // Tyre fenders along both rails.
    final Paint fender = Paint()..color = const Color(0xFF10161D);
    for (final double fx in <double>[L * 0.02, -L * 0.24]) {
      canvas.drawCircle(Offset(fx, B * 0.50), 2.1, fender);
      canvas.drawCircle(Offset(fx, -B * 0.50), 2.1, fender);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      !identical(old.crossing, crossing) ||
      !identical(old.storedWakes, storedWakes) ||
      !identical(old.wake, wake) ||
      old.boat != boat ||
      old.heading != heading ||
      old.targetPoint != targetPoint ||
      old.elapsed != elapsed || old.chartOnly != chartOnly;
}

/// The menu's backdrop: dark water, a faint graticule, drifting fog
/// smudges and the radar sweep turning slowly behind the title.
class _MenuWaterPainter extends CustomPainter {
  const _MenuWaterPainter({required this.elapsed});

  final double elapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF0D1C28), Color(0xFF060D14)],
        ).createShader(rect),
    );
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    for (int i = 1; i < 10; i++) {
      final double x = size.width * i / 10;
      final double y = size.height * i / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final (double, double, double) fog in <(double, double, double)>[
      (0.22, 0.30, 0.30),
      (0.78, 0.62, 0.34),
      (0.60, 0.18, 0.22),
    ]) {
      final Offset c = Offset(fog.$1 * size.width, fog.$2 * size.height);
      final double r = fog.$3 * size.width;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              const Color(0xFFB9C4CC).withValues(alpha: 0.10),
              const Color(0xFFB9C4CC).withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    // Slow sweep (9s a revolution) under the title block.
    final Offset center = size.center(Offset.zero);
    final double radius =
        math.sqrt(size.width * size.width + size.height * size.height) / 2 *
            1.05;
    final double sweep =
        (elapsed % 9.0) / 9.0 * math.pi * 2 - math.pi / 2;
    final double start = sweep - 0.6;
    canvas.save();
    canvas.clipRect(rect);
    final Path wedge = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(Rect.fromCircle(center: center, radius: radius), start, 0.6, false)
      ..close();
    canvas.drawPath(
      wedge,
      Paint()
        ..shader = SweepGradient(
          colors: <Color>[
            _amber.withValues(alpha: 0.0),
            _amber.withValues(alpha: 0.10),
          ],
          transform: GradientRotation(start),
        ).createShader(rect),
    );
    canvas.drawLine(
      center,
      center + Offset(math.cos(sweep), math.sin(sweep)) * radius,
      Paint()
        ..color = _amber.withValues(alpha: 0.35)
        ..strokeWidth = 1.5,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MenuWaterPainter old) => old.elapsed != elapsed;
}

/// Slack water for fishing: the same dark chart water, a bobber riding
/// the swell, its line running up out of frame, and ripples that widen
/// while it waits — and flare when it dips.
class _FishingPainter extends CustomPainter {
  const _FishingPainter({
    required this.elapsed,
    required this.phase,
    required this.reelDone,
    required this.tension,
    required this.shake,
    required this.dipAge,
    required this.splashAge,
    required this.catchAge,
    required this.caughtItem,
  });

  final double elapsed;
  final _FishPhase phase;
  final int reelDone;
  final double tension;
  final double shake;

  /// Seconds since the bite (-1 = never). Drives the violent dip.
  final double dipAge;

  /// Seconds since the last splash event (bite, snap, catch).
  final double splashAge;

  /// Seconds since the catch landed; the item arcs out of the water
  /// over the first 0.95s.
  final double catchAge;
  final String? caughtItem;

  Offset _bez(Offset b, Offset c, Offset t, double u) {
    final double v = 1 - u;
    return Offset(
      v * v * b.dx + 2 * v * u * c.dx + u * u * t.dx,
      v * v * b.dy + 2 * v * u * c.dy + u * u * t.dy,
    );
  }

  Offset _bezTan(Offset b, Offset c, Offset t, double u) => Offset(
        2 * (1 - u) * (c.dx - b.dx) + 2 * u * (t.dx - c.dx),
        2 * (1 - u) * (c.dy - b.dy) + 2 * u * (t.dy - c.dy),
      );

  Offset _unit(Offset v) {
    final double len = v.distance;
    return len < 0.001 ? const Offset(1, 0) : v / len;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF10222F), Color(0xFF070F16)],
        ).createShader(rect),
    );
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1;
    for (int i = 1; i < 10; i++) {
      final double x = size.width * i / 10;
      final double y = size.height * i / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final double w = size.width;
    final double h = size.height;
    final double scale = w / 360;
    final bool dipped = phase == _FishPhase.dipped;
    final bool reeling = phase == _FishPhase.reeling;
    final double r = w * 0.032;
    final double swell = math.sin(elapsed * 2) * 2.0;
    final Offset rest = Offset(w * 0.5, h * 0.44 + swell);

    // Bobber placement: rest, violent dip on the bite, fighting skip
    // while reeling (the fish denies the line sideways).
    double depth = 0;
    double fishX = 0;
    if (dipped) {
      final double a = dipAge < 0 ? 0 : dipAge;
      final double k = math.min(a / 0.14, 1.0);
      final double ease = 1 - (1 - k) * (1 - k) * (1 - k);
      depth = r * 0.95 * ease +
          r * 0.30 * math.sin(a * 17) * math.exp(-a * 2.2);
      if (depth < r * 0.1) depth = r * 0.1;
      fishX = math.sin(elapsed * 10) * 1.5;
    } else if (reeling) {
      depth = r * 0.82 + math.sin(elapsed * 24) * r * 0.10;
      fishX = math.sin(elapsed * 2.9) * w * 0.018 * (0.5 + tension / 100);
    }
    final Offset bob = rest + Offset(fishX, depth);

    canvas.save();
    if (shake > 0.01) {
      canvas.translate(
        math.sin(elapsed * 91) * 4.5 * shake,
        math.cos(elapsed * 83) * 3.5 * shake,
      );
    }

    _drawRipples(canvas, bob, r, dipped || reeling);

    // Splash burst + droplets at events.
    if (splashAge >= 0 && splashAge < 0.55) {
      final double t = splashAge;
      final Offset origin = rest + Offset(fishX, r * 0.3);
      canvas.drawCircle(
        origin,
        r + t * w * 0.30,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.5 * (1 - t / 0.55))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      _droplets(canvas, origin, t, scale);
    }

    _drawRodAndLine(canvas, size, bob, r);

    // Shadow under the float.
    canvas.drawOval(
      Rect.fromCenter(
        center: bob + Offset(0, r * 0.8),
        width: r * 2.9,
        height: r * 1.0,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );

    // The bobber: red over white, stem up, amber tip.
    final Paint bodyPaint = Paint()..color = const Color(0xFFE2684B);
    if (phase != _FishPhase.waiting) {
      bodyPaint.color = const Color(0xFFE2684B).withValues(alpha: 0.85);
    }
    canvas.drawCircle(bob, r, bodyPaint);
    canvas.drawArc(
      Rect.fromCircle(center: bob, radius: r),
      0,
      math.pi,
      true,
      Paint()
        ..color = _paper.withValues(alpha: phase == _FishPhase.waiting ? 1.0 : 0.85),
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: bob + Offset(0, -r * 1.35),
        width: 3,
        height: r * 1.0,
      ),
      Paint()..color = const Color(0xFF14100A),
    );
    canvas.drawCircle(
      bob + Offset(0, -r * 1.9),
      r * 0.36,
      Paint()..color = _amber,
    );
    canvas.drawCircle(
      bob,
      r,
      Paint()
        ..color = const Color(0xFF14100A).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      bob + Offset(-r * 0.35, -r * 0.35),
      r * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.5),
    );

    // The catch arcs out of the water before it joins the box.
    if (caughtItem != null && catchAge >= 0 && catchAge < 0.95) {
      _drawCatchJump(canvas, size, rest, caughtItem!, catchAge, scale);
    }

    canvas.restore();
  }

  void _drawRipples(Canvas canvas, Offset bob, double r, bool excited) {
    final int rings = excited ? 3 : 2;
    for (int k = 0; k < rings; k++) {
      final double speed = excited ? 0.85 : 0.45;
      final double frac = (elapsed * speed + k / rings) % 1;
      final double rad = r * (0.85 + frac * (excited ? 3.6 : 2.6));
      canvas.drawCircle(
        Offset(bob.dx, bob.dy + r * 0.35),
        rad,
        Paint()
          ..color = Colors.white
              .withValues(alpha: (1 - frac) * (excited ? 0.36 : 0.20))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
    if (excited) {
      // Churning foam patch where the fight is happening.
      canvas.drawOval(
        Rect.fromCenter(
          center: bob + Offset(0, r * 0.45),
          width: r * 3.6,
          height: r * 1.25,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.13),
      );
      final Paint arc = Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 2; i++) {
        final double a0 = elapsed * 1.6 + i * math.pi;
        canvas.drawArc(
          Rect.fromCenter(
            center: bob + Offset(0, r * 0.4),
            width: r * (3.0 + i * 1.3),
            height: r * (1.1 + i * 0.45),
          ),
          a0,
          1.1,
          false,
          arc,
        );
      }
    }
  }

  void _droplets(Canvas canvas, Offset origin, double t, double scale) {
    final Paint paint = Paint()..color = _paper;
    for (int i = 0; i < 12; i++) {
      final math.Random rnd = math.Random(977 + i * 131);
      final double ang = -math.pi / 2 + (rnd.nextDouble() - 0.5) * 2.1;
      final double spd = (46 + rnd.nextDouble() * 96) * scale;
      final Offset p = Offset(
        origin.dx + math.cos(ang) * spd * t,
        origin.dy + math.sin(ang) * spd * t + 150 * scale * t * t,
      );
      paint.color = _paper.withValues(alpha: (1 - t / 0.55) * 0.85);
      canvas.drawCircle(p, 1.7 * scale, paint);
    }
  }

  /// The rod comes in over Kai's shoulder from the top-right corner:
  /// cork grip, reel, a graphite blank that bows under load, guide
  /// rings, and the line running from the tip ring to the bobber —
  /// sagging at rest, taut and trembling as tension climbs.
  void _drawRodAndLine(Canvas canvas, Size size, Offset bob, double r) {
    final double w = size.width;
    final double h = size.height;
    final bool dipped = phase == _FishPhase.dipped;
    final bool reeling = phase == _FishPhase.reeling;

    final Offset butt = Offset(w * 0.99, -h * 0.015);
    Offset tip = Offset(w * 0.60, h * 0.13);
    if (dipped) {
      tip = Offset(w * 0.555, h * 0.20) +
          Offset(math.sin(elapsed * 31) * 1.2, 0);
    } else if (reeling) {
      final double pull = 0.14 * tension / 100;
      tip = tip + (bob - tip) * pull +
          Offset(math.sin(elapsed * 39) * 1.4 * tension / 100, 0);
    }
    final double bow = dipped
        ? h * 0.035
        : reeling
            ? h * (0.012 + 0.05 * tension / 100)
            : h * 0.006;
    final Offset mid = Offset(
      (butt.dx + tip.dx) / 2,
      (butt.dy + tip.dy) / 2 + bow,
    );

    // Blank: a tapered strip sampled along the bowed curve.
    const int segs = 14;
    final List<Offset> pts = <Offset>[];
    final List<Offset> left = <Offset>[];
    final List<Offset> right = <Offset>[];
    for (int i = 0; i <= segs; i++) {
      final double u = i / segs;
      final Offset p = _bez(butt, mid, tip, u);
      final Offset tan = _unit(_bezTan(butt, mid, tip, u));
      Offset n = Offset(-tan.dy, tan.dx);
      if (n.dy < 0) n = -n;
      final double hw = (w * 0.0135) * (1 - u) + (w * 0.0038) * u;
      pts.add(p);
      left.add(p + n * hw);
      right.add(p - n * hw);
    }
    final Path blank = Path()..moveTo(left.first.dx, left.first.dy);
    for (final Offset p in left.skip(1)) {
      blank.lineTo(p.dx, p.dy);
    }
    for (final Offset p in right.reversed) {
      blank.lineTo(p.dx, p.dy);
    }
    blank.close();
    canvas.drawPath(blank, Paint()..color = const Color(0xFF3D4E5E));
    // Lit top edge so the blank reads against dark water.
    final Path topEdge = Path()..moveTo(right.first.dx, right.first.dy);
    for (final Offset p in right.skip(1)) {
      topEdge.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      topEdge,
      Paint()
        ..color = const Color(0xFFD8DEE4).withValues(alpha: 0.28)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );

    // Cork grip over the butt section.
    final Path cork = Path();
    for (int i = 0; i <= 3; i++) {
      final double u = i / segs;
      final Offset p = _bez(butt, mid, tip, u);
      final Offset tan = _unit(_bezTan(butt, mid, tip, u));
      Offset n = Offset(-tan.dy, tan.dx);
      if (n.dy < 0) n = -n;
      final double hw = ((w * 0.0135) * (1 - u) + (w * 0.0038) * u) * 1.45;
      if (i == 0) {
        cork.moveTo((p + n * hw).dx, (p + n * hw).dy);
      } else {
        final Offset q = p + n * hw;
        cork.lineTo(q.dx, q.dy);
      }
      if (i == 3) {
        for (int j = 3; j >= 0; j--) {
          final double uu = j / segs;
          final Offset pp = _bez(butt, mid, tip, uu);
          final Offset tt = _unit(_bezTan(butt, mid, tip, uu));
          Offset nn = Offset(-tt.dy, tt.dx);
          if (nn.dy < 0) nn = -nn;
          final double hh =
              ((w * 0.0135) * (1 - uu) + (w * 0.0038) * uu) * 1.45;
          final Offset qq = pp - nn * hh;
          cork.lineTo(qq.dx, qq.dy);
        }
      }
    }
    cork.close();
    canvas.drawPath(cork, Paint()..color = const Color(0xFFD9B380));

    // Guide rings riding under the blank.
    final Paint guide = Paint()
      ..color = const Color(0xFFD8DEE4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (final (double, double) g in <(double, double)>[
      (0.45, 5.5),
      (0.65, 4.5),
      (0.82, 3.6),
    ]) {
      final Offset p = _bez(butt, mid, tip, g.$1);
      final Offset tan = _unit(_bezTan(butt, mid, tip, g.$1));
      Offset n = Offset(-tan.dy, tan.dx);
      if (n.dy < 0) n = -n;
      canvas.drawCircle(p + n * (w * 0.008), g.$2, guide);
    }

    // Reel at the grip's lower end.
    final Offset reelP = _bez(butt, mid, tip, 0.15);
    canvas.drawCircle(
      reelP,
      w * 0.025,
      Paint()..color = const Color(0xFF46586A),
    );
    canvas.drawCircle(
      reelP,
      w * 0.025,
      Paint()
        ..color = const Color(0xFF10161D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      reelP,
      w * 0.011,
      Paint()..color = const Color(0xFFC7A33B),
    );

    // Line: tip ring to bobber, sagging slack / taut under load.
    final Offset lineTop = bob + Offset(0, -r * 1.9);
    final double dist = (lineTop - tip).distance;
    final double sag = dipped
        ? dist * 0.03
        : reeling
            ? dist * 0.05
            : dist * 0.16;
    final double jitter =
        reeling ? math.sin(elapsed * 43) * 1.6 * tension / 100 : 0;
    final Offset ctrl = Offset(
      (tip.dx + lineTop.dx) / 2,
      (tip.dy + lineTop.dy) / 2 + sag + jitter,
    );
    final Path line = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, lineTop.dx, lineTop.dy);
    canvas.drawPath(
      line,
      Paint()
        ..color = (reeling && tension > 80)
            ? const Color(0xFFFFB4A2).withValues(alpha: 0.85)
            : _paper.withValues(alpha: 0.5)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      tip,
      2.2,
      Paint()
        ..color = const Color(0xFFD8DEE4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _drawCatchJump(
    Canvas canvas,
    Size size,
    Offset origin,
    String item,
    double age,
    double scale,
  ) {
    final double t = (age / 0.95).clamp(0.0, 1.0);
    final double w = size.width;
    final double h = size.height;
    Offset at(double tt) => Offset(
          origin.dx + w * 0.16 * (tt - 0.4),
          origin.dy - math.sin(tt * math.pi) * h * 0.18,
        );
    // Droplet trail behind the arc.
    for (int i = 1; i <= 4; i++) {
      final double tt = t - i * 0.09;
      if (tt < 0) continue;
      final Offset p = at(tt);
      canvas.drawCircle(
        p + Offset(0, 4 * i * scale),
        (2.4 - i * 0.35) * scale,
        Paint()..color = _paper.withValues(alpha: 0.55 - i * 0.1),
      );
    }
    final Offset pos = at(t);
    final double s = w * 0.052;
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate((t - 0.5) * 2.0);
    final Paint dark = Paint()
      ..color = const Color(0xFF10161D)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round;
    if (item == 'fish') {
      final Paint fill = Paint()..color = const Color(0xFF7FB4C7);
      final Path body = Path()
        ..moveTo(-s * 0.7, 0)
        ..quadraticBezierTo(0, -s * 0.62, s * 0.85, 0)
        ..quadraticBezierTo(0, s * 0.62, -s * 0.7, 0)
        ..close();
      final Path tail = Path()
        ..moveTo(-s * 0.66, 0)
        ..lineTo(-s * 1.18, -s * 0.44)
        ..lineTo(-s * 1.04, 0)
        ..lineTo(-s * 1.18, s * 0.44)
        ..close();
      canvas.drawPath(tail, fill);
      canvas.drawPath(tail, dark);
      canvas.drawPath(body, fill);
      canvas.drawPath(body, dark);
      canvas.drawCircle(Offset(s * 0.45, -s * 0.08), s * 0.09,
          Paint()..color = _paper);
      canvas.drawCircle(Offset(s * 0.45, -s * 0.08), s * 0.045,
          Paint()..color = const Color(0xFF10161D));
    } else if (item == 'boot') {
      final Path boot = Path()
        ..moveTo(-s * 0.30, -s * 0.62)
        ..lineTo(s * 0.08, -s * 0.62)
        ..lineTo(s * 0.08, s * 0.26)
        ..lineTo(s * 0.54, s * 0.26)
        ..lineTo(s * 0.54, s * 0.62)
        ..lineTo(-s * 0.30, s * 0.62)
        ..close();
      canvas.drawPath(boot, Paint()..color = const Color(0xFF8A6D4B));
      canvas.drawPath(boot, dark);
    } else if (item == 'key') {
      final Paint gold = Paint()..color = const Color(0xFFC7A33B);
      canvas.drawCircle(
        Offset(-s * 0.28, 0),
        s * 0.26,
        Paint()
          ..color = const Color(0xFFC7A33B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.16,
      );
      canvas.drawRect(
          Rect.fromLTWH(-s * 0.05, -s * 0.09, s * 0.60, s * 0.18), gold);
      canvas.drawRect(
          Rect.fromLTWH(s * 0.30, s * 0.09, s * 0.12, s * 0.22), gold);
      canvas.drawRect(
          Rect.fromLTWH(s * 0.46, s * 0.09, s * 0.12, s * 0.16), gold);
    } else {
      // Something shiny: a four-point sparkle.
      final Path star = Path();
      const List<Offset> pts = <Offset>[
        Offset(0, -0.62),
        Offset(0.14, -0.14),
        Offset(0.62, 0),
        Offset(0.14, 0.14),
        Offset(0, 0.62),
        Offset(-0.14, 0.14),
        Offset(-0.62, 0),
        Offset(-0.14, -0.14),
      ];
      for (int i = 0; i < pts.length; i++) {
        final Offset p = pts[i] * s;
        if (i == 0) {
          star.moveTo(p.dx, p.dy);
        } else {
          star.lineTo(p.dx, p.dy);
        }
      }
      star.close();
      canvas.drawPath(star, Paint()..color = const Color(0xFFFFE9B0));
      canvas.drawPath(star, dark);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FishingPainter old) =>
      old.elapsed != elapsed ||
      old.phase != phase ||
      old.reelDone != reelDone ||
      old.tension != tension ||
      old.shake != shake ||
      old.dipAge != dipAge ||
      old.splashAge != splashAge ||
      old.catchAge != catchAge ||
      old.caughtItem != caughtItem;
}
