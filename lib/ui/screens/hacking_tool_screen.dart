import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/store_modal_sheet.dart';

/// Screen 6 — Hacking & Decryption Tool.
///
/// Launched either by `@custom action="launch_hacking_tool"` (script pause) or
/// by tapping an encrypted attachment. The signal-alignment puzzle scales with
/// the script's `difficulty`, and the auto-bypass button follows the two-way
/// unlock rule (free with the Multimedia Package, otherwise coins).
class HackingToolScreen extends ConsumerStatefulWidget {
  const HackingToolScreen({
    required this.puzzleId,
    required this.difficulty,
    required this.targetFile,
    this.manual = false,
    super.key,
  });

  final String puzzleId;
  final String difficulty;
  final String targetFile;

  /// Manual runs (from the inbox dock) never resume the script.
  final bool manual;

  @override
  ConsumerState<HackingToolScreen> createState() => _HackingToolScreenState();
}

class _HackingToolScreenState extends ConsumerState<HackingToolScreen> {
  final List<String> _log = <String>[];
  final math.Random _random = math.Random();

  int _nodes = 6;
  int _matched = 0;
  int _secondsLeft = 45;
  Timer? _timer;
  bool _finished = false;
  bool _succeeded = false;
  double _progress = 0;

  // The alignment target and the player's current offset (0..100).
  double _target = 50;
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    _configureForDifficulty();
    _seedLog();
    _startTimer();
  }

  void _configureForDifficulty() {
    switch (widget.difficulty.toLowerCase()) {
      case 'hard':
        _nodes = 10;
        _secondsLeft = 35;
        break;
      case 'medium':
        _nodes = 8;
        _secondsLeft = 40;
        break;
      default:
        _nodes = 6;
        _secondsLeft = 45;
    }
    _target = 20 + _random.nextDouble() * 60;
    _offset = _random.nextDouble() * 100;
  }

  void _seedLog() {
    _log.addAll(<String>[
      '> target aquired: ${widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile}',
      '> jammer interference: ${70 + _random.nextInt(20)}%',
      '> loading frame 01 of 04...',
      '> frame 02 is toast. frame 03 looks fixable.',
      '> align the relay to the carrier frequency to rebuild pixels.',
    ]);
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted || _finished) return;
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) {
          _finish(success: false);
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish({
    required bool success,
    bool bypass = false,
    bool abandoned = false,
  }) {
    if (_finished) {
      // Already resolved (or abandoned): let a second pop through.
      if (abandoned) setState(() => _finished = true);
      return;
    }
    setState(() {
      _finished = true;
      _succeeded = success;
    });
    _timer?.cancel();

    if (!abandoned) {
      if (success) {
        ref.read(audioServiceProvider).playSfx('hack_success.mp3');
        ref.read(hapticsServiceProvider).vibrate('double');
      } else {
        ref.read(audioServiceProvider).playSfx('hack_fail.mp3');
        ref.read(hapticsServiceProvider).vibrate('error');
      }
    }

    if (!widget.manual) {
      final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
      // An abandon after the puzzle already resolved has nothing to report.
      if (abandoned) {
        notifier.abandonPuzzle();
      } else {
        notifier.resolvePuzzle(success ? 'success' : 'fail');
      }
    }

    if (abandoned) {
      // Nothing to read: the player already asked to leave.
      if (mounted) Navigator.of(context).pop();
      return;
    }

    if (mounted) {
      Future<void>.delayed(const Duration(milliseconds: 650), () {
        if (!mounted) return;
        Navigator.of(context).pop();
      });
    }
  }

  void _tryMatch() {
    if (_finished) return;
    final double delta = (_offset - _target).abs();
    if (delta <= 6) {
      setState(() {
        _matched++;
        _progress = _matched / _nodes;
        _target = 10 + _random.nextDouble() * 80;
        if (_matched >= _nodes) {
          _finish(success: true);
        }
      });
    } else {
      setState(() {
        _matched = math.max(0, _matched - 1);
        _progress = _matched / _nodes;
        _secondsLeft = math.max(1, _secondsLeft - 2);
        _log.add('> misalignment. signal drift -2s.');
      });
    }
  }

  Future<void> _autoBypass() async {
    final PlayerEconomyState economy = ref.read(economyProvider);
    if (economy.multimediaUnlocked) {
      _finish(success: true, bypass: true);
      return;
    }
    final bool spent =
        await ref.read(economyProvider.notifier).unlockPremiumAction(10);
    if (!mounted) return;
    if (spent) {
      _finish(success: true, bypass: true);
      return;
    }
    await showStoreModalSheet(context, missingCoins: 10);
    if (!mounted) return;
    final PlayerEconomyState after = ref.read(economyProvider);
    if (after.multimediaUnlocked || after.coins >= 10) {
      final bool retry =
          await ref.read(economyProvider.notifier).unlockPremiumAction(10);
      if (retry && mounted) _finish(success: true, bypass: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PlayerEconomyState economy = ref.watch(economyProvider);

    return PopScope(
      // The script is parked waiting for an answer. Leaving by any route —
      // system back, a nav reset, the swipe gesture — has to report one, or the
      // story stays paused forever.
      canPop: false,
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
              opacity: const AlwaysStoppedAnimation<double>(0.22),
              errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                  const ColoredBox(color: AppColors.bgVoid),
            ),
          ),
          const Positioned.fill(child: ScanlineOverlay(opacity: 0.06)),
          SafeArea(
            child: Column(
              children: <Widget>[
                // The masthead is the same sheet the dossiers use: the tool is
                // something B.H. left running, not a different app.
                SizedBox(
                  width: double.infinity,
                  child: DossierHeader(
                    name: 'Decryption',
                    pronouns: widget.targetFile.isEmpty
                        ? 'unknown file'
                        : widget.targetFile,
                    initials: 'BH',
                    avatarSize: 68,
                    bandHeight: 104,
                    accent: _succeeded
                        ? AppColors.accentSuccess
                        : AppColors.accentTide,
                    trailing: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Center(
                        child: Text(
                          '$_secondsLeft s',
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 18,
                            color: _secondsLeft <= 10
                                ? AppColors.accentCrimson
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(26, 0, 26, 24),
                    children: <Widget>[
                      Text(
                        'B.H. RELAY TOOL · ${widget.difficulty.toUpperCase()} '
                        '· FRAME 03 OF 04',
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            'frame reconstruction',
                            style:
                                AppTypography.scriptBody.copyWith(fontSize: 18),
                          ),
                          const Spacer(),
                          Text(
                            '${(_progress * 100).round()}%',
                            style: AppTypography.scriptCaption.copyWith(
                              fontSize: 16,
                              color: _succeeded
                                  ? AppColors.accentSuccess
                                  : AppColors.accentTide,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      // A ruled fill, not a download bar.
                      LayoutBuilder(
                        builder: (BuildContext context, BoxConstraints c) {
                          return Stack(
                            children: <Widget>[
                              Container(
                                height: 3,
                                color: AppColors.divider
                                    .withValues(alpha: 0.55),
                              ),
                              Container(
                                height: 3,
                                width: c.maxWidth *
                                    _progress.clamp(0.0, 1.0).toDouble(),
                                color: _succeeded
                                    ? AppColors.accentSuccess
                                    : AppColors.accentTide,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _TerminalLog(lines: _log),
                      const SizedBox(height: 18),
                      if (!_finished) ...<Widget>[
                        Text(
                          'relay alignment',
                          style: AppTypography.scriptHeading.copyWith(
                            fontSize: 24,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'drag the carrier until the wave peaks line up, '
                          'then lock it.',
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _AlignmentGrid(
                          nodes: _nodes,
                          matched: _matched,
                          offset: _offset,
                          target: _target,
                          onChanged: (double value) =>
                              setState(() => _offset = value),
                        ),
                        const SizedBox(height: 14),
                        _InkAction(
                          label: 'Lock frequency',
                          icon: Icons.bolt_rounded,
                          accent: AppColors.accentTide,
                          onTap: _tryMatch,
                        ),
                        const SizedBox(height: 4),
                        _InkAction(
                          label: economy.multimediaUnlocked
                              ? 'Auto-decrypt · free with the pack'
                              : 'Auto-decrypt · 10 coins',
                          icon: economy.multimediaUnlocked
                              ? Icons.workspace_premium_rounded
                              : Icons.monetization_on_outlined,
                          accent: AppColors.accentPremium,
                          onTap: _autoBypass,
                        ),
                        const SizedBox(height: 10),
                        Center(
                          child: GestureDetector(
                            onTap: () => _finish(success: false),
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                'abort · leave it scrambled',
                                style: AppTypography.scriptCaption.copyWith(
                                  fontSize: 15,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ] else
                        _ResultPanel(
                          success: _succeeded,
                          onReveal: _succeeded
                              ? () => showMediaViewer(
                                    context,
                                    imagePath:
                                        'assets/images/evidence/img_hack1_decrypted_frame.jpg',
                                    title: 'Decrypted frame 03/04',
                                    description:
                                        'Night vision frame: biohazard crate, someone strapped '
                                        'to a gurney, and a woman in a black jacket at the keypad.',
                                    tag: 'EVIDENCE',
                                  )
                              : null,
                          onReturn: () => Navigator.of(context).pop(),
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
    );
  }
}

/// A hand-written action line: icon, word in the player's voice, rule under it.
class _InkAction extends StatelessWidget {
  const _InkAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.accent = AppColors.accentTide,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color accent;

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
              color: accent.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 16, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTypography.scriptBody.copyWith(
                  fontSize: 19,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 15, color: accent),
          ],
        ),
      ),
    );
  }
}

class _TerminalLog extends StatelessWidget {
  const _TerminalLog({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    // The readout is written down as it comes in, on ruled lines — the same
    // hand that writes the captions, because it is the same phone.
    return Container(
      padding: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.divider.withValues(alpha: 0.5)),
        ),
      ),
      constraints: const BoxConstraints(maxHeight: 150),
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.only(top: 6),
        itemCount: lines.length,
        itemBuilder: (BuildContext context, int index) {
          final String line = lines[lines.length - 1 - index];
          final String text =
              line.replaceFirst(RegExp(r'^>\s*'), '').trim();
          final bool warning =
              line.contains('⚠') || line.contains('misalignment');
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              text,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 15,
                height: 1.3,
                color: warning
                    ? AppColors.accentCrimson
                    : AppColors.textSecondary,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AlignmentGrid extends StatelessWidget {
  const _AlignmentGrid({
    required this.nodes,
    required this.matched,
    required this.offset,
    required this.target,
    required this.onChanged,
  });

  final int nodes;
  final int matched;
  final double offset;
  final double target;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final double delta = (offset - target).abs();
    final bool aligned = delta <= 6;

    return Container(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 2),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: aligned
                ? AppColors.accentSuccess.withValues(alpha: 0.6)
                : AppColors.divider.withValues(alpha: 0.5),
            width: 0.8,
          ),
          bottom: BorderSide(
            color: aligned
                ? AppColors.accentSuccess.withValues(alpha: 0.6)
                : AppColors.divider.withValues(alpha: 0.5),
            width: 0.8,
          ),
        ),
      ),
      child: Column(
        children: <Widget>[
          // Tallies, like the trust marks on the report: one tick per node.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List<Widget>.generate(nodes, (int index) {
              final bool done = index < matched;
              return Container(
                width: 3,
                height: 15,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: done
                    ? AppColors.accentSuccess
                    : AppColors.divider.withValues(alpha: 0.8),
              );
            }),
          ),
          const SizedBox(height: 16),
          // The carrier wave with the hidden frequency marker.
          SizedBox(
            height: 54,
            child: CustomPaint(
              painter: _WaveformPainter(
                target: target,
                offset: offset,
                aligned: aligned,
              ),
              size: const Size(double.infinity, 54),
            ),
          ),
          Slider(
            value: offset.clamp(0.0, 100.0).toDouble(),
            onChanged: onChanged,
            activeColor: aligned ? AppColors.accentSuccess : AppColors.accentTide,
            inactiveColor: AppColors.surfaceElevated,
          ),
          Text(
            aligned
                ? 'carrier locked — lock it now'
                : 'searching for the carrier…',
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 15,
              color: aligned ? AppColors.accentSuccess : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.target,
    required this.offset,
    required this.aligned,
  });

  final double target;
  final double offset;
  final bool aligned;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = aligned
          ? AppColors.accentSuccess.withValues(alpha: 0.9)
          : AppColors.accentTide.withValues(alpha: 0.75);

    final Path path = Path();
    for (double x = 0; x <= size.width; x += 3) {
      final double phase = (x / size.width) * math.pi * 6;
      final double amplitude = 12 *
          (1 - (x / size.width - offset / 100).abs()).clamp(0.2, 1.0).toDouble();
      final double y = size.height / 2 + math.sin(phase) * amplitude;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);

    // target marker
    final double targetX = size.width * (target / 100);
    canvas.drawLine(
      Offset(targetX, 0),
      Offset(targetX, size.height),
      Paint()
        ..color = AppColors.accentCrimson.withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.offset != offset || oldDelegate.aligned != aligned;
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.success,
    required this.onReturn,
    this.onReveal,
  });

  final bool success;
  final VoidCallback onReturn;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final Color accent =
        success ? AppColors.accentSuccess : AppColors.accentCrimson;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              success ? Icons.check_rounded : Icons.error_outline_rounded,
              size: 16,
              color: accent,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                success ? 'frame 03 of 04 recovered' : 'partial fix · packet loss',
                style: AppTypography.scriptHeading.copyWith(
                  fontSize: 22,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          success
              ? 'One frame survived the jammer. It is in your case file, and '
                  'Chloe can stop thinking she imagined it.'
              : 'The signal was too degraded. You caught a shape and a doorway '
                  '— nothing you could show anyone.',
          style: AppTypography.scriptBody.copyWith(
            fontSize: 17,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        if (onReveal != null)
          _InkAction(
            label: 'Look at the frame',
            icon: Icons.image_outlined,
            accent: AppColors.accentSuccess,
            onTap: onReveal!,
          ),
        _InkAction(
          label: 'Back to the conversation',
          icon: Icons.arrow_back_rounded,
          accent: AppColors.accentTide,
          onTap: onReturn,
        ),
      ],
    );
  }
}
