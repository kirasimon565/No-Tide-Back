import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/asset_catalog.dart';
import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/episode_wait_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/store_modal_sheet.dart';
import 'evidence_vault_screen.dart';
import 'phone_home_screen.dart';

/// Screen 9b — the Everbyte-style "next episode in development" waiting screen.
///
/// Shown after the stinger and whenever a finished player taps RESUME RELAY.
/// Everything here is read-only except REPLAY, which starts a new story run
/// without changing the signed-in account's profile or saved archive.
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
        backgroundColor: AppColors.surfacePhone,
        title: Text(
          'Replay ${AppConfig.episodeTitle}?',
          style: AppTypography.scriptHeading.copyWith(fontSize: 26),
        ),
        content: Text(
          'A new broadcast starts from the first scene. Your messages and case '
          'files are rebuilt as you play, and different choices surface '
          'different evidence.\n\n'
          'Your account profile stays. Story messages and case files are rebuilt '
          'as you play again; premium choices and Multimedia findings remain tied '
          'to their purchases.',
          style: AppTypography.scriptBody.copyWith(
            fontSize: 18,
            height: 1.4,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'stay here',
              style: AppTypography.scriptCaption.copyWith(fontSize: 17),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'replay',
              style: AppTypography.scriptBody.copyWith(
                fontSize: 18,
                color: AppColors.accentTide,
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
        MaterialPageRoute<void>(settings: const RouteSettings(name: 'phone'), builder: (BuildContext _) => const PhoneHomeScreen()),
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
        backgroundColor: AppColors.surfacePhone,
        content: Text(
          'studio link copied · ${EpisodeWaitConfig.studioFollowUrl}',
          style: AppTypography.scriptCaption.copyWith(fontSize: 15),
        ),
      ),
    );
  }

  /// The title screen is the app's root, so "back" means unwinding to it rather
  /// than pushing a second copy. With the hub deleted there is no episode-select
  /// screen behind this one, which is exactly why the stack is unwound instead
  /// of pushed onto.
  void _backToHub() {
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final EpisodeWaitState wait = ref.watch(episodeWaitProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final int threadCount = ref.watch(startedThreadCountProvider);

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Image.asset(
              AssetCatalog.titleBackground,
              fit: BoxFit.cover,
              color: AppColors.slateHeader.withValues(alpha: 0.9),
              colorBlendMode: BlendMode.darken,
              errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                  const ColoredBox(color: AppColors.bgVoid),
            ),
          ),
          const Positioned.fill(child: ScanlineOverlay(opacity: 0.04)),
          SafeArea(
            child: Column(
              children: <Widget>[
                // The OS status bar (spec §1) on the page the player sits on
                // between episodes. The way out is the HUB chip under it —
                // the bar itself carries no buttons any more.
                NtbStatusBar(
                  game: ref.watch(gameStateProvider)),
                // Back to the OS hub (see the bar comment above).
                Align(
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    onTap: _backToHub,
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(18, 4, 18, 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 12,
                            color: Color(0xFF9AA7B1),
                          ),
                          SizedBox(width: 6),
                          Text(
                            'HUB',
                            style: TextStyle(
                              fontFamily: 'JetBrainsMono',
                              fontSize: 11,
                              letterSpacing: 1.8,
                              color: Color(0xFF9AA7B1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(0, 10, 0, 34),
                    children: <Widget>[
                    if (widget.fromStinger) _JustFinishedStrip(wait: wait),
                    _RelayBanner(wait: wait),
                    const SizedBox(height: 16),
                    _EpisodeProgressCard(wait: wait),
                    const SizedBox(height: 20),
                    _SectionLabel(
                      kicker: 'last known status · ${wait.lastKnownTime}',
                      title: 'Where everyone is',
                    ),
                    const SizedBox(height: 10),
                    _StatusCarousel(
                      statuses: EpisodeWaitConfig.statusFor(
                          wait.completedEpisodeNumber),
                      onOpenThread: _openThread,
                    ),
                    const SizedBox(height: 22),
                    _SectionLabel(
                      kicker: 'signal dead · nothing new is coming in',
                      title: 'While you wait',
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 26),
                      child: Column(
                        children: <Widget>[
                          _ActionTile(
                            icon: Icons.forum_rounded,
                            label: 'Review chat logs',
                            detail: 'read-only phone · $threadCount threads',
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  settings: const RouteSettings(name: 'phone'),
                                  builder: (BuildContext _) => const PhoneHomeScreen(),
                                ),
                              );
                            },
                          ),
                          _ActionTile(
                            icon: Icons.inventory_2_rounded,
                            label: 'Open evidence vault',
                            detail: '${wait.evidenceLabel.toLowerCase()} · the case board',
                            accent: AppColors.accentTide,
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) => const EvidenceVaultScreen(),
                                ),
                              );
                            },
                          ),
                          _ActionTile(
                            icon: Icons.restart_alt_rounded,
                            label: _replaying
                                ? 'Starting the broadcast…'
                                : 'Replay ${AppConfig.episodeTitle}',
                            detail: StoreSkus.paidEconomyEnabled
                                ? 'keeps ${economy.coins} coins'
                                    '${economy.multimediaUnlocked ? ' + the pack' : ''}'
                                : 'premium content is included',
                            accent: AppColors.accentPremium,
                            onTap: _replaying ? null : _replay,
                          ),
                          _ActionTile(
                            icon: Icons.podcasts_rounded,
                            label: 'Follow EyesWatching Games',
                            detail: AppConfig.nextEpisode == null
                                ? 'season updates'
                                : 'episode ${AppConfig.nextEpisode!.number} '
                                    'release alerts',
                            accent: AppColors.accentSuccess,
                            trailing: Icons.content_copy_rounded,
                            onTap: () => _copyFollowLink(context),
                          ),
                          if (!economy.multimediaUnlocked)
                            _ActionTile(
                              icon: Icons.workspace_premium_rounded,
                              label: 'Bonus files & private DMs',
                              detail: 'the multimedia package',
                              accent: AppColors.accentPremium,
                              onTap: () => showStoreModalSheet(
                                context,
                                focusMultimedia: true,
                              ),
                            ),
                        ],
                      ),
                    ),
                    // The exit is the status bar's back arrow now.
                    const SizedBox(height: 22),
                    Center(
                      child: Text(
                        'NO TIDE BACK · ${AppConfig.studioName}',
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 14,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 4, 26, 12),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.check_rounded,
            size: 14,
            color: AppColors.accentSuccess,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'progress saved · ${AppConfig.episodeTitle} locked in',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 15,
                color: AppColors.accentSuccess,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Crimson "relay offline" pill over a pulsing sonar sweep.
class _RelayBanner extends StatefulWidget {
  const _RelayBanner({required this.wait});

  final EpisodeWaitState wait;

  @override
  State<_RelayBanner> createState() => _RelayBannerState();
}

class _RelayBannerState extends State<_RelayBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  )..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A stamped notice taped to the page: the relay is dead, said in the same
    // hand as the rest of the file. The sonar sweep stays — it is the one piece
    // of living machinery on a page of writing.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _sweep,
              builder: (BuildContext context, Widget? child) {
                return CustomPaint(
                  painter: _SonarPainter(progress: _sweep.value),
                  size: Size.infinite,
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.accentCrimson,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        EpisodeWaitConfig.relayBanner,
                        style: AppTypography.scriptHeading.copyWith(
                          fontSize: 22,
                          color: AppColors.accentCrimson,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  EpisodeWaitConfig.relayBannerDetail.toLowerCase(),
                  style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 1,
                  color: AppColors.accentCrimson.withValues(alpha: 0.25),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.radar_rounded,
                      size: 12,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    // Both halves are unbounded text in the player's hand.
                    // Flexible on each side keeps the coordinates on the row
                    // instead of pushing it off a phone screen.
                    Expanded(
                      child: Text(
                        'last known coordinates',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            AppTypography.scriptCaption.copyWith(fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        EpisodeWaitConfig.lastKnownCoordinates.toLowerCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SonarPainter extends CustomPainter {
  _SonarPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Offset center = Offset(size.width * 0.82, size.height * 0.18);
    final double maxRadius = size.width * 0.55;

    // Static rings.
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (int i = 1; i <= 3; i++) {
      ring.color = AppColors.accentCrimson.withValues(alpha: 0.12 - i * 0.02);
      canvas.drawCircle(center, maxRadius * (i / 3.4), ring);
    }

    // Expanding pulse.
    final double radius = maxRadius * progress;
    ring.color = AppColors.accentCrimson.withValues(alpha: 0.28 * (1 - progress));
    ring.strokeWidth = 1.4;
    canvas.drawCircle(center, radius, ring);

    // Sweep line.
    final double angle = progress * 2 * math.pi - math.pi / 2;
    final Paint sweep = Paint()
      ..shader = LinearGradient(
        colors: <Color>[
          AppColors.accentCrimson.withValues(alpha: 0.0),
          AppColors.accentCrimson.withValues(alpha: 0.22),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: maxRadius));
    canvas.drawLine(
      center,
      center + Offset(math.cos(angle), math.sin(angle)) * maxRadius,
      sweep,
    );
  }

  @override
  bool shouldRepaint(covariant _SonarPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _EpisodeProgressCard extends StatelessWidget {
  const _EpisodeProgressCard({required this.wait});

  final EpisodeWaitState wait;

  @override
  Widget build(BuildContext context) {
    // Written as the closing note of a file, not a dashboard tile: the episode
    // is done, so the page says so and says what is next.
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              const Icon(Icons.check_rounded,
                  size: 15, color: AppColors.accentSuccess),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '${AppConfig.episodeTitle} completed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 17,
                    color: AppColors.accentSuccess,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${wait.completionPercent}%',
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 15,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 1,
            color: AppColors.accentSuccess.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 14),
          Text(
            AppConfig.nextEpisodeTitle,
            style: AppTypography.scriptHeading.copyWith(fontSize: 28),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  'hang in there until the next episode.',
                  style: AppTypography.scriptBody.copyWith(
                    fontSize: 17,
                    height: 1.35,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'in development',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    color: AppColors.accentPremium,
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.kicker, required this.title});

  final String kicker;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            kicker,
            style: AppTypography.scriptCaption.copyWith(fontSize: 14),
          ),
          Text(
            title,
            style: AppTypography.scriptHeading.copyWith(fontSize: 26),
          ),
          const SizedBox(height: 6),
          Container(height: 1, color: AppColors.divider.withValues(alpha: 0.5)),
        ],
      ),
    );
  }
}

/// Horizontally swipeable "last known status" cards.
class _StatusCarousel extends StatelessWidget {
  const _StatusCarousel({required this.statuses, required this.onOpenThread});

  final List<CharacterStatus> statuses;
  final ValueChanged<String> onOpenThread;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // Sized for the written card: portrait line, rule, a three-line place
      // name, the condition and the log link. It used to be a shorter card.
      height: 186,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: statuses.length,
        separatorBuilder: (BuildContext _, int __) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          final CharacterStatus status = statuses[index];
          return _StatusCard(
            status: status,
            onTap: status.threadId == null
                ? null
                : () => onOpenThread(status.threadId!),
          );
        },
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status, this.onTap});

  final CharacterStatus status;
  final VoidCallback? onTap;

  static const Map<String, (IconData, Color)> _signals = <String, (IconData, Color)>{
    'lost': (Icons.signal_wifi_off_rounded, AppColors.accentCrimson),
    'severed': (Icons.link_off_rounded, AppColors.accentCrimson),
    'unreachable': (Icons.portable_wifi_off_rounded, AppColors.accentPremium),
    'standing_by': (Icons.anchor_rounded, AppColors.accentTide),
    'safe': (Icons.home_rounded, AppColors.accentSuccess),
  };

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) =
        _signals[status.signal] ?? (Icons.help_rounded, AppColors.textMuted);
    final Color accent = AppColors.forCharacter(status.characterId);

    // A page torn out of the file: portrait, name in the hand, where they were
    // last seen, and their condition — ruled line under it instead of a card
    // border.
    return SizedBox(
      width: 196,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                CharacterAvatar(
                  assetPath: AssetCatalog.avatar(status.characterId),
                  size: 30,
                  label: status.names,
                  accent: accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status.names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.scriptHeading.copyWith(fontSize: 21),
                  ),
                ),
                Icon(icon, size: 14, color: color),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              height: 1,
              color: AppColors.divider.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 7),
            // Flexible by design: a long place name must shrink, not push the
            // column past the strip's height.
            Expanded(
              child: Text(
                status.location,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.scriptBody.copyWith(
                  fontSize: 16,
                  height: 1.3,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              status.condition,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 15,
                color: color,
              ),
            ),
            if (onTap != null)
              Text(
                'open the log →',
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 14,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.detail,
    this.onTap,
    this.accent = AppColors.textPrimary,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback? onTap;
  final Color accent;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    // An entry in a notebook's index: the act in the player's hand, what it
    // costs or holds underneath, a rule between entries.
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: AppColors.divider.withValues(alpha: 0.4),
              width: 0.7,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 16,
              color: enabled ? accent : AppColors.textMuted,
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
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 19,
                      color: enabled
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                  Text(
                    detail.toLowerCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                  ),
                ],
              ),
            ),
            Icon(
              trailing ?? Icons.chevron_right_rounded,
              size: 16,
              color: enabled ? AppColors.textMuted : AppColors.surfaceElevated,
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
    pageBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondary) {
      return EpisodeWaitingScreen(
        fromStinger: true,
        achievementTitle: achievementTitle,
      );
    },
    transitionsBuilder: (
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
