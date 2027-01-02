import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../engine/ntb_interpreter.dart' show InterpreterStatus;
import '../../core/theme/app_typography.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/language_provider.dart';
import '../screens/episode_arrival_screen.dart';
import '../screens/episode_download_screen.dart';
import '../screens/terminal_screen.dart';
import 'common_widgets.dart';
import 'floating_thought_overlay.dart';
import 'glitch_effects.dart';
import 'phone_navigator.dart';
import 'subtitle_overlay.dart';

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

  /// Counters for the tests: how often the host was built, how often it saw a
  /// request, and how often it actually tried to open the tool.
  ///
  /// These exist because the reported freeze could not be reproduced by
  /// reading the code — the push is a single call, and whether it happens is
  /// only visible from inside.
  @visibleForTesting
  static int debugBuilds = 0;
  @visibleForTesting
  static int debugRequestsSeen = 0;
  @visibleForTesting
  static int debugPushAttempts = 0;

  @override
  ConsumerState<NtbOverlayHost> createState() => _NtbOverlayHostState();
}

/// Whether a title card is naming a chapter, so it gets the title-card colour.
bool _namesAnEpisode(String text) {
  final String upper = text.toUpperCase();
  return upper.contains('EPISODE') ||
      upper.contains('ÉPISODE') ||
      upper.contains('SEASON FINALE');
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

  /// The incompatible-save plate, dismissed for this host's lifetime. A
  /// fresh rise of the flag (or a remount on the next launch) re-arms it.
  bool _incompatibleDismissed = false;

  void _handlePuzzle(HackingRequest puzzle, int seq) {
    if (_pushing || _pushedSeq == seq) return;
    _pushedSeq = seq;
    _pushing = true;
    NtbOverlayHost.debugPushAttempts++;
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
              return TerminalScreen(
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
  void initState() {
    super.initState();
    // Listen for the request instead of noticing it while building.
    //
    // Detection used to happen inside `build`, which quietly does not fire
    // whenever this subtree is offstage — and it is offstage exactly when
    // another route is on top. A request that arrived while the player was
    // reading another screen could therefore wait for a rebuild that never
    // came: the tool only ever appeared after a restart, which re-issues the
    // request from the save checkpoint.
    // The incompatible-save plate re-arms whenever the flag rises. (The
    // flag is already up before this host mounts on a cold launch, hence
    // fireImmediately.)
    ref.listenManual<bool>(
      gameStateProvider.select((GameScreenState s) => s.saveIncompatible),
      (bool? previous, bool next) {
        if (next && previous != true && mounted) {
          setState(() => _incompatibleDismissed = false);
        }
      },
      fireImmediately: true,
    );
    ref.listenManual<int>(
      gameStateProvider.select((GameScreenState s) => s.puzzleRequestSeq),
      (int? previous, int next) {
        if (next == previous) return;
        final HackingRequest? puzzle = ref.read(gameStateProvider).puzzleRequest;
        if (puzzle == null) return;
        NtbOverlayHost.debugRequestsSeen++;
        _handlePuzzle(puzzle, next);
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    NtbOverlayHost.debugBuilds++;
    final GameScreenState state = ref.watch(gameStateProvider);
    final SubtitleFrame? frame = ref.watch(subtitleCaptionProvider);
    final bool subtitlesOn = ref.watch(subtitlesEnabledProvider);
    // Floating thoughts ride over the phone's root screens (home, inbox,
    // notes); inside a conversation the script's own `@thought` bubbles
    // are the thought presentation, so the float stays out of the chat.
    final List<String> trackedStack =
        ref.watch(phoneRouteObserverProvider).trackedStack;
    final bool topIsChat =
        trackedStack.isNotEmpty && trackedStack.last.startsWith('chat:');

    final Widget child = widget.child;
    // The chapter gate. A hand-off parks the run until this screen hands it back
    // (`beginEpisode`), so it is the one thing that must never be covered by a
    // route — the same lesson the puzzle push learned when it was owned by a screen.
    final Widget routed = state.hallucinatingCharacter != null
        ? HallucinationShake(child: child)
        : child;
    return Stack(
      children: <Widget>[
        Positioned.fill(child: routed),
        // Both gates, in order: the chapter assembles first, then the
        // arrival announcement, and only then does the run start talking.
        // A player who finished the last episode watches the next one
        // arrive before playing it — on the live hand-off just as on a
        // cold update. `finishAssemble` lifts the first gate; dismissing
        // the announcement (`beginArrival`) is the player's "begin".
        if (state.openingEpisode != null)
          Positioned.fill(
            child: Material(
              color: AppColors.bgVoid,
              child: EpisodeAssembleScreen(
                episodeNumber: state.openingEpisode!,
                isNew: state.openingIsNew,
                onDone: () =>
                    ref.read(gameStateProvider.notifier).finishAssemble(),
              ),
            ),
          )
        else if (state.arrivedEpisode != null)
          Positioned.fill(
            child: Material(
              color: AppColors.bgVoid,
              child: EpisodeArrivalScreen(
                episodeNumber: state.arrivedEpisode!,
                clearedEpisode: state.save?.episodeNumber,
                onBegin: () =>
                    ref.read(gameStateProvider.notifier).beginArrival(),
              ),
            ),
          ),
        if (state.cameraEffect != null)
          Positioned.fill(
            child: IgnorePointer(
              child: _GlitchOverlay(effect: state.cameraEffect!),
            ),
          ),
        // Episode 2 hallucination (spec §7): static wash over everything,
        // the 0.3s tear on group→DM crossings, and floating thoughts (§9)
        // over Home/Notes/Inbox alike. All pointer-transparent.
        if (state.hallucinatingCharacter != null)
          const Positioned.fill(child: HallucinationNoise()),
        ScreenTearOverlay(seq: state.glitchTearSeq),
        if (state.floatingThought != null && !topIsChat)
          FloatingThoughtOverlay(thought: state.floatingThought!),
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
        // A hold is either "tap to continue" or "she is waiting for you in the
        // DM". The second one must not throw a black veil over the phone: it is
        // a ping, and the player has to be able to reach the inbox to answer it.
        if (state.interpreterStatus == InterpreterStatus.awaitingInput &&
            state.waitingOnThreadId == null)
          Positioned.fill(
            child: Material(
              color: Colors.black.withValues(alpha: 0.45),
              child: InkWell(
                onTap: () =>
                    ref.read(gameStateProvider.notifier).tapToContinue(),
                child: Center(
                  child: Text(
                    context.tr('common.tap_to_continue'),
                    style: AppTypography.scriptHeading.copyWith(
                      fontSize: 26,
                      color: AppColors.accentTide,
                    ),
                  ),
                ),
              ),
            ),
          ),
        // Phase 3: the voice-note caption pill, bottom-centre,
        // only while subtitles are on. Hosted here so it rides
        // above every route, like the banners around it. The
        // switcher crossfades 150ms per cue change (and in/out
        // with play/pause), keyed by clip + cue so a new cue never
        // pops in over the old one's box.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              reverseDuration: const Duration(milliseconds: 150),
              transitionBuilder: (Widget child, Animation<double> anim) =>
                  FadeTransition(opacity: anim, child: child),
              child: (frame == null || !subtitlesOn || frame.active == null)
                  ? const SizedBox.shrink(
                      key: ValueKey<String>('subtitle-none'),
                    )
                  : SubtitleCaption(
                      key: ValueKey<String>(
                        'subtitle-${frame.clipKey}-${frame.activeIndex}',
                      ),
                      text: frame.active!.text,
                      speaker:
                          frame.showSpeaker ? frame.active!.speaker : null,
                      accent: frame.accent,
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
                      // **Any chapter title is a title card.** This matched the
                      // literal 'EPISODE 2', so Episode 3's card would have been
                      // plain text while Episode 2's was crimson — a styling bug
                      // that only appears once there is a third chapter. Asking
                      // whether the banner names *a* chapter does not go stale.
                      color: _namesAnEpisode(state.showTextBanner!)
                          ? AppColors.accentCrimson
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        // The save on file does not map onto this program (the script
        // changed under it, or it was written against another structure).
        // No interpreter was started — guessing a line would scramble the
        // chat — so the only honest moves are a fresh game or leaving the
        // history to be read as it stands. Above every route, like the
        // puzzle push, because a broken save must not hide behind a screen.
        if (state.saveIncompatible && !_incompatibleDismissed)
          Positioned.fill(
            child: Material(
              color: Colors.black.withValues(alpha: 0.78),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCard,
                        border: Border.all(color: AppColors.slateBorder),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            context.tr('save.incompatible.title'),
                            style: AppTypography.scriptHeading.copyWith(
                              fontSize: 20,
                              color: AppColors.accentCrimson,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.tr('save.incompatible.body'),
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 15,
                              height: 1.45,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 20),
                          ConsoleButton(
                            label: context.tr('save.incompatible.reset'),
                            premium: true,
                            height: 50,
                            onPressed: () {
                              unawaited(
                                ref
                                    .read(gameStateProvider.notifier)
                                    .startNewGame(),
                              );
                            },
                          ),
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: () {
                              setState(() => _incompatibleDismissed = true);
                            },
                            child: Text(
                              context.tr('save.incompatible.later'),
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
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
