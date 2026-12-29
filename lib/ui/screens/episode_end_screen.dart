import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/episode_wait_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/notification_banner.dart' show rootNavigatorKey;
import '../widgets/dossier_header.dart';
import '../widgets/episode_stinger.dart';
import '../widgets/ntb_status_bar.dart';
import 'phone_home_screen.dart';
import '../widgets/store_modal_sheet.dart';
import 'episode_waiting_screen.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/cinematic_episode_widgets.dart';
import 'dart:io' show File, FileMode; // TEMP TRACE

// TEMP TRACE (revert): synchronous file trace for hung-test diagnosis.
void zzTrace(String s) {
  try {
    File('/tmp/zz.trace').writeAsStringSync('LIB $s\n', mode: FileMode.append);
  } catch (_) {}
}

/// Opens the stinger the moment `@end_scene` raises an ending.
///
/// It used to *replace* the app — `if (ending == null) return child; return
/// EpisodeEndScreen();` — which only works when nothing is pushed over the
/// root route. The player finishes the episode inside a conversation, and every
/// conversation is an opaque route, so the door to the door closed: the ending
/// was set, this widget swapped underneath a route nobody could see past, and
/// the whole tail of the episode — the achievement, the title cards, "coming
/// soon", the waiting hub — never appeared. The last message of the episode
/// looked like the end of the game.
///
/// So it pushes on the root navigator, the way the tool and the banners do:
/// above whatever the player is reading, once per ending.
class EpisodeEndScreenGate extends ConsumerStatefulWidget {
  const EpisodeEndScreenGate({required this.child, super.key});

  final Widget child;

  /// What the gate did, for the tests: the failure it guards against is silent
  /// by nature, so it has to be observable from outside.
  @visibleForTesting
  static String debugTrace = '';

  @override
  ConsumerState<EpisodeEndScreenGate> createState() =>
      _EpisodeEndScreenGateState();
}

class _EpisodeEndScreenGateState extends ConsumerState<EpisodeEndScreenGate> {
  String? _shownFor;
  bool _pushing = false;

  void _openStinger(String key) {
    EpisodeEndScreenGate.debugTrace =
        'open[${key.replaceAll(' ', '_')}]|pushing=$_pushing|shown=$_shownFor';
    if (_pushing || _shownFor == key) return;
    _shownFor = key;
    _pushing = true;
    // `WidgetsBinding.instance.addPostFrameCallback` is *not* enough here.
    //
    // The listener that calls this runs while the tree is building, and a
    // callback registered during a build belongs to that same frame — so it can
    // run before the frame is over, and pushing a route there raises
    // "setState() or markNeedsBuild() called during build". The route is then
    // aborted and the stinger never opens, which is the same silence as before
    // wearing a different hat. A zero-length timer always lands after the frame.
    Timer(Duration.zero, () async {
      final NavigatorState? navigator = rootNavigatorKey.currentState;
      EpisodeEndScreenGate.debugTrace += '|mounted=$mounted|nav=${navigator != null}';
      if (!mounted || navigator == null) {
        _pushing = false;
        return;
      }
      try {
        EpisodeEndScreenGate.debugTrace += '|pushing';
        final Object? popped = await navigator.push<Object?>(
          MaterialPageRoute<Object?>(
            builder: (BuildContext _) => const EpisodeEndScreen(),
            fullscreenDialog: true,
          ),
        );
        EpisodeEndScreenGate.debugTrace += '|returned=$popped';
      } catch (error, stack) {
        EpisodeEndScreenGate.debugTrace += '|threw=$error';
        debugPrint('EpisodeEndScreenGate: could not open the stinger: $error\n$stack');
      } finally {
        _pushing = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // Listen, do not decide this in `build`. This widget lives under `home`, so
    // it is offstage the moment the player opens a conversation — and an
    // offstage subtree does not rebuild for a state change. Deciding in `build`
    // would wait for a repaint that never comes, which is how the ending went
    // missing in the first place.
    ref.listenManual<EpisodeEnding?>(
      gameStateProvider.select((GameScreenState state) => state.ending),
      (EpisodeEnding? previous, EpisodeEnding? next) {
        if (next == null) {
          // The ending cleared (a hand-off, a replay): the next finished
          // episode in this session is a new ending and must raise its own
          // stinger. Keyed forever, the gate would swallow it silently.
          _shownFor = null;
          return;
        }
        // One stinger per ending. A resumed finished save lands here again, and
        // re-opening it on every change would trap the player on black.
        _openStinger('${next.title}|${next.nextEpisode}');
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Screen 9 — the episode-end stinger.
///
/// Executes the tail of whichever script ends the season's last installed episode —
/// `@end_scene` is what routes here, so the file name is the episode's business, not
/// this screen's. In order it does:
///
///   `@end_scene`                          → completion checkpoint, top-strip toast
///   `@unlock_achievement <that episode>` → achievement banner
///   `@fade_out duration="3"`             → fade to #000000
///   `@stop_music fade_out="2"`           → crossfade
///   `@music bgm_to_be_continued.mp3`
///   `@fade_in` + `@show_text` × 3        → NO TIDE BACK → the next episode's
///                                          title … → "on its way", then "hang in
///                                          there until the next episode."
///                                          → the cliffhanger card (signal lost,
///                                          last known locations), then the waiting
///                                          screen on the player's tap
///
/// The cards are the ones the interpreter captured from the script (see
/// [GameScreenState.showTextCards]); [defaultStingerCards] is the fallback for a
/// player who arrives here from a finished save rather than a live playthrough.
class EpisodeEndScreen extends ConsumerStatefulWidget {
  const EpisodeEndScreen({super.key});

  @override
  ConsumerState<EpisodeEndScreen> createState() => _EpisodeEndScreenState();
}

class _EpisodeEndScreenState extends ConsumerState<EpisodeEndScreen> {
  bool _synced = false;
  bool _stingerDone = false;
  bool _showCliffhanger = false;
  bool _forceSyncStarted = false;

  @override
  void initState() {
    super.initState();
    unawaited(_forceSync());
  }

  /// `@autosave` already ran inside the interpreter; this is the belt-and-braces
  /// commit that guarantees the checkpoint exists before the waiting screen is
  /// reachable.
  Future<void> _forceSync() async {
    if (_forceSyncStarted) return;
    _forceSyncStarted = true;
    try {
      await ref
          .read(gameStateProvider.notifier)
          .autosaveNow(slotId: AppConfig.completionSlot, force: true);
    } finally {
      if (mounted) setState(() => _synced = true);
    }
  }

  /// The stinger cards are done. The cliffhanger card holds the screen —
  /// signal lost, everyone accounted for — until the player chooses to move
  /// on; the hand-off that follows is the one this screen always made.
  void _enterCliffhanger() {
    if (!mounted || _stingerDone || _showCliffhanger) return;
    setState(() => _showCliffhanger = true);
  }

  Future<void> _openWaitingHub() async {
    zzTrace('openWaiting-enter');
    if (!mounted || _stingerDone) return;
    setState(() => _stingerDone = true);
    final EpisodeEnding? ending = ref.read(gameStateProvider).ending;
    // **Where the stinger hands off depends on whether there is a chapter to hand
    // to.** This used to always open the waiting relay, which is right only at the
    // end of the installed season. With a later episode installed, the player
    // belongs in that chapter — but the hand-off itself (`_startNextEpisode`)
    // only runs inside `resume()`, which the title screen's Continue button and
    // a cold start call, and which nothing in a live session reached. The button
    // said BEGIN THE NEXT CHAPTER and delivered the player to Phone Home with
    // the finished episode's inbox still on screen and no way into the next
    // chapter short of backing out to the title. So run the resume here: it
    // reads the checkpoint this ending just wrote, hands off, and parks the new
    // chapter behind its assemble screen (`openingEpisode`), which the overlay
    // host shows above Phone Home when we land there.
    //
    // The question is "does a chapter follow the one just finished", not
    // `hasNextEpisode` — that one asks what follows the *newest installed*
    // episode, so it is false whenever Episode 2 is the newest thing shipped,
    // including at the end of Episode 1. Asked of the season, the hand-off
    // branch could never run; asked of the cleared episode, it runs exactly
    // when there is somewhere to hand off to.
    final int clearedEpisode =
        ref.read(gameStateProvider.notifier).playerEpisode;
    if (AppConfig.hasInstalledAfter(clearedEpisode)) {
      await ref.read(gameStateProvider.notifier).resume();
      zzTrace('openWaiting-resume-done');
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'phone'),
          builder: (BuildContext _) => const PhoneHomeScreen(),
        ),
        (Route<dynamic> route) => route.isFirst,
      );
      return;
    }
    Navigator.of(context).pushReplacement(
      episodeWaitingRoute(achievementTitle: ending?.title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);

    final List<StingerCard> cards = game.showTextCards.isEmpty
        ? stingerCardsFor(context.l10n)
        : game.showTextCards
            .map(
              (ShowTextLine line) => StingerCard(
                text: line.text,
                duration: line.duration <= 0 ? 3 : line.duration,
                isItalic: line.text.trim().endsWith('.'),
                color: line.text.trim().endsWith('.')
                    ? AppColors.textSecondary
                    : null,
              ),
            )
            .toList(growable: false);

    // Only celebrate an achievement the script actually unlocked. This used to
    // fall back to a generic "Episode Complete" toast, so finishing showed an
    // award card for something the save did not contain.
    // The achievement for the episode the save cleared. Reading Episode 1's
    // achievement here meant the toast appeared for the wrong chapter once a
    // second one shipped.
    // The episode the player is in, derived once and used for every label on this
    // screen. Reading `AppConfig.currentEpisode` meant "the newest chapter that
    // exists", which names the wrong episode as soon as a second one ships: a
    // player finishing Episode 2 would have been congratulated for Episode 3.
    final int clearedEpisode =
        ref.read(gameStateProvider.notifier).playerEpisode;
    final String clearedId =
        AppConfig.episode(clearedEpisode).achievementId ?? 'ach_ep1_clear';
    final bool cleared = game.achievements.contains(clearedId);

    if (_showCliffhanger) {
      return _EpisodeEndCliffhanger(onContinue: _openWaitingHub);
    }

    return EpisodeStinger(
      cards: cards,
      synced: _synced,
      showAchievementToast: cleared,
      achievementTitle: cleared ? AppConfig.episodeLabel(clearedEpisode) : null,
      achievementDescription: cleared
          ? context.l10n.tf(
              'episode_end.completed_desc',
              <String, Object?>{
                'label': AppConfig.episodeLabel(clearedEpisode),
              },
            )
          : null,
      onFinished: _enterCliffhanger,
    );
  }
}

/// The cliffhanger card the stinger lands on: the moment the signal dies,
/// named in the transition screens' one shared voice. Relay offline, the
/// finished episode stamped complete, everyone accounted for under
/// LAST KNOWN LOCATIONS, and the two severed connections left below as an
/// open log the player can still reach into. Moving on is [_EpisodeEndScreenState]'s
/// original hand-off, untouched.
class _EpisodeEndCliffhanger extends ConsumerWidget {
  const _EpisodeEndCliffhanger({required this.onContinue});

  final VoidCallback onContinue;

  Future<void> _openThread(
    BuildContext context,
    WidgetRef ref,
    String threadId,
  ) async {
    ref.read(gameStateProvider.notifier).openThread(threadId);
    await Navigator.of(context).push(chatRoomRoute(threadId, readOnly: true));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EpisodeWaitState wait = ref.watch(episodeWaitProvider);
    final List<CharacterStatus> statuses =
        EpisodeWaitConfig.statusFor(wait.completedEpisodeNumber);
    final String completedLabel =
        AppConfig.episodeLabel(wait.completedEpisodeNumber);

    return Scaffold(
      backgroundColor: CinematicEpisode.bg,
      body: Stack(
        children: <Widget>[
          SafeArea(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 26, 24, 12),
              children: <Widget>[
                Text(
                  context.tr('relay.banner'),
                  style: CinematicEpisode.display(
                    19,
                    CinematicEpisode.red,
                    letterSpacing: 1.4,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('relay.awaiting'),
                  style: CinematicEpisode.body(
                    14,
                    CinematicEpisode.grey,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: CinematicEpisode.green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.tf(
                          'episode_end.completed_line',
                          <String, Object?>{'label': completedLabel},
                        ),
                        style: CinematicEpisode.body(
                          15,
                          CinematicEpisode.green,
                          weight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  height: 1,
                  color: CinematicEpisode.green.withValues(alpha: 0.35),
                ),
                const SizedBox(height: 26),
                Text(
                  context.tr('episode_end.locations'),
                  style: CinematicEpisode.display(
                    13,
                    CinematicEpisode.white,
                    letterSpacing: 2.6,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 14),
                EpisodeStatusGrid(
                  statuses: statuses,
                  onOpenThread: (String threadId) =>
                      _openThread(context, ref, threadId),
                ),
                const SizedBox(height: 26),
                for (final CharacterStatus status in statuses.take(2)) ...<Widget>[
                  Text(
                    switch (status.condition.toUpperCase()) {
                      'SIGNAL LOST' =>
                        context.tr('episode_end.condition_signal_lost'),
                      'CONNECTION SEVERED' => context
                          .tr('episode_end.condition_connection_severed'),
                      'UNREACHABLE' =>
                        context.tr('episode_end.condition_unreachable'),
                      'STANDING BY' =>
                        context.tr('episode_end.condition_standing_by'),
                      'UNAWARE' => context.tr('episode_end.condition_unaware'),
                      'ALIVE — UNREACHABLE' => context
                          .tr('episode_end.condition_alive_unreachable'),
                      _ => status.condition.toUpperCase(),
                    },
                    style: CinematicEpisode.display(
                      13,
                      CinematicEpisode.red,
                      letterSpacing: 1.8,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (status.threadId != null)
                    GestureDetector(
                      onTap: () =>
                          _openThread(context, ref, status.threadId!),
                      behavior: HitTestBehavior.opaque,
                      child: Text(
                        context.tr('episode_end.open_log'),
                        style: CinematicEpisode.body(
                          12,
                          CinematicEpisode.grey,
                          height: 1.3,
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                ],
                Text(
                  context.tr('episode_end.signal_dead'),
                  textAlign: TextAlign.center,
                  style: CinematicEpisode.body(
                    12,
                    CinematicEpisode.grey,
                    height: 1.3,
                    style: FontStyle.italic,
                  ),
                ),
                  ],
                ),
              ),
              // The way forward is pinned to the bottom safe area: at
              // 360x640 the DE/FR headers wrap to two lines and would
              // otherwise push the only exit below the fold.
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 18),
                child: CinematicOutlineButton(
                  // The cleared episode's successor, not the season's: see
                  // `_openWaitingHub`. With Episode 2 the newest installed
                  // chapter, `hasNextEpisode` would label Episode 1's ending
                  // as the season finale.
                  label: AppConfig.hasInstalledAfter(
                          wait.completedEpisodeNumber)
                      ? context.tr('episode_end.next_chapter')
                      : context.tr('episode_end.open_relay'),
                  onPressed: onContinue,
                ),
              ),
            ],
          ),
        ),
        const Positioned.fill(child: FilmGrainOverlay()),
        ],
      ),
    );
  }
}

/// Fallback ending summary, kept for the (rare) case where a player reaches the
/// end while offline and wants to see the trust/case recap later.
///
/// Reachable from the waiting screen's overflow menu; not part of the stinger.
class EpisodeEndSummary extends ConsumerWidget {
  const EpisodeEndSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final EpisodeWaitState wait = ref.watch(episodeWaitProvider);

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.35,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              NtbStatusBar(
                game: ref.watch(gameStateProvider)),
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: context.tr('episode_end.signed_off'),
                  pronouns: AppConfig.episodeLabel(
                    ref.read(gameStateProvider.notifier).playerEpisode,
                  ),
                  initials: '✓',
                  avatarSize: 76,
                  bandHeight: 120,
                  accent: AppColors.accentSuccess,
                  compact: true,
                  // The status bar above carries the back arrow now.
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 4, 26, 40),
                  children: <Widget>[
                    Text(
                      context.tr('episode_end.eyebrow'),
                      style:
                          AppTypography.scriptCaption.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      game.ending?.title ??
                          context.l10n.tf(
                            'episode_end.end_of_title',
                            <String, Object?>{
                              'label': AppConfig.episodeLabel(
                                ref
                                    .read(gameStateProvider.notifier)
                                    .playerEpisode,
                              ),
                            },
                          ),
                      style: AppTypography.scriptHeading.copyWith(fontSize: 30),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: <Widget>[
                        Text(
                          context.tr('episode_end.achievement'),
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 15,
                            color: AppColors.accentPremium,
                          ),
                        ),
                        Text(
                          wait.evidenceLabel.toLowerCase(),
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 15,
                            color: AppColors.accentTide,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Text(
                      context.tr('episode_end.what_they_think'),
                      style: AppTypography.scriptHeading.copyWith(fontSize: 26),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 14),
                    for (final String key in AppConfig.trustCharacters)
                      _TrustLine(
                        name: AppConfig.characterNames[key] ?? key,
                        value: wait.trust[key] ?? 0,
                        max: AppConfig.maxTrust,
                        accent: AppColors.forCharacter(key),
                      ),
                    const SizedBox(height: 20),
                    if (!ref.watch(economyProvider).multimediaUnlocked)
                      GestureDetector(
                        onTap: () =>
                            showStoreModalSheet(context, focusMultimedia: true),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.workspace_premium_rounded,
                                size: 15,
                                color: AppColors.accentPremium,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  context.tr('episode_end.bonus_link'),
                                  style:
                                      AppTypography.scriptCaption.copyWith(
                                    fontSize: 17,
                                    color: AppColors.accentPremium,
                                    decoration: TextDecoration.underline,
                                    decorationColor: AppColors.accentPremium,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr('episode_end.signed'),
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 15,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 28),
                    // Spec §1: the OS bar carries no buttons, so the sign-off
                    // carries its own way out.
                    GestureDetector(
                      onTap: () {
                        unawaited(ref.read(hapticsServiceProvider).closeThud());
                        Navigator.of(context).maybePop();
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: Text(
                            context.tr('episode_end.return_button'),
                            style: TextStyle(
                              fontFamily: 'JetBrainsMono',
                              fontSize: 12,
                              letterSpacing: 2,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One character's standing, written as a tally rather than a progress bar.
class _TrustLine extends StatelessWidget {
  const _TrustLine({
    required this.name,
    required this.value,
    required this.max,
    required this.accent,
  });

  final String name;
  final int value;
  final int max;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    // A row of tally marks: ten ticks, filled to the trust level. Reads like
    // something a person wrote down, not a download bar.
    final int filled = max <= 0
        ? 0
        : ((value / max) * 10).round().clamp(0, 10);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 96,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.scriptBody.copyWith(
                fontSize: 17,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: Row(
              children: <Widget>[
                for (int i = 0; i < 10; i++)
                  Container(
                    width: 3,
                    height: 13,
                    margin: const EdgeInsets.only(right: 4),
                    color: i < filled
                        ? accent.withValues(alpha: 0.9)
                        : AppColors.divider.withValues(alpha: 0.7),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$value',
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 16,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}
