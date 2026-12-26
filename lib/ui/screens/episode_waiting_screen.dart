import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/constants/store_skus.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/episode_wait_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/cinematic_episode_widgets.dart';
import '../widgets/store_modal_sheet.dart';
import 'evidence_vault_screen.dart';
import 'phone_home_screen.dart';

/// Screen 9b — the "next episode in development" waiting screen.
///
/// Shown after the stinger (once the cliffhanger card has been read) and
/// whenever a finished player taps RESUME RELAY. Everything here is read-only
/// except REPLAY, which starts a new story run without changing the
/// signed-in account's profile or saved archive.
///
/// It sits outside the phone OS, in the transition screens' shared voice: the
/// dead relay in red, the finished episode in green, where everyone was left,
/// and the things a waiting player can still do — chief among them, open the
/// log.
class EpisodeWaitingScreen extends ConsumerStatefulWidget {
  const EpisodeWaitingScreen({
    this.fromStinger = false,
    this.achievementTitle,
    super.key,
  });

  /// True when this screen was pushed straight off the `@end_scene` stinger.
  final bool fromStinger;

  /// Title of the achievement the stinger just unlocked, echoed in the header.
  final String? achievementTitle;

  @override
  ConsumerState<EpisodeWaitingScreen> createState() =>
      _EpisodeWaitingScreenState();
}

class _EpisodeWaitingScreenState extends ConsumerState<EpisodeWaitingScreen> {
  bool _replaying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(audioServiceProvider)
          .playMusic('bgm_to_be_continued.mp3', loop: true, volume: 0.3);
    });
  }

  Future<void> _openThread(String threadId) async {
    ref.read(gameStateProvider.notifier).openThread(threadId);
    await Navigator.of(context).push(chatRoomRoute(threadId, readOnly: true));
  }

  Future<void> _replay() async {
    if (_replaying) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: CinematicEpisode.panel,
        title: Text(
          context.l10n.tf(
            'waiting.replay_title',
            <String, Object?>{'title': AppConfig.episodeTitle},
          ),
          style: CinematicEpisode.body(
            18,
            CinematicEpisode.white,
            weight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        content: Text(
          context.tr('waiting.replay_body'),
          style: CinematicEpisode.body(
            14,
            CinematicEpisode.greyLight,
            height: 1.5,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              context.tr('waiting.stay_here'),
              style: CinematicEpisode.body(
                14,
                CinematicEpisode.grey,
                weight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              context.tr('waiting.replay_word'),
              style: CinematicEpisode.body(
                14,
                CinematicEpisode.cyan,
                weight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _replaying = true);
    try {
      final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
      final NtbParserResult parsed = await ref.read(ntbProgramProvider.future);
      final program = parsed.program;
      // Refresh the account state before replay so the player's current balance
      // and Multimedia entitlement are applied to the new story run.
      await ref.read(economyProvider.notifier).refresh();
      // **Replay restarts the episode, not the season.** `startNewGame` opens the
      // whole installed program at its first line, which with a later episode
      // installed would drop the player back at Episode 1 while the save says they
      // are in Episode 2 - and the hand-off would not fire, because the pointer is
      // no longer on an ending. `startEpisode` opens this chapter's first part with
      // the chapter's own variables reset.
      await notifier.startEpisode(
        program: program,
        episodeNumber: AppConfig.currentEpisode,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'phone'),
          builder: (BuildContext _) => const PhoneHomeScreen(),
        ),
        (Route<dynamic> route) => route.isFirst,
      );
    } finally {
      if (mounted) setState(() => _replaying = false);
    }
  }

  Future<void> _copyFollowLink(BuildContext context) async {
    await Clipboard.setData(
      const ClipboardData(text: EpisodeWaitConfig.studioFollowUrl),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: CinematicEpisode.panel,
        content: Text(
          context.l10n.tf(
            'waiting.copied',
            <String, Object?>{
              'url': EpisodeWaitConfig.studioFollowUrl,
            },
          ),
          style: CinematicEpisode.body(13, CinematicEpisode.greyLight),
        ),
      ),
    );
  }

  void _openChatLogs() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'phone'),
        builder: (BuildContext _) => const PhoneHomeScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EpisodeWaitState wait = ref.watch(episodeWaitProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final int threadCount = ref.watch(startedThreadCountProvider);
    final List<CharacterStatus> statuses =
        EpisodeWaitConfig.statusFor(wait.completedEpisodeNumber);

    return Scaffold(
      backgroundColor: CinematicEpisode.bg,
      body: Stack(
        children: <Widget>[
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 34),
              children: <Widget>[
                if (widget.fromStinger) ...<Widget>[
                  _JustFinishedStrip(wait: wait),
                  const SizedBox(height: 18),
                ],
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: CinematicEpisode.green,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.tf(
                          'waiting.completed_line',
                          <String, Object?>{
                            'title': AppConfig.episodeTitle,
                          },
                        ),
                        style: CinematicEpisode.body(
                          15,
                          CinematicEpisode.green,
                          weight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        context.l10n.tf(
                          'format.percent',
                          <String, Object?>{
                            'n': context.l10n
                                .formatNumber(wait.completionPercent),
                          },
                        ),
                        style: CinematicEpisode.mono(
                          13,
                          CinematicEpisode.grey,
                          letterSpacing: 0.8,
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
                if (AppConfig.nextEpisode != null) ...<Widget>[
                  const SizedBox(height: 18),
                  Text(
                    AppConfig.nextEpisodeTitle,
                    style: CinematicEpisode.display(
                      20,
                      CinematicEpisode.white,
                      letterSpacing: 0.8,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          context.tr('waiting.hang_in_there'),
                          style: CinematicEpisode.body(
                            14,
                            CinematicEpisode.grey,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          context.tr('waiting.in_development'),
                          style: CinematicEpisode.body(
                            13,
                            CinematicEpisode.amber,
                            weight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 28),
                _SectionHeader(title: context.tr('waiting.where_everyone')),
                const SizedBox(height: 16),
                EpisodeStatusGrid(
                  statuses: statuses,
                  onOpenThread: _openThread,
                ),
                const SizedBox(height: 28),
                _SectionHeader(title: context.tr('waiting.while_you_wait')),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: _openChatLogs,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: <Widget>[
                        Text(
                          context.tr('episode_end.open_log'),
                          style: CinematicEpisode.body(
                            14,
                            CinematicEpisode.greyLight,
                            height: 1.3,
                          ).copyWith(
                            decoration: TextDecoration.underline,
                            decorationColor: CinematicEpisode.grey,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.l10n.tf(
                              (threadCount == 1 ||
                                      (threadCount == 0 &&
                                          context.l10n.locale.languageCode ==
                                              'fr'))
                                  ? 'waiting.threads_readonly_one'
                                  : 'waiting.threads_readonly_many',
                              <String, Object?>{
                                'n': context.l10n.formatNumber(threadCount),
                              },
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: CinematicEpisode.mono(
                              11,
                              CinematicEpisode.grey,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _ActionTile(
                  icon: Icons.inventory_2_rounded,
                  label: context.tr('waiting.open_vault'),
                  detail:
                      context.l10n.tf(
                      'waiting.vault_detail',
                      <String, Object?>{
                        'label': wait.evidenceLabel.toLowerCase(),
                      },
                    ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) =>
                            const EvidenceVaultScreen(),
                      ),
                    );
                  },
                ),
                _ActionTile(
                  icon: Icons.restart_alt_rounded,
                  label: _replaying
                      ? context.tr('waiting.starting_broadcast')
                      : context.l10n.tf(
                          'waiting.replay_label',
                          <String, Object?>{
                            'title': AppConfig.episodeTitle,
                          },
                        ),
                  detail: StoreSkus.paidEconomyEnabled
                      ? context.l10n.tf(
                            'waiting.keeps_coins',
                            <String, Object?>{
                              'n': context.l10n.formatNumber(economy.coins),
                            },
                          ) +
                          (economy.multimediaUnlocked
                              ? context.tr('waiting.plus_pack')
                              : '')
                      : context.tr('waiting.premium_included'),
                  onTap: _replaying ? null : _replay,
                ),
                _ActionTile(
                  icon: Icons.podcasts_rounded,
                  label: context.tr('waiting.follow'),
                  detail: AppConfig.nextEpisode == null
                      ? context.tr('waiting.season_updates')
                      : context.l10n.tf(
                          'waiting.release_alerts',
                          <String, Object?>{
                            'n': context.l10n.formatNumber(
                                AppConfig.nextEpisode!.number),
                          },
                        ),
                  trailing: Icons.content_copy_rounded,
                  onTap: () => _copyFollowLink(context),
                ),
                if (!economy.multimediaUnlocked)
                  _ActionTile(
                    icon: Icons.workspace_premium_rounded,
                    label: context.tr('waiting.bonus_label'),
                    detail: context.tr('waiting.multimedia_package'),
                    onTap: () => showStoreModalSheet(
                      context,
                      focusMultimedia: true,
                    ),
                  ),
                const SizedBox(height: 26),
                Center(
                  child: Text(
                    context.l10n.tf(
                        'waiting.footer',
                        <String, Object?>{
                          'studio': AppConfig.studioName.toUpperCase(),
                        },
                      ),
                    style: CinematicEpisode.display(
                      10,
                      CinematicEpisode.grey,
                      letterSpacing: 2.4,
                      height: 1.2,
                    ),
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

/// Thin confirmation strip shown only when arriving straight off the stinger.
class _JustFinishedStrip extends StatelessWidget {
  const _JustFinishedStrip({required this.wait});

  final EpisodeWaitState wait;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const Icon(
          Icons.check_rounded,
          size: 14,
          color: CinematicEpisode.green,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            context.l10n.tf(
                    'waiting.progress_saved',
                    <String, Object?>{'title': AppConfig.episodeTitle},
                  ),
            style: CinematicEpisode.body(
              13,
              CinematicEpisode.grey,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

/// A 16px white section head over a hairline: `Where everyone is`,
/// `While you wait`.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: CinematicEpisode.body(
            16,
            CinematicEpisode.white,
            weight: FontWeight.w600,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 1,
          color: CinematicEpisode.white.withValues(alpha: 0.1),
        ),
      ],
    );
  }
}

/// One entry in the waiting index: the act, what it holds underneath, a
/// hairline below. The chat logs used to be a tile here too; they are the
/// `open the log` link above the index now, which is the same door.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.detail,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: CinematicEpisode.white.withValues(alpha: 0.08),
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color:
                  enabled ? CinematicEpisode.greyLight : CinematicEpisode.grey,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CinematicEpisode.body(
                      15,
                      enabled
                          ? CinematicEpisode.white
                          : CinematicEpisode.grey,
                      weight: FontWeight.w500,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CinematicEpisode.body(
                      12,
                      CinematicEpisode.grey,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              trailing ?? Icons.chevron_right_rounded,
              size: 16,
              color: CinematicEpisode.grey,
            ),
          ],
        ),
      ),
    );
  }
}

/// Convenience route used by the stinger hand-off and the title screen.
Route<void> episodeWaitingRoute({String? achievementTitle}) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 700),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder:
        (BuildContext context,
            Animation<double> animation,
            Animation<double> secondary) {
          return EpisodeWaitingScreen(
            fromStinger: true,
            achievementTitle: achievementTitle,
          );
        },
    transitionsBuilder:
        (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondary,
          Widget child,
        ) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          );
        },
  );
}
