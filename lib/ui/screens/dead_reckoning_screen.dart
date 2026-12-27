import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/app_localizations.dart';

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
      if (!mounted) return;
      setState(() {
        _crossingsDone = done;
        _storedWakes = wakes;
        _crossing = _layoutFor(done);
      });
    } catch (_) {
      // Unreadable prefs: sail with an empty chart book.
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
        return;
      }
    }
    if ((_boat - _kGoal).distance < 0.045) {
      _completeCrossing();
    }
  }

  void _completeCrossing() {
    _phase = _Phase.complete;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 16, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: _amber),
                    onPressed: () => Navigator.of(context).maybePop(),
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
        ),
      ),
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
        Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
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

/// The chart: dark water, graticule, tide chevrons, fog banks, rocks, the
/// chart-book wakes, the lighthouse with its turning beam, and Kai's boat.
class _ChartPainter extends CustomPainter {
  const _ChartPainter({
    required this.crossing,
    required this.storedWakes,
    required this.wake,
    required this.boat,
    required this.heading,
    required this.targetPoint,
    required this.elapsed,
  });

  final _Crossing crossing;
  final List<List<Offset>> storedWakes;
  final List<Offset> wake;
  final Offset boat;
  final double heading;
  final Offset? targetPoint;
  final double elapsed;

  Offset _px(Offset normalized, Size size) =>
      Offset(normalized.dx * size.width, normalized.dy * size.height);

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
    // Graticule.
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (int i = 1; i < 10; i++) {
      final double x = size.width * i / 10;
      final double y = size.height * i / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    _drawTide(canvas, size);
    _drawFog(canvas, size);
    _drawRocks(canvas, size);
    _drawStoredWakes(canvas, size);
    if (targetPoint != null) _drawHeadingGuide(canvas, size);
    _drawWake(canvas, size);
    _drawHarbor(canvas, size);
    _drawLighthouse(canvas, size);
    _drawBoat(canvas, size);
  }

  void _drawTide(Canvas canvas, Size size) {
    final Paint chevron = Paint()
      ..color = const Color(0xFF7FB4C7).withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final double arm = size.width * 0.016;
    for (double gx = 0.07; gx < 1; gx += 0.14) {
      for (double gy = 0.07; gy < 1; gy += 0.14) {
        final Offset c = _px(Offset(gx, gy), size);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(crossing.tideAngle);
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

  void _drawRocks(Canvas canvas, Size size) {
    for (final _Rock rock in crossing.rocks) {
      final Offset c = _px(rock.center, size);
      final double r = rock.radius * size.width;
      // Foam ring where the water breaks.
      canvas.drawCircle(
        c,
        r + 3,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF2A3540));
      canvas.drawCircle(
        c + Offset(-r * 0.25, -r * 0.25),
        r * 0.55,
        Paint()..color = const Color(0xFF3A4756),
      );
    }
  }

  void _drawStoredWakes(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = _amber.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final List<Offset> run in storedWakes) {
      if (run.length < 2) continue;
      final Path p = Path()..moveTo(_px(run.first, size).dx, _px(run.first, size).dy);
      for (final Offset pt in run) {
        final Offset q = _px(pt, size);
        p.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(p, paint);
    }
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

  void _drawBoat(Canvas canvas, Size size) {
    final Offset c = _px(boat, size);
    final double u = size.width * 0.020; // boat unit
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(heading);
    final Path hull = Path()
      ..moveTo(u * 1.5, 0)
      ..lineTo(-u * 1.1, u * 0.75)
      ..lineTo(-u * 0.65, 0)
      ..lineTo(-u * 1.1, -u * 0.75)
      ..close();
    canvas.drawPath(hull, Paint()..color = _amber);
    canvas.drawPath(
      hull,
      Paint()
        ..color = const Color(0xFF14100A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawCircle(Offset.zero, u * 0.22, Paint()..color = const Color(0xFF14100A));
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
      old.elapsed != elapsed;
}
