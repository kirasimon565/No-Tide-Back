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
  String? _pushedPuzzleId;
  bool _pushing = false;

  void _handlePuzzle(HackingRequest puzzle) {
    if (_pushing || _pushedPuzzleId == puzzle.puzzleId) return;
    _pushedPuzzleId = puzzle.puzzleId;
    _pushing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _pushing = false;
        return;
      }
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => HackingToolScreen(
            puzzleId: puzzle.puzzleId,
            difficulty: puzzle.difficulty,
            targetFile: puzzle.targetFile,
          ),
        ),
      );
      _pushing = false;
      _pushedPuzzleId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState state = ref.watch(gameStateProvider);
    final HackingRequest? puzzle = state.puzzleRequest;
    if (puzzle != null) _handlePuzzle(puzzle);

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
