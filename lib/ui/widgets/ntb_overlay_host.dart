import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../engine/ntb_interpreter.dart' show InterpreterStatus;
import '../../core/theme/app_typography.dart';
import '../../providers/game_state_provider.dart';
import '../screens/hacking_tool_screen.dart';

/// App-level host for directives that reach past the current screen:
/// `@fade_out` / `@fade_in`, `@show_text`, `@camera effect="glitch"`, and the
/// decryption tool the script launches.
///
/// The puzzle used to be pushed by the chat screen, which meant the story hung
/// whenever the request arrived while that screen was not the one on display —
/// the inbox, an evidence sheet, a phone-in-hand moment. A script pause is not
/// a property of one screen, so it is handled here, above all of them.
class NtbOverlayHost extends ConsumerStatefulWidget {
  const NtbOverlayHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<NtbOverlayHost> createState() => _NtbOverlayHostState();
}

class _NtbOverlayHostState extends ConsumerState<NtbOverlayHost> {
  /// The request generation the push belongs to.
  ///
  /// Keyed on the sequence number, not the puzzle id: a script may ask for the
  /// same id more than once, and deduping by id could swallow a genuine second
  /// request — the run then sat on a live request with no tool on screen, which
  /// is exactly the freeze the player reported.
  int _pushedSeq = 0;
  bool _pushing = false;
  Timer? _watchdog;

  void _handlePuzzle(HackingRequest puzzle, int seq) {
    if (_pushing || _pushedSeq == seq) return;
    _pushedSeq = seq;
    _pushing = true;
    _watchdog?.cancel();
    // The push is posted to the next frame. If that frame never runs, the tool
    // never appears and the script waits on a request nobody can answer — so a
    // screen that has not *mounted* in this long is dealt with instead of
    // waited on.
    //
    // This measures mounting only, and it is cancelled the moment the screen is
    // built. Measuring the time the tool stays open would close a slow but
    // perfectly legitimate run mid-play and take the script's failure branch
    // while the player was still beating the puzzle.
    _watchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted || !_pushing) return;
      _pushing = false;
      ref.read(gameStateProvider.notifier).retryPuzzle('the tool never opened');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _pushing = false;
        _watchdog?.cancel();
        return;
      }
      try {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) {
              // The screen exists: whatever happens in the puzzle now is the
              // player's business, not the watchdog's.
              _watchdog?.cancel();
              return HackingToolScreen(
                puzzleId: puzzle.puzzleId,
                difficulty: puzzle.difficulty,
                targetFile: puzzle.targetFile,
              );
            },
          ),
        );
      } catch (error, stack) {
        // A push that throws used to leave the run parked forever. Report it
        // and let the script continue on its failure branch.
        debugPrint('NtbOverlayHost: the tool could not be opened: $error\n$stack');
        if (mounted) {
          ref.read(gameStateProvider.notifier).retryPuzzle('push threw: $error');
        }
      } finally {
        _watchdog?.cancel();
        _pushing = false;
        _pushedSeq = 0;
        // The tool closed without answering the request it was opened for.
        // Leaving it pending would re-push the tool in a loop; the script also
        // needs an answer, so give it the failure branch it already has.
        final GameScreenState now = ref.read(gameStateProvider);
        if (now.puzzleRequest != null && now.puzzleRequestSeq == seq) {
          ref.read(gameStateProvider.notifier).retryPuzzle(
                'the tool closed without an answer',
              );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState state = ref.watch(gameStateProvider);
    final HackingRequest? puzzle = state.puzzleRequest;
    if (puzzle != null) _handlePuzzle(puzzle, state.puzzleRequestSeq);

    final Widget child = widget.child;
    return Stack(
      children: <Widget>[
        Positioned.fill(child: child),
        if (state.cameraEffect != null)
          Positioned.fill(
            child: IgnorePointer(
              child: _GlitchOverlay(effect: state.cameraEffect!),
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: state.fadeToBlack ? 1 : 0,
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeInOut,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
        // If the runtime parks waiting for a tap and the chat screen that owns
        // the tap control is not on top — a nav reset, a sheet that never
        // closed, a pop-up holding the stack — the story waits forever and the
        // phone looks frozen. This is above every route, so it can never be the
        // thing that is covered.
        if (state.interpreterStatus == InterpreterStatus.awaitingInput)
          Positioned.fill(
            child: Material(
              color: Colors.black.withValues(alpha: 0.45),
              child: InkWell(
                onTap: () =>
                    ref.read(gameStateProvider.notifier).tapToContinue(),
                child: Center(
                  child: Text(
                    'tap to continue',
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 26,
                      color: AppColors.accentTide,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (state.showTextBanner != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  // The episode cards are the game's own voice, in the same
                  // hand as every other page — mono, 5px tracking and all-caps
                  // was the one title card that did not belong to it.
                  child: Text(
                    state.showTextBanner!,
                    textAlign: TextAlign.center,
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 30,
                      height: 1.3,
                      color: state.showTextBanner!.toUpperCase().contains('EPISODE 2')
                          ? AppColors.accentCrimson
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GlitchOverlay extends StatefulWidget {
  const _GlitchOverlay({required this.effect});

  final String effect;

  @override
  State<_GlitchOverlay> createState() => _GlitchOverlayState();
}

class _GlitchOverlayState extends State<_GlitchOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool shake = widget.effect == 'shake';
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = _controller.value;
        if (shake) {
          return Transform.translate(
            offset: Offset(
              (t - 0.5) * 14 * (t > 0.5 ? 1 : -1),
              (t - 0.5) * 8,
            ),
            child: const ColoredBox(color: Color(0x11EF4444)),
          );
        }
        return Stack(
          children: <Widget>[
            Positioned(
              top: 120 + t * 240,
              left: 0,
              right: 0,
              child: Container(
                height: 26,
                color: AppColors.accentTide.withValues(alpha: 0.14),
              ),
            ),
            Positioned(
              top: 420 - t * 160,
              left: 0,
              right: 0,
              child: Container(
                height: 10,
                color: AppColors.accentCrimson.withValues(alpha: 0.18),
              ),
            ),
            const ColoredBox(color: Color(0x0A22D3EE)),
          ],
        );
      },
    );
  }
}
