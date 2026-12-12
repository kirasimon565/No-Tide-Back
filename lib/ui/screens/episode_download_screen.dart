import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../services/episode_readiness.dart';

/// The chapter assembles itself before it starts talking.
///
/// This is the screen Moonvale and Duskwood put in front of every episode: a bar,
/// a percentage, and something to look at while it fills. What it is *for* is the
/// part players never see — asking the device, once, whether every asset the
/// chapter names is actually present, before the script starts and a scene turns
/// out to be missing its photograph halfway through.
///
/// It is written as a check, not a download, and the wording says so. This app has
/// no asset-delivery server: an episode arrives inside a Play update, which Play has
/// already installed, so a fake progress bar that crawls for ten seconds would be
/// theatre about work that did not happen. What it does instead is true — it walks
/// the episode's own file list, ticks each one off as it is found, and only lets the
/// chapter open when the last one is there.
///
/// The pacing is deliberately visible but short: about two seconds, whatever the
/// file count. A player who taps CONTINUE twice in a row should not be made to watch
/// it twice, and [EpisodeAssembleScreen] is only shown when there is something to
/// assemble or something to say.
class EpisodeAssembleScreen extends StatefulWidget {
  const EpisodeAssembleScreen({
    required this.episodeNumber,
    required this.onDone,
    this.isNew = false,
    this.allowSkip = false,
    super.key,
  });

  final int episodeNumber;

  /// Called once the chapter is assembled and the player has acknowledged it.
  final VoidCallback onDone;

  /// True when this chapter arrived after the player last played, so the screen
  /// doubles as the announcement. See `EpisodeArrival`.
  final bool isNew;

  /// Whether the player may go on without a whole chapter.
  ///
  /// Never for a genuinely missing file — the episode would break in the middle of a
  /// scene, and this screen exists to catch exactly that before it starts. Reserved for
  /// the one case where the report is about *this app* rather than the player's
  /// installation: an unreadable bundle, which no amount of "check again" will fix and
  /// which would otherwise strand them on a screen with one honest button.
  final bool allowSkip;

  @override
  State<EpisodeAssembleScreen> createState() => _EpisodeAssembleScreenState();
}

class _EpisodeAssembleScreenState extends State<EpisodeAssembleScreen>
    with SingleTickerProviderStateMixin {
  EpisodeReadiness? _readiness;
  int _shown = 0;
  bool _failed = false;
  bool _done = false;
  Timer? _ticker;
  late final AnimationController _mist = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat();

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _mist.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final EpisodeReadiness readiness =
        await EpisodeReadiness.inspect(widget.episodeNumber);
    if (!mounted) return;
    setState(() {
      _readiness = readiness;
      _failed = !readiness.isWhole;
    });
    if (_hasNothingToAssemble(readiness)) {
      setState(() => _done = true);
      return;
    }
    // Tick the count up so the bar moves at a speed a person can read. Files are
    // found instantly — this is not a download and pretending otherwise would be a
    // lie the screen does not need to tell.
    final int steps = math.max(1, readiness.total);
    final int periodMs = (2000 / steps).clamp(24, 200).round();
    _ticker = Timer.periodic(Duration(milliseconds: periodMs), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final int next = _shown + 1;
      setState(() => _shown = math.min(next, steps));
      if (_shown >= steps) {
        t.cancel();
        setState(() => _done = true);
      }
    });
  }

  /// An episode with no media at all is assembled by definition.
  bool _hasNothingToAssemble(EpisodeReadiness readiness) => readiness.isEmpty;

  void _finish() {
    if (!mounted) return;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final EpisodeReadiness? readiness = _readiness;
    final double fraction = readiness == null
        ? 0
        : (readiness.total == 0 ? 1 : _shown / readiness.total);
    final bool ready = _done && (readiness?.isWhole ?? false);

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: AppColors.bgVoid),
          // The same drifting mist the stinger uses: this screen is part of the
          // broadcast, not a system dialog in front of it.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _mist,
                builder: (BuildContext context, Widget? child) => Opacity(
                  opacity: 0.18,
                  child: Transform.translate(
                    offset: Offset(
                      math.sin(_mist.value * math.pi * 2) * 18,
                      math.cos(_mist.value * math.pi * 2) * 10,
                    ),
                    child: child,
                  ),
                ),
                child: const _MistBand(),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Spacer(),
                  Text(
                    AppConfig.studioName.toUpperCase(),
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 13,
                      letterSpacing: 3.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    widget.isNew
                        ? 'NEW CHAPTER'
                        : 'CHAPTER ${widget.episodeNumber}',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 14,
                      letterSpacing: 4,
                      color: AppColors.accentTide,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    AppConfig.episodeLabel(widget.episodeNumber),
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 34,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 28),
                  _Bar(fraction: fraction, complete: ready),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _statusLine(readiness, fraction, ready),
                          style: AppTypography.scriptBody.copyWith(
                            fontSize: 15,
                            color: _failed
                                ? AppColors.accentCrimson
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        '${(fraction * 100).round()}%',
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 20,
                          letterSpacing: 1.5,
                          color: ready
                              ? AppColors.accentSuccess
                              : AppColors.accentTide,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Spacer(flex: 2),
                  if (_failed)
                    _MissingPlate(
                      readiness: readiness!,
                      onRetry: () {
                        setState(() {
                          _readiness = null;
                          _shown = 0;
                          _failed = false;
                          _done = false;
                        });
                        unawaited(_run());
                      },
                      // Only offered when the failure is not the player's to fix.
                      // See [allowSkip].
                      onSkip: widget.allowSkip || (readiness?.probeBroken ?? false)
                          ? _finish
                          : null,
                    )
                  else if (ready)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _finish,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accentTide,
                          side: const BorderSide(color: AppColors.accentTide),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        child: Text(
                          widget.isNew ? 'BEGIN CHAPTER' : 'OPEN THE RELAY',
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 15,
                            letterSpacing: 2.6,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLine(EpisodeReadiness? readiness, double fraction, bool ready) {
    if (readiness == null) return 'reading the chapter…';
    if (_failed) return readiness.label;
    if (ready) {
      return widget.isNew
          ? 'assembled · what you were waiting for is here'
          : 'assembled · ${readiness.label}';
    }
    return 'assembling · ${_shown.clamp(0, readiness.total)} of '
        '${readiness.total}';
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.complete});

  final double fraction;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final double value = fraction.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Hard edges and a hairline, not a rounded pill: every other meter in this
        // app is a scan bar, and a Material progress pill would look imported.
        SizedBox(
          height: 3,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: ColoredBox(color: AppColors.surfaceElevated),
              ),
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value,
                  child: ColoredBox(
                    color: complete
                        ? AppColors.accentSuccess
                        : AppColors.accentTide,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // A tick every tenth: it reads as an instrument, and it makes progress
        // legible at a glance on a bar that is only three pixels tall.
        Row(
          children: <Widget>[
            for (int i = 0; i < 10; i++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: const EdgeInsets.only(right: 3),
                  color: value * 10 > i
                      ? (complete
                          ? AppColors.accentSuccess
                          : AppColors.accentTide)
                          .withValues(alpha: 0.55)
                      : AppColors.surfaceElevated,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MissingPlate extends StatelessWidget {
  const _MissingPlate({
    required this.readiness,
    required this.onRetry,
    this.onSkip,
  });

  final EpisodeReadiness readiness;
  final VoidCallback onRetry;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final bool unreadable = readiness.probeBroken;
    final int show = math.min(4, readiness.missing.length);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.accentCrimson.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            unreadable ? 'This chapter could not be read.' : 'This chapter is incomplete.',
            style: AppTypography.scriptHeading.copyWith(fontSize: 19),
          ),
          const SizedBox(height: 8),
          Text(
            unreadable
                ? 'The app could not open its own files this time. Checking again '
                    'often clears it; if it does not, the chapter can still be opened '
                    'and may be missing a file or two. Your progress is not touched.'
                : '${readiness.missing.length} of ${readiness.total} files it needs are '
                    'not in this installation. Reinstalling or updating the app usually '
                    'fixes it - your progress is not touched.',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 14,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          // The file list only belongs to a missing-file report. A bundle that would
          // not answer has nothing to list, and printing a hundred names under it
          // would read as the player's fault. The buttons stay: "check again" is the
          // first advice in either case.
          if (!unreadable) ...<Widget>[
            const SizedBox(height: 10),
            for (int i = 0; i < show; i++)
              Text(
                readiness.missing[i].split('/').last,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            if (readiness.missing.length > show)
              Text(
                'and ${readiness.missing.length - show} more',
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
          ],
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              TextButton(
                onPressed: onRetry,
                child: Text(
                  'check again',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 13,
                    letterSpacing: 1.8,
                    color: AppColors.accentTide,
                  ),
                ),
              ),
              const Spacer(),
              if (onSkip != null)
                TextButton(
                  onPressed: onSkip,
                  child: Text(
                    'continue anyway',
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 13,
                      letterSpacing: 1.8,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MistBand extends StatelessWidget {
  const _MistBand();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, 0.35),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: <Color>[
              AppColors.accentTide.withValues(alpha: 0.22),
              Colors.transparent,
            ],
          ),
        ),
      ),
    );
  }
}
