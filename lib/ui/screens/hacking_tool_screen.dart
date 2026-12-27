import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/store_skus.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/language_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import 'signal_tuner_screen.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/store_modal_sheet.dart';

/// Screen 6 — Hacking & Decryption Tool.
///
/// Launched either by `@custom action="launch_hacking_tool"` (script pause) or
/// by tapping an encrypted attachment. The signal-alignment puzzle scales with
/// the script's `difficulty`; auto-bypass follows the current economy (included
/// in an explicitly free build, otherwise a package entitlement or coin spend).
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

class _HackingToolScreenState extends ConsumerState<HackingToolScreen>
    with WidgetsBindingObserver {
  final List<String> _log = <String>[];
  final math.Random _random = math.Random();

  int _nodes = 6;
  int _matched = 0;
  int _secondsLeft = 45;
  Timer? _timer;
  bool _finished = false;
  bool _succeeded = false;
  bool _bypassed = false;
  double _progress = 0;

  /// How far the carrier can be from the hidden frequency and still lock —
  /// the band's half-width, per level: 9 units at easy, 6 at medium, 4 at
  /// hard. At hard the band is about 22px on a phone, the carrier drifts by up
  /// to 1.6 units a second, and re-frequencies after every lock — seven of them.
  double _tolerance = 9;
  static const int _attemptAllowance = 10;

  /// Which level is running. `@custom` sends easy for the episode.
  String _level = 'easy';

  int _attemptsLeft = _attemptAllowance;

  /// The auto-decrypt is one transaction. It used to charge when tapped, open
  /// the store when broke, then charge again once the balance was topped up,
  /// so a single bypass could cost 10 and then 10 more for nothing.
  bool _charging = false;

  // The hidden frequency (fixed for the run) and the player's carrier (0..100).
  double _target = 50;
  double _offset = 0;

  /// Episode routing (spec §5): Episode 1's authored puzzle runs
  /// `difficulty="easy"` and keeps the legacy carrier grid below untouched —
  /// shipped Ep1 saves and its success/fail branches depend on it. Medium,
  /// hard and every `ep2_*` puzzle are the dual-axis Signal Tuner.
  bool get _useSignalTuner =>
      widget.difficulty.toLowerCase() == 'medium' ||
      widget.difficulty.toLowerCase() == 'hard' ||
      widget.puzzleId.startsWith('ep2_');

  @override
  void initState() {
    super.initState();
    if (_useSignalTuner) return; // the tuner owns its clock and outcome
    WidgetsBinding.instance.addObserver(this);
    _configureForDifficulty();
    _seedLog();
    _startTimer();
    unawaited(_restoreResolved());
  }

  /// QA item 9: a finished puzzle must not come back as a fresh one. Manual
  /// entries (the archive) record their outcome the first time they resolve;
  /// re-entering replays the resolved panel instead of re-dealing the grid.
  /// Story-driven runs are excluded — the script may legitimately re-push a
  /// puzzle after a fail branch, and it knows its own retry policy.
  Future<void> _restoreResolved() async {
    if (!widget.manual) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted || _finished) return;
    final String? outcome =
        prefs.getString('hack.resolved.${widget.puzzleId}');
    if (outcome == null) return;
    _timer?.cancel();
    setState(() {
      _finished = true;
      _succeeded = outcome != 'fail';
      _bypassed = outcome == 'bypass';
    });
  }

  void _configureForDifficulty() {
    _level = widget.difficulty.toLowerCase();
    switch (_level) {
      case 'hard':
        _nodes = 7;
        _secondsLeft = 45;
        _tolerance = 4;
        break;
      case 'medium':
        _nodes = 6;
        _secondsLeft = 50;
        _tolerance = 6;
        break;
      default:
        _nodes = 5;
        _secondsLeft = 55;
        _tolerance = 9;
    }
    // Five to seven locks, ten attempts between them: the run is about reading
    // the wave, not about luck.
    _attemptsLeft = _attemptAllowance;
    // The first frequency only has to be far enough away that the run opens
    // with a sweep; every lock after this one re-rolls it in `_tryMatch`.
    _target = 22 + _random.nextDouble() * 56;
    _offset = _random.nextDouble() * 100;
    // Never start on top of the answer.
    if ((_offset - _target).abs() <= _tolerance) {
      _offset = (_target + 30) % 100;
    }
  }

  void _seedLog() {
    // initState cannot touch inherited widgets, so the seed lines resolve
    // through the language provider rather than the context.
    final AppLocalizations l10n =
        AppLocalizations.forLocale(ref.read(languageProvider));
    _log.addAll(<String>[
      l10n.tf('tool.log_target', <String, Object?>{
        'file': widget.targetFile.isEmpty ? 'unknown.bin' : widget.targetFile,
      }),
      l10n.tf('hack.log_noise', <String, Object?>{
        'pct': 70 + _random.nextInt(20),
      }),
      l10n.t('hack.log_frame02'),
      l10n.t('hack.log_carrier_clear'),
    ]);
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted || _finished) return;
      _drift();
      setState(() => _secondsLeft--);
      // Finish outside the setState: _finish sets state and reports the
      // outcome to the script, and nesting it inside another setState
      // callback is a frame-timing accident waiting to happen.
      if (_secondsLeft <= 0) {
        _finish(success: false);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// The countdown is a real wall clock: backgrounding the app must not burn
  /// the run down unseen, and a run must never resolve itself (SFX, haptics,
  /// story branch) while nobody is looking at it. Pause on the way out,
  /// resume on the way back. The tuner path never registers — its ticker
  /// freezes with vsync on its own.
  @override
  void didChangeAppLifecycleState(AppLifecycleState appState) {
    switch (appState) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        _timer?.cancel();
        _timer = null;
      case AppLifecycleState.resumed:
        if (!_finished && _timer == null) _startTimer();
      case AppLifecycleState.detached:
        break;
    }
  }

  void _finish({
    required bool success,
    bool bypass = false,
    bool abandoned = false,
  }) {
    if (_finished) {
      // The close affordance is also available on the result screen. Leaving
      // there must pop the route without reporting a second puzzle outcome.
      if (abandoned && mounted) Navigator.of(context).pop();
      return;
    }
    setState(() {
      _finished = true;
      _succeeded = success;
      _bypassed = bypass;
    });
    _timer?.cancel();

    if (!abandoned) {
      // Remember manual outcomes so re-entry replays the result (QA item 9).
      if (widget.manual) {
        unawaited(
          SharedPreferences.getInstance().then(
            (SharedPreferences prefs) => prefs.setString(
              'hack.resolved.${widget.puzzleId}',
              bypass ? 'bypass' : (success ? 'success' : 'fail'),
            ),
          ),
        );
      }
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

    // The screen now stays open on the result panel. It used to pop itself 650
    // ms after resolving, which raced the player's own tap on "back to the
    // conversation" — and when the pop landed first, the tool closed on a blank
    // frame while the story behind it was still parked, which read as a freeze.
    // The script carries on either way; the player leaves when they are done
    // reading, and the back arrow / system back always resolves.
  }

  /// Re-frequencies the carrier after a lock.
  ///
  /// The target used to stay put for the whole run, so the puzzle was one
  /// search followed by free frames — the screenshot that prompted this showed
  /// five identical "frame locked" lines from one position. It moves now, but
  /// by a bounded amount and always far enough to need a real adjustment, and
  /// the wave still tells you which side it went to.
  void _moveCarrier({double atLeast = 0}) {
    final double minStep = math.max(atLeast, _tolerance * 2.2);
    double next = 8 + _random.nextDouble() * 84;
    int guard = 0;
    while ((next - _target).abs() < minStep && guard++ < 12) {
      next = 8 + _random.nextDouble() * 84;
    }
    _target = next;
  }

  /// The carrier drifts while you aim on hard, so a lock is a timing job as
  /// well as a pointing one.
  void _drift() {
    if (_level != 'hard' || _finished) return;
    final double step = (_random.nextDouble() - 0.5) * 3.2;
    final double next = (_target + step).clamp(8.0, 92.0).toDouble();
    if (next != _target) setState(() => _target = next);
  }

  /// One lock attempt.
  ///
  /// A miss measures the error out loud and costs time, but it never takes back
  /// a frame that is already reconstructed: losing progress for aiming at the
  /// wrong place made the run feel rigged. Running out of attempts or time is
  /// what a failed run means here.
  void _tryMatch() {
    if (_finished) return;
    final double delta = (_offset - _target).abs();
    if (delta <= _tolerance) {
      bool won = false;
      setState(() {
        _matched++;
        _progress = _matched / _nodes;
        _attemptsLeft = _attemptAllowance;
        _log.add(context.l10n.tf('hack.log_locked', <String, Object?>{
          'n': _frameFor(_matched),
          'pct': (_progress * 100).round(),
        }));
        if (_matched >= _nodes) {
          won = true;
        } else {
          // New frame, new frequency: the run is seven locks, not one. The
          // readout says which way it went, so the next sweep is aimed — the
          // puzzle should be precise, not a lottery.
          final double carrierAt = _offset;
          _moveCarrier();
          _log.add(context.tr(
            _target < carrierAt ? 'hack.log_jumped_left' : 'hack.log_jumped_right',
          ));
        }
      });
      // Outside the setState, for the same reason as the timer: _finish
      // reports the outcome, and a non-terminal lock just ticks the wrist.
      if (won) {
        _finish(success: true);
      } else {
        unawaited(ref.read(hapticsServiceProvider).vibrate('light'));
      }
      return;
    }

    bool exhausted = false;
    setState(() {
      _attemptsLeft = math.max(0, _attemptsLeft - 1);
      _secondsLeft = math.max(1, _secondsLeft - 2);
      final int off = (delta.round()).clamp(1, 100);
      // '>!' marks a warning line: the terminal styles it by the marker,
      // not by matching English words that change with the language.
      _log.add(off > 30
          ? '>!${context.tr('hack.log_no_carrier')}'
          : '>!${context.l10n.tf('hack.log_close', <String, Object?>{'off': off})}');
      exhausted = _attemptsLeft == 0;
    });
    if (exhausted) {
      _finish(success: false);
    } else {
      unawaited(ref.read(hapticsServiceProvider).vibrate('short'));
    }
  }

  /// Frame 03 is the one being rebuilt, against however many the level asks
  /// for: "frame 03 of 05" at medium, "frame 03 of 04" at easy.
  String _frameFor(int index) =>
      '03 of ${_nodes.toString().padLeft(2, '0')}';

  Future<void> _autoBypass() async {
    if (_charging || _finished) return;
    _charging = true;
    try {
      // The unlock is checked by unlockPremiumAction itself; asking again here
      // is what let an already-entitled player be charged for a second grant.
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
        return;
      }
      await showStoreModalSheet(context, missingCoins: 10);
      if (!mounted) return;
      // Opening the store does not grant the bypass. If coins were bought the
      // player taps again and this runs from the top, charging exactly once.
      if (ref.read(economyProvider).coins >= 10) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('tool.topped_up')),
          ),
        );
      }
    } finally {
      _charging = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_useSignalTuner) {
      return SignalTunerScreen(
        puzzleId: widget.puzzleId,
        difficulty: widget.difficulty,
        targetFile: widget.targetFile,
        manual: widget.manual,
      );
    }
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final String autoBypassLabel = economy.multimediaUnlocked
        ? (StoreSkus.paidEconomyEnabled
            ? context.tr('tool.auto_free')
            : context.tr('tool.auto_included'))
        : context.tr('tool.auto_coins');

    return PopScope(
      // While the puzzle is open, leaving by any route — system back, a nav
      // reset, the swipe gesture — has to report an answer or the story stays
      // paused. Once a result is visible, let the route pop normally.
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
              opacity: const AlwaysStoppedAnimation<double>(0.22),
              errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                  const ColoredBox(color: AppColors.bgVoid),
            ),
          ),
          const Positioned.fill(child: ScanlineOverlay(opacity: 0.06)),
          SafeArea(
            child: Column(
              children: <Widget>[
                // The OS status bar (spec §1), so the clock rides on the
                // decryption tool too. The balance moved off the bar; the
                // bypass labels below carry the economy instead.
                NtbStatusBar(game: ref.watch(gameStateProvider)),
                // The masthead is the same sheet the dossiers use: the tool is
                // something B.H. left running, not a different app.
                SizedBox(
                  width: double.infinity,
                  child: DossierHeader(
                    name: context.tr('hack.title'),
                    pronouns: widget.targetFile.isEmpty
                        ? context.tr('hack.unknown_file')
                        : widget.targetFile,
                    initials: 'BH',
                    avatarSize: 68,
                    bandHeight: 104,
                    compact: true,
                    accent: _succeeded
                        ? AppColors.accentSuccess
                        : AppColors.accentTide,
                    // The countdown keeps its corner; the × beside it is
                    // the abandon (spec §1 moved the close out of the status
                    // bar, and a modal tool must still be walkable-away-from).
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '$_secondsLeft s',
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 18,
                            color: _secondsLeft <= 10
                                ? AppColors.accentCrimson
                                : AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        GestureDetector(
                          onTap: () {
                            unawaited(ref.read(hapticsServiceProvider).closeThud());
                            _finish(success: false, abandoned: true);
                          },
                          behavior: HitTestBehavior.opaque,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(26, 0, 26, 24),
                    children: <Widget>[
                      // Marks the build: two different screens have been
                      // reported as "the same bug" because the APK they were
                      // playing predated the fix, and the only way to tell from
                      // a screenshot is a token that changes with the screen.
                      Text(
                        'B.H. RELAY TOOL · ${_level.toUpperCase()} '
                        '· BAND ±${_tolerance.toInt()} '
                        '· FRAME 03 OF 04 · R3',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          // Expanded, because the two halves together are wider
                          // than a 400dp page: the script face is wide and the
                          // row was 46px over.
                          Expanded(
                            child: Text(
                              context.tr('hack.frame_reconstruction'),
                              style: AppTypography.scriptBody.copyWith(
                                fontSize: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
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
                      const SizedBox(height: 14),
                      if (!_finished) ...<Widget>[
                        Text(
                          context.tr('hack.relay_alignment'),
                          style: AppTypography.scriptHeading.copyWith(
                            fontSize: 24,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.tr('hack.instructions'),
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
                          tolerance: _tolerance,
                          onChanged: (double value) =>
                              setState(() => _offset = value),
                          onLock: _tryMatch,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          context.l10n.tf('hack.attempts_left', <String, Object?>{
                            'a': _attemptsLeft,
                            's': _secondsLeft,
                          }),
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 14,
                            color: _attemptsLeft <= 3
                                ? AppColors.accentCrimson
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        // The readout sits under the control: the thing the
                        // player has to touch is the first thing on the page,
                        // not the last thing under a wall of text. It used to
                        // be above a 150px log, which pushed the band below the
                        // fold on a 400dp phone.
                        _TerminalLog(lines: _log),
                        const SizedBox(height: 10),
                        _InkAction(
                          label: autoBypassLabel,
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
                                context.tr('tool.abort'),
                                style: AppTypography.scriptCaption.copyWith(
                                  fontSize: 15,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ] else ...<Widget>[
                        _ResultPanel(
                          success: _succeeded,
                          frames: _nodes,
                          bypassed: _bypassed,
                          onReveal: _succeeded
                              ? () => showMediaViewer(
                                    context,
                                    fileName: 'img_hack1_decrypted_frame.jpg',
                                    imagePath: AssetCatalog.resolve(
                                      'img_hack1_decrypted_frame.jpg',
                                    ),
                                    title: context.tr('hack.decrypted_frame'),
                                    description:
                                        context.tr('hack.frame_caption'),
                                    tag: context.tr('hack.evidence'),
                                  )
                              : null,
                          onReturn: () {
                            if (mounted) Navigator.of(context).pop();
                          },
                        ),
                        const SizedBox(height: 14),
                        _TerminalLog(lines: _log),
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
      constraints: const BoxConstraints(maxHeight: 112),
      child: ListView.builder(
        reverse: true,
        padding: const EdgeInsets.only(top: 6),
        itemCount: lines.length,
        itemBuilder: (BuildContext context, int index) {
          final String line = lines[lines.length - 1 - index];
          final String text =
              line.replaceFirst(RegExp(r'^>!?\s*>?\s*'), '').trim();
          final bool warning = line.startsWith('>!') || line.contains('⚠');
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

/// The alignment control: one wide, visible target you drag.
///
/// This replaced a Material `Slider`, which on a dark canvas drew a 4px
/// hairline of `surfaceElevated` against a `surfaceElevated` page — a thumb you
/// could not see, on a track you could not see, with a 2px hit target. The
/// puzzle had no discoverable way to be played, so the run always ended on the
/// timer or on ABORT. The band below is a real 56px target, drawn in the
/// game's own ink, and it reacts to the player's finger the way paper would.
class _AlignmentGrid extends StatefulWidget {
  const _AlignmentGrid({
    required this.nodes,
    required this.matched,
    required this.offset,
    required this.target,
    required this.tolerance,
    required this.onChanged,
    required this.onLock,
  });

  final int nodes;
  final int matched;
  final double offset;
  final double target;
  final double tolerance;
  final ValueChanged<double> onChanged;
  final VoidCallback onLock;

  @override
  State<_AlignmentGrid> createState() => _AlignmentGridState();
}

class _AlignmentGridState extends State<_AlignmentGrid> {
  bool _dragging = false;

  void _seek(Offset local, double width) {
    final double usable = math.max(width - 32, 1);
    widget.onChanged(
      ((local.dx - 16) / usable * 100).clamp(0.0, 100.0).toDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double delta = (widget.offset - widget.target).abs();
    final bool aligned = delta <= widget.tolerance;
    final Color ink =
        aligned ? AppColors.accentSuccess : AppColors.accentTide;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Tallies, like the trust marks on the report: one tick per frame.
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List<Widget>.generate(widget.nodes, (int index) {
            final bool done = index < widget.matched;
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
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (TapDownDetails d) {
                setState(() => _dragging = true);
                _seek(d.localPosition, width);
              },
              onTapUp: (_) => setState(() => _dragging = false),
              onHorizontalDragStart: (DragStartDetails d) {
                setState(() => _dragging = true);
                _seek(d.localPosition, width);
              },
              onHorizontalDragUpdate: (DragUpdateDetails d) =>
                  _seek(d.localPosition, width),
              onHorizontalDragEnd: (_) => setState(() => _dragging = false),
              child: SizedBox(
                height: 64,
                child: CustomPaint(
                  painter: _WaveformPainter(
                    target: widget.target,
                    offset: widget.offset,
                    aligned: aligned,
                    dragging: _dragging,
                    tolerance: widget.tolerance,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Text(
                aligned
                    ? context.tr('hack.carrier_found')
                    : context.tr('hack.drag_carrier'),
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 15,
                  color: aligned ? AppColors.accentSuccess : AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: widget.onLock,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  border: Border.all(color: ink, width: 0.9),
                  color: aligned
                      ? AppColors.accentSuccess.withValues(alpha: 0.12)
                      : Colors.transparent,
                ),
                child: Text(
                  'lock',
                  style: AppTypography.scriptBody.copyWith(
                    fontSize: 17,
                    color: ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.target,
    required this.offset,
    required this.aligned,
    required this.dragging,
    required this.tolerance,
  });

  final double target;
  final double offset;
  final bool aligned;
  final bool dragging;
  final double tolerance;

  /// Where the player's carrier sits, in pixels, inset so the handle is never
  /// clipped at either end.
  double _xFor(double pct, Size size) =>
      16 + (size.width - 32) * (pct.clamp(0.0, 100.0) / 100);

  @override
  void paint(Canvas canvas, Size size) {
    final double mid = size.height / 2;
    final double carrierX = _xFor(offset, size);
    final double windowWidth =
        (size.width - 32) * (tolerance * 2 / 100);

    // The target window: the band the carrier has to be inside. Dead when the
    // player is outside it, lit when they are in.
    final Rect window = Rect.fromLTRB(
      _xFor(target - tolerance, size),
      mid - 22,
      _xFor(target + tolerance, size),
      mid + 22,
    );
    canvas.drawRect(
      window,
      Paint()
        ..color = (aligned ? AppColors.accentSuccess : AppColors.accentCrimson)
            .withValues(alpha: aligned ? 0.10 : 0.06),
    );
    canvas.drawLine(
      Offset(window.left, mid - 22),
      Offset(window.left, mid + 22),
      Paint()
        ..color = (aligned ? AppColors.accentSuccess : AppColors.accentCrimson)
            .withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(window.right, mid - 22),
      Offset(window.right, mid + 22),
      Paint()
        ..color = (aligned ? AppColors.accentSuccess : AppColors.accentCrimson)
            .withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );

    // The signal. Flat and dead when the carrier is far from the window, full
    // and vertical when it is inside it — the thing the player is reading.
    // It rises steeply only in the last
    // third of the approach: far away everything looks the same (so the band
    // cannot be triangulated from a distance), and close in it commits.
    final double error = (offset - target).abs();
    final double reach = tolerance * 1.15;
    final double nearness =
        (1 - (error / (reach * 3)).clamp(0.0, 1.0)).toDouble();
    final double shaped = math.pow(nearness, 0.55).toDouble();
    final Path path = Path();
    for (double x = 16; x <= size.width - 16; x += 2) {
      final double phase = ((x - 16) / math.max(size.width - 32, 1)) *
          math.pi *
          10;
      final double spread =
          (1 - ((x - carrierX).abs() / (windowWidth * 0.9 + 24)).clamp(0.0, 1.0))
              .toDouble();
      final double amplitude = 2.5 + 23 * shaped * spread;
      final double y = mid + math.sin(phase) * amplitude;
      if (x == 16) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = (aligned ? AppColors.accentSuccess : AppColors.accentTide)
            .withValues(alpha: 0.9),
    );

    // The carrier: a thumb with a real grip, so it reads as something to hold.
    final Paint grip = Paint()
      ..color = aligned ? AppColors.accentSuccess : AppColors.accentTide;
    canvas.drawLine(
      Offset(carrierX, mid - 26),
      Offset(carrierX, mid + 26),
      grip
        ..strokeWidth = dragging ? 3.2 : 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset(carrierX, mid), dragging ? 7 : 5.5, grip);
    if (!dragging) {
      // A small tick beside the grip is the only affordance a canvas can carry:
      // it says "this moves".
      canvas.drawLine(
        Offset(carrierX - 9, mid),
        Offset(carrierX + 9, mid),
        Paint()
          ..color = grip.color.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.offset != offset ||
      oldDelegate.target != target ||
      oldDelegate.aligned != aligned ||
      oldDelegate.dragging != dragging ||
      oldDelegate.tolerance != tolerance;
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.success,
    required this.frames,
    required this.onReturn,
    this.onReveal,
    this.bypassed = false,
  });

  final bool success;

  /// Bought rather than played: the panel says so instead of claiming the
  /// frames were reconstructed.
  final bool bypassed;

  /// How many frames this level asked for, so the headline cannot claim a
  /// count the run did not use.
  final int frames;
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
                bypassed
                    ? context.tr('hack.forced_open')
                    : success
                        ? context.l10n.tf('hack.frame_recovered', <String, Object?>{
                            'n': frames.toString().padLeft(2, '0'),
                          })
                        : context.tr('hack.partial_fix'),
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
          bypassed
              ? context.tr('hack.outcome_forced')
              : success
                  ? context.tr('hack.outcome_partial')
                  : context.tr('hack.outcome_failed'),
          style: AppTypography.scriptBody.copyWith(
            fontSize: 17,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        if (onReveal != null)
          _InkAction(
            label: context.tr('hack.look_at_frame'),
            icon: Icons.image_outlined,
            accent: AppColors.accentSuccess,
            onTap: onReveal!,
          ),
        _InkAction(
          label: context.tr('common.back_to_conversation'),
          icon: Icons.arrow_back_rounded,
          accent: AppColors.accentTide,
          onTap: onReturn,
        ),
      ],
    );
  }
}
