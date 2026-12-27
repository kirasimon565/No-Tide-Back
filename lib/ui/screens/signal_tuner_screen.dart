import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/signal_tuner_math.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/language_provider.dart';
import '../../services/audio_service.dart';
import '../widgets/common_widgets.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/store_modal_sheet.dart';

/// The Episode 2 Signal Tuner (spec §5): dual-axis phase alignment.
///
/// Two sine waves — the target (red, drifting) and yours (green). Left stick
/// sets frequency, right stick amplitude; because your phase advances at
/// your own frequency, nudging frequency walks the phase in and out of
/// alignment, so timing is a third thing you steer with the sticks you have.
/// Hold a perfect match 3 continuous seconds while everything moves to win.
/// Three failed TRANSMITs lock the tool for 10 seconds with a harsh buzz.
///
/// Episode 1's `difficulty="easy"` keeps the legacy alignment grid in
/// `HackingToolScreen` (see its routing note); medium/hard and `ep2_*`
/// puzzles land here. Outcome wiring (`resolvePuzzle`, auto-bypass) is
/// deliberately identical to the legacy tool so `@custom` cannot tell.
class SignalTunerScreen extends ConsumerStatefulWidget {
  const SignalTunerScreen({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    this.manual = false,
    super.key,
  });

  final String puzzleId;
  final String difficulty;
  final String targetFile;
  final bool manual;

  @override
  ConsumerState<SignalTunerScreen> createState() => _SignalTunerScreenState();
}

class _SignalTunerScreenState extends ConsumerState<SignalTunerScreen>
    with SingleTickerProviderStateMixin {
  final math.Random _random = math.Random();
  final List<String> _log = <String>[];

  late final double _tolerance = SignalTunerMath.toleranceFor(widget.difficulty);
  late final double _drift = SignalTunerMath.driftFor(widget.difficulty);

  double _targetFrequency = 2.2;
  double _targetAmplitude = 0.6;
  double _playerPhase = 0;
  double _targetPhase = 0;

  Offset _leftStick = const Offset(-0.7, 0.1);
  Offset _rightStick = const Offset(0.3, -0.4);

  double _holdSeconds = 0;
  double _error = 1;
  double _elapsed = 0;
  int _secondsLeft = 90;
  int _fails = 0;
  double _lockoutLeft = 0;
  bool _finished = false;
  bool _succeeded = false;
  bool _bypassed = false;
  bool _charging = false;
  double _lastAudioAt = 0;

  // Captured in initState: `ref` is not safe to read inside dispose().
  late final AudioService _audio;
  late final AnimationController _ticker = AnimationController(
    vsync: this,
    duration: const Duration(days: 1),
  );

  Duration _lastTick = Duration.zero;

  double get _playerFrequency => SignalTunerMath.frequencyForStickX(_leftStick.dx);
  double get _playerAmplitude => SignalTunerMath.amplitudeForStickY(_rightStick.dy);
  bool get _locked => _lockoutLeft > 0;
  double get _clarity => SignalTunerMath.clarity(_error, _tolerance);

  @override
  void initState() {
    super.initState();
    _secondsLeft = SignalTunerMath.secondsFor(widget.difficulty);
    _targetFrequency =
        SignalTunerMath.minFrequency + _random.nextDouble() * 2.0;
    _targetAmplitude =
        SignalTunerMath.minAmplitude + _random.nextDouble() * 0.6;
    _targetPhase = _random.nextDouble() * math.pi * 2;
    _playerPhase = _targetPhase + 1.8; // never start aligned
    // initState cannot touch inherited widgets, so the seed lines resolve
    // through the language provider rather than the context.
    final AppLocalizations l10n =
        AppLocalizations.forLocale(ref.read(languageProvider));
    _log.addAll(<String>[
      l10n.tf('tool.log_target', <String, Object?>{
        'file': widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile,
      }),
      l10n.t('sig.log_match'),
      l10n.t('sig.log_nudge'),
      l10n.t('sig.log_lockout'),
    ]);
    _audio = ref.read(audioServiceProvider);
    _ticker.addListener(_onTick);
    _ticker.repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateAudio(force: true));
  }

  @override
  void dispose() {
    _ticker.removeListener(_onTick);
    _ticker.dispose();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    super.dispose();
  }

  void _onTick() {
    final Duration now = _ticker.lastElapsedDuration ?? Duration.zero;
    final double dt = (now - _lastTick).inMicroseconds / 1e6;
    _lastTick = now;
    if (dt <= 0 || dt > 0.25) return;
    if (!mounted || _finished) return;

    _elapsed += dt;
    if (_locked) {
      _lockoutLeft = math.max(0, _lockoutLeft - dt);
      if (_lockoutLeft == 0) {
        setState(() => _log.add(context.tr('sig.log_unlocked')));
      }
    } else {
      _secondsLeft = SignalTunerMath.secondsFor(widget.difficulty) - _elapsed.floor();
      if (_secondsLeft <= 0) {
        _finish(success: false);
        return;
      }
    }

    // Phase advance is proportional to frequency (see SignalTunerMath):
    // equal frequencies freeze the offset, a nudge walks it.
    const double baseRate = 2.1;
    _targetPhase += (_targetFrequency * baseRate +
            _drift * math.sin(_elapsed * 0.7)) *
        dt;
    _playerPhase += _playerFrequency * baseRate * dt;

    _error = SignalTunerMath.error(
      targetFrequency: _targetFrequency,
      playerFrequency: _playerFrequency,
      targetAmplitude: _targetAmplitude,
      playerAmplitude: _playerAmplitude,
      targetPhase: _targetPhase,
      playerPhase: _playerPhase,
    );

    if (!_locked && _error <= _tolerance) {
      _holdSeconds += dt;
      if (_holdSeconds >= SignalTunerMath.holdSecondsToWin) {
        _finish(success: true);
        return;
      }
    } else {
      _holdSeconds = 0;
    }

    _updateAudio();
    setState(() {});
  }

  /// Static down / tone up as clarity rises (spec §5 feedback loop). The
  /// spec's "faint voice" has no voice asset in the Ep2 bundle, so the tone
  /// carries that role; the mapping is documented in the design doc.
  void _updateAudio({bool force = false}) {
    if (!AudioService.canUsePlatform) return;
    if (!force && _elapsed - _lastAudioAt < 0.12) return;
    _lastAudioAt = _elapsed;
    final AudioService audio = ref.read(audioServiceProvider);
    final double clarity = _clarity;
    unawaited(audio.playLoop('static_glitch.mp3', volume: (1 - clarity) * 0.75));
    unawaited(audio.playLoop2('tuner_tone.wav', volume: clarity * 0.5));
  }

  void _transmit() {
    if (_finished || _locked) return;
    if (_error <= _tolerance) {
      setState(() => _log.add(context.tr('sig.log_locked_hold')));
      unawaited(ref.read(hapticsServiceProvider).vibrate('double'));
      return;
    }
    unawaited(ref.read(audioServiceProvider).playSfx('hack_fail.mp3'));
    unawaited(ref.read(hapticsServiceProvider).vibrate('error'));
    setState(() {
      _fails++;
      // '>!' marks a warning line for the log's styling (see _Log).
      _log.add(
        '>!${context.l10n.tf('sig.log_bad_transmit', <String, Object?>{'a': _fails, 'b': SignalTunerMath.failsBeforeLockout, 'pct': (_error * 100).round()})}',
      );
      if (_fails >= SignalTunerMath.failsBeforeLockout) {
        _fails = 0;
        _lockoutLeft = SignalTunerMath.lockoutSeconds;
        _holdSeconds = 0;
        _log.add('>!${context.tr('sig.log_connection_lost')}');
      }
    });
  }

  void _finish({required bool success, bool bypass = false, bool abandoned = false}) {
    if (_finished) {
      if (abandoned && mounted) Navigator.of(context).pop();
      return;
    }
    setState(() {
      _finished = true;
      _succeeded = success;
      _bypassed = bypass;
    });
    _ticker.stop();
    if (AudioService.canUsePlatform) {
      unawaited(_audio.stopLoop());
      unawaited(_audio.stopLoop2());
    }
    if (!abandoned) {
      if (success) {
        unawaited(_audio.playSfx('hack_success.mp3'));
        unawaited(ref.read(hapticsServiceProvider).vibrate('double'));
      } else {
        unawaited(_audio.playSfx('hack_fail.mp3'));
        unawaited(ref.read(hapticsServiceProvider).vibrate('error'));
      }
    }
    if (!widget.manual) {
      final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
      if (abandoned) {
        notifier.abandonPuzzle();
      } else {
        notifier.resolvePuzzle(success ? 'success' : 'fail');
      }
    }
    if (abandoned && mounted) Navigator.of(context).pop();
  }

  Future<void> _autoBypass() async {
    if (_charging || _finished) return;
    _charging = true;
    try {
      final bool? unlocked =
          await ref.read(economyProvider.notifier).unlockPremiumAction(10);
      if (!mounted) return;
      if (unlocked == true) {
        _finish(success: true, bypass: true);
        return;
      }
      if (unlocked == null) {
        final PlayerEconomyState economy = ref.read(economyProvider);
        final String message = economy.lastErrorKey != null
            ? context.tr(economy.lastErrorKey!)
            : (economy.lastError ?? context.tr('economy.signin_reconnect'));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      await showStoreModalSheet(context, missingCoins: 10);
    } finally {
      _charging = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final String autoLabel = economy.multimediaUnlocked
        ? (StoreSkus.paidEconomyEnabled
            ? context.tr('tool.auto_free')
            : context.tr('tool.auto_included'))
        : context.tr('tool.auto_coins');
    final Color waveColor = _waveColor();

    return PopScope(
      canPop: _finished,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _finish(success: false, abandoned: true);
      },
      child: Scaffold(
        backgroundColor: AppColors.bgVoid,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Image.asset(
                AssetCatalog.hackingBackground,
                fit: BoxFit.cover,
                opacity: const AlwaysStoppedAnimation<double>(0.18),
                errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                    const ColoredBox(color: AppColors.bgVoid),
              ),
            ),
            const Positioned.fill(child: ScanlineOverlay(opacity: 0.06)),
            SafeArea(
              child: Column(
                children: <Widget>[
                  NtbStatusBar(
                    game: ref.watch(gameStateProvider)),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                'SIGNAL TUNER · ${widget.difficulty.toUpperCase()} · DUAL-AXIS PHASE LOCK',
                                style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                              ),
                            ),
                            // The abandon (spec §1: the close left the status
                            // bar; a modal tuner must still be walkable-away).
                            GestureDetector(
                              onTap: () {
                                unawaited(ref.read(hapticsServiceProvider).closeThud());
                                _finish(success: false, abandoned: true);
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                child: Text(
                                  context.tr('sig.abandon'),
                                  style: TextStyle(
                                    fontFamily: 'JetBrainsMono',
                                    fontSize: 11,
                                    letterSpacing: 1.6,
                                    color: Color(0xFF636366),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.targetFile.isEmpty
                              ? 'unknown.bin'
                              : widget.targetFile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.scriptBody.copyWith(fontSize: 18),
                        ),
                        const SizedBox(height: 12),
                        if (!_finished) ...<Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  _locked
                                      ? context.tr('signal.relay_locked')
                                      : _error <= _tolerance
                                          ? context.l10n.tf(
                                              'signal.hold',
                                              <String, Object?>{
                                                'held': context.l10n
                                                    .formatDecimal(
                                                        _holdSeconds, 1),
                                                'total': context.l10n
                                                    .formatDecimal(3.0, 1),
                                              },
                                            )
                                          : context.l10n.tf(
                                              'signal.sweeping',
                                              <String, Object?>{
                                                'pct': context.l10n
                                                    .formatNumber(
                                                        (_error * 100)
                                                            .round()),
                                              },
                                            ),
                                  style: AppTypography.scriptCaption.copyWith(
                                    fontSize: 14,
                                    color: _locked || _error > _tolerance
                                        ? AppColors.accentCrimson
                                        : AppColors.accentSuccess,
                                  ),
                                ),
                              ),
                              Text(
                                '$_secondsLeft s',
                                style: AppTypography.scriptCaption.copyWith(
                                  fontSize: 14,
                                  color: _secondsLeft <= 10
                                      ? AppColors.accentCrimson
                                      : AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          // Hold progress as a ruled fill.
                          LayoutBuilder(
                            builder: (BuildContext context, BoxConstraints c) {
                              return Stack(
                                children: <Widget>[
                                  Container(height: 3, color: AppColors.divider),
                                  Container(
                                    height: 3,
                                    width: c.maxWidth *
                                        (_holdSeconds /
                                                SignalTunerMath.holdSecondsToWin)
                                            .clamp(0.0, 1.0)
                                            .toDouble(),
                                    color: AppColors.accentSuccess,
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          Container(
                            height: 190,
                            decoration: BoxDecoration(
                              color: const Color(0xFF11161C),
                              border: Border.all(
                                  color: AppColors.divider, width: 0.8),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                CustomPaint(
                                  painter: _DualWavePainter(
                                    targetFrequency: _targetFrequency,
                                    targetAmplitude: _targetAmplitude,
                                    targetPhase: _targetPhase,
                                    playerFrequency: _playerFrequency,
                                    playerAmplitude: _playerAmplitude,
                                    playerPhase: _playerPhase,
                                    errorValue: _error,
                                    waveColor: waveColor,
                                    timeSeed: (_elapsed * 24).floor(),
                                    locked: _locked,
                                  ),
                                ),
                                if (_locked)
                                  Center(
                                    child: Text(
                                      'STATIC\n${_lockoutLeft.ceil()}s',
                                      textAlign: TextAlign.center,
                                      style: AppTypography.scriptCaption.copyWith(
                                        fontSize: 16,
                                        color: AppColors.accentCrimson,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.tr('sig.hint_target'),
                            style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: _StickPad(
                                  label: context.tr('sig.frequency'),
                                  value: _leftStick,
                                  enabled: !_locked,
                                  onChanged: (Offset v) =>
                                      setState(() => _leftStick = v),
                                ),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                child: _StickPad(
                                  label: context.tr('sig.amplitude'),
                                  value: _rightStick,
                                  enabled: !_locked,
                                  onChanged: (Offset v) =>
                                      setState(() => _rightStick = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: _transmit,
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: _error <= _tolerance && !_locked
                                      ? AppColors.accentSuccess
                                      : AppColors.accentCrimson.withValues(alpha: 0.7),
                                  width: 1,
                                ),
                                color: _error <= _tolerance && !_locked
                                    ? AppColors.accentSuccess.withValues(alpha: 0.12)
                                    : Colors.transparent,
                              ),
                              child: Text(
                                _locked
                                    ? context.tr('signal.relay_locked')
                                    : context.tr('sig.transmit'),
                                style: AppTypography.button.copyWith(
                                  color: _error <= _tolerance && !_locked
                                      ? AppColors.accentSuccess
                                      : AppColors.accentCrimson,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _Log(lines: _log),
                          const SizedBox(height: 12),
                          _BypassLine(label: autoLabel, onTap: _autoBypass),
                          const SizedBox(height: 8),
                          Center(
                            child: GestureDetector(
                              onTap: () => _finish(success: false),
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Text(
                                  context.tr('tool.abort'),
                                  style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                                ),
                              ),
                            ),
                          ),
                        ] else ...<Widget>[
                          _ResultBlock(
                            success: _succeeded,
                            bypassed: _bypassed,
                            onReveal: _succeeded && widget.targetFile.isNotEmpty
                                ? () => showMediaViewer(
                                      context,
                                      fileName: widget.targetFile,
                                      imagePath: AssetCatalog.resolve(widget.targetFile),
                                      title: context.tr('sig.decrypted_packet'),
                                      tag: context.tr('hack.evidence'),
                                    )
                                : null,
                            onReturn: () {
                              if (mounted) Navigator.of(context).pop();
                            },
                          ),
                          const SizedBox(height: 14),
                          _Log(lines: _log),
                        ],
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

  Color _waveColor() {
    final double c = _clarity;
    if (c < 0.45) return AppColors.accentCrimson;
    if (c < 0.85) return AppColors.accentPremium;
    return const Color(0xFF3FB96B);
  }
}

/// One virtual thumb-stick. Position latched (release keeps the value) so a
/// perfect match can be *held* two-handed; each pad owns a [Listener], so
/// two thumbs drive both sticks at once.
class _StickPad extends StatelessWidget {
  const _StickPad({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;

  /// −1…1 on both axes.
  final Offset value;
  final bool enabled;
  final ValueChanged<Offset> onChanged;

  void _seek(Offset local, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 10;
    Offset v = (local - center) / radius.clamp(1, 9999);
    final double len = v.distance;
    if (len > 1) v = v / len;
    onChanged(Offset(v.dx.clamp(-1, 1).toDouble(), v.dy.clamp(-1, 1).toDouble()));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Size size = Size(constraints.maxWidth, 118);
            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: enabled
                  ? (PointerDownEvent e) => _seek(e.localPosition, size)
                  : null,
              onPointerMove: enabled
                  ? (PointerMoveEvent e) => _seek(e.localPosition, size)
                  : null,
              child: Container(
                width: size.width,
                height: size.height,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF11161C),
                  border: Border.all(
                    color: enabled ? AppColors.divider : AppColors.accentCrimson,
                    width: 1,
                  ),
                ),
                child: CustomPaint(
                  painter: _StickPainter(
                    value: value,
                    enabled: enabled,
                    label: label,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: AppTypography.scriptCaption.copyWith(fontSize: 12),
        ),
      ],
    );
  }
}

class _StickPainter extends CustomPainter {
  const _StickPainter({required this.value, required this.enabled, required this.label});

  final Offset value;
  final bool enabled;
  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 10;
    final Paint grid = Paint()
      ..color = AppColors.divider.withValues(alpha: 0.6)
      ..strokeWidth = 0.8;
    canvas.drawLine(
        Offset(center.dx - radius, center.dy), Offset(center.dx + radius, center.dy), grid);
    canvas.drawLine(
        Offset(center.dx, center.dy - radius), Offset(center.dx, center.dy + radius), grid);
    final Color ink = enabled ? AppColors.accentTide : AppColors.accentCrimson;
    final Offset thumb = center + Offset(value.dx * radius, value.dy * radius);
    canvas.drawLine(
      center,
      thumb,
      Paint()
        ..color = ink.withValues(alpha: 0.6)
        ..strokeWidth = 1.4,
    );
    canvas.drawCircle(
      thumb,
      17,
      Paint()
        ..color = ink.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      thumb,
      17,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(thumb, 4, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_StickPainter old) =>
      old.value != value || old.enabled != enabled || old.label != label;
}

class _DualWavePainter extends CustomPainter {
  const _DualWavePainter({
    required this.targetFrequency,
    required this.targetAmplitude,
    required this.targetPhase,
    required this.playerFrequency,
    required this.playerAmplitude,
    required this.playerPhase,
    required this.errorValue,
    required this.waveColor,
    required this.timeSeed,
    required this.locked,
  });

  final double targetFrequency;
  final double targetAmplitude;
  final double targetPhase;
  final double playerFrequency;
  final double playerAmplitude;
  final double playerPhase;
  final double errorValue;
  final Color waveColor;
  final int timeSeed;
  final bool locked;

  Path _wave(Size size, double frequency, double amplitude, double phase,
      {double jagged = 0}) {
    final double mid = size.height / 2;
    final double ampPx = amplitude * (size.height / 2 - 10);
    final math.Random rng = math.Random(timeSeed * 7919 + frequency.hashCode);
    final Path path = Path();
    bool first = true;
    for (double x = 0; x <= size.width; x += 3) {
      final double nx = x / size.width;
      double y = mid +
          math.sin(2 * math.pi * frequency * nx + phase) * ampPx;
      if (jagged > 0) {
        y += (rng.nextDouble() - 0.5) * 2 * jagged * errorValue * 22;
      }
      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Target: static red shape (spec §5).
    canvas.drawPath(
      _wave(size, targetFrequency, targetAmplitude, targetPhase),
      Paint()
        ..color = AppColors.accentEye.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    // Player: jagged red far away, smooth yellow near, clean green locked.
    canvas.drawPath(
      _wave(size, playerFrequency, playerAmplitude, playerPhase,
          jagged: locked ? 1.6 : 1),
      Paint()
        ..color = waveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1,
    );
    // Centre rule.
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      Paint()
        ..color = AppColors.divider.withValues(alpha: 0.5)
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(_DualWavePainter old) =>
      old.targetPhase != targetPhase ||
      old.playerPhase != playerPhase ||
      old.playerFrequency != playerFrequency ||
      old.playerAmplitude != playerAmplitude ||
      old.targetFrequency != targetFrequency ||
      old.targetAmplitude != targetAmplitude ||
      old.waveColor != waveColor ||
      old.timeSeed != timeSeed ||
      old.locked != locked;
}

class _Log extends StatelessWidget {
  const _Log({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 104),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider.withValues(alpha: 0.5))),
      ),
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.only(top: 6),
        itemCount: lines.length,
        itemBuilder: (BuildContext context, int index) {
          final String line = lines[lines.length - 1 - index];
          final bool warn = line.startsWith('>!');
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              line.replaceFirst(RegExp(r'^>!?\s*>?\s*'), '').trim(),
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 14,
                height: 1.3,
                color: warn ? AppColors.accentCrimson : AppColors.textSecondary,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BypassLine extends StatelessWidget {
  const _BypassLine({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
                color: AppColors.accentPremium.withValues(alpha: 0.35), width: 0.8),
          ),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.monetization_on_outlined,
                size: 16, color: AppColors.accentPremium),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTypography.scriptBody.copyWith(
                    fontSize: 18, color: AppColors.textPrimary),
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                size: 15, color: AppColors.accentPremium),
          ],
        ),
      ),
    );
  }
}

class _ResultBlock extends StatelessWidget {
  const _ResultBlock({
    required this.success,
    required this.bypassed,
    required this.onReturn,
    this.onReveal,
  });

  final bool success;
  final bool bypassed;
  final VoidCallback onReturn;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final Color accent = success ? AppColors.accentSuccess : AppColors.accentCrimson;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          bypassed
              ? context.tr('sig.forced_open')
              : success
                  ? context.tr('sig.outcome_locked')
                  : context.tr('sig.outcome_degraded'),
          style: AppTypography.scriptHeading.copyWith(fontSize: 22, color: accent),
        ),
        const SizedBox(height: 6),
        Text(
          bypassed
              ? context.tr('sig.prose_forced')
              : success
                  ? context.tr('sig.prose_success')
                  : context.tr('sig.prose_failed'),
          style: AppTypography.scriptBody.copyWith(fontSize: 17, height: 1.4),
        ),
        const SizedBox(height: 14),
        if (onReveal != null)
          _BypassLine(label: context.tr('sig.look_at_packet'), onTap: onReveal!),
        _BypassLine(label: context.tr('common.back_to_conversation'), onTap: onReturn),
      ],
    );
  }
}
