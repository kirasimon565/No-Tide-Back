import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/chat_message.dart';
import '../../models/chat_thread.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/common_widgets.dart';
import '../widgets/store_modal_sheet.dart';
import 'character_profile_screen.dart';
import 'evidence_vault_screen.dart';
import 'hacking_tool_screen.dart';
import 'player_profile_screen.dart';

/// Screen 4 — Simulated phone inbox, laid out as a wall of pinned records.
///
/// The screen is no longer the phone. It is the cliff at night, and the phone
/// is an object in it: a frosted panel hovering over the fog with the player's
/// conversations pinned to it as cards. That distance is the whole point —
/// a full-bleed list reads as a messaging app, a lit panel over dark water
/// reads as evidence you are standing in front of.
enum _InboxTab { all, island, home }

class PhoneInboxScreen extends ConsumerStatefulWidget {
  const PhoneInboxScreen({this.firstLaunch = false, super.key});

  /// True when we came straight from device registration. The flag now only
  /// suppresses the thread auto-close on the first frame; navigation no longer
  /// depends on it, because the title screen is always the route underneath.
  final bool firstLaunch;

  @override
  ConsumerState<PhoneInboxScreen> createState() => _PhoneInboxScreenState();
}

class _PhoneInboxScreenState extends ConsumerState<PhoneInboxScreen> {
  _InboxTab _tab = _InboxTab.all;

  @override
  void initState() {
    super.initState();
    // A first launch landing on top of the list is wrong twice over: the scene
    // is already running behind the list, and the thread it would show is the
    // one registration just opened. Closing it here means the relay stays live
    // and the unread counts survive the hand-off.
    if (widget.firstLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final GameScreenState game = ref.read(gameStateProvider);
        if (game.openThreadId == null) return;
        ref.read(gameStateProvider.notifier).closeThread();
      });
    }
  }

  ChatCategory? get _category => switch (_tab) {
        _InboxTab.all => null,
        _InboxTab.island => ChatCategory.island,
        _InboxTab.home => ChatCategory.home,
      };

  Future<void> _openThread(ChatThread thread) async {
    await ref.read(gameStateProvider.notifier).openThread(thread.threadId);
    if (!mounted) return;
    await _pushThread(thread);
  }

  Future<void> _pushThread(ChatThread thread) async {
    await Navigator.of(context).push(chatRoomRoute(thread.threadId));
    // Returning to the inbox clears the open thread so unread badges resume —
    // but only if nothing has opened a different one in the meantime (a pending
    // choice can move the story to another conversation while this route is
    // unwinding).
    if (ref.read(gameStateProvider).openThreadId == thread.threadId) {
      ref.read(gameStateProvider.notifier).closeThread();
    }
  }

  /// The choice thread this inbox has already navigated to, so it follows each
  /// pending choice once instead of on every rebuild.
  String? _followedChoiceThread;

  /// The choice thread a follow has already been queued for, so a rebuild
  /// cannot queue the same one twice before the post-frame callback runs.
  String? _scheduledChoiceThread;

  /// Guards the pop-then-follow path against re-entering while it unwinds.
  bool _following = false;

  /// Opens the conversation a script choice belongs to.
  ///
  /// A choice is asked inside a specific thread, and the chat screen gates its
  /// drawer on that thread being the open one. When the script moves to a DM the
  /// player has not got on screen — which happens on every `@ui open` the player
  /// did not perform themselves — the choice used to have nowhere to appear, so
  /// the story carried on without them. Following the scripted conversation
  /// means the drawer is always reachable.
  Future<void> _followChoiceThread(String threadId) async {
    _scheduledChoiceThread = null;
    if (!mounted) return;
    final GameScreenState game = ref.read(gameStateProvider);
    // Answered (or replaced) while this was queued.
    if (game.pendingChoiceThread != threadId) return;

    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route == null) return;

    // The choice belongs to the conversation that is already open: the player
    // is in it and something (the premium gate's store sheet) is covering it.
    // Leave the stack alone — the drawer is underneath and appears when the
    // sheet closes.
    if (game.openThreadId == threadId) {
      _followedChoiceThread = threadId;
      return;
    }

    if (!route.isCurrent) {
      // The player is standing in a different conversation. Popping back to
      // this inbox is the only way to reach the right one; the follow is queued
      // again by the next build once the inbox is on top. `_pushThread`'s
      // `await` resolves on that same pop, so this cannot run twice.
      if (_following) return;
      _following = true;
      try {
        Navigator.of(context).popUntil((Route<dynamic> r) => r == route);
      } finally {
        _following = false;
      }
      return;
    }

    final ChatThread? thread =
        game.thread(threadId) ?? ChatThreads.byId(threadId);
    if (thread == null) return;
    await ref.read(gameStateProvider.notifier).openThread(thread.threadId);
    if (!mounted) return;
    _followedChoiceThread = threadId;
    await _pushThread(thread);
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final List<ChatThread> threads = ref.watch(visibleThreadsProvider(_category));

    final String? choiceThread = game.pendingChoiceThread;
    // Answered: forget the thread, so the next choice in the same conversation
    // is followed again.
    if (choiceThread == null) _followedChoiceThread = null;
    if (choiceThread != null &&
        choiceThread != _followedChoiceThread &&
        choiceThread != _scheduledChoiceThread) {
      _scheduledChoiceThread = choiceThread;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _followChoiceThread(choiceThread);
      });
    }

    // The cliff, then the water, then the glass. Everything above the backdrop
    // is laid out by hand rather than by a Column, because the panel has to sit
    // *in* the scene: the status bar floats over the fog at the top, the dock
    // over it at the bottom, and the panel is the only opaque thing on screen.
    return Scaffold(
      backgroundColor: AppColors.bootBlack,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const InboxBackdrop(),
          SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                // The bar floats over the sky now instead of sitting on a solid
                // header, so it carries its own wash: a hairline scrim behind
                // the clock and the battery, fading into the scene.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Colors.black.withValues(alpha: 0.55),
                        Colors.black.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  child: _StatusBar(
                    game: game,
                    coins: economy.coins,
                    onStore: () => showStoreModalSheet(context),
                    onClose: () {
                      // The phone sits on the title screen, which is the route
                      // it was opened from. Popping to `isFirst` is therefore
                      // always correct: it closes whatever the phone opened
                      // (evidence, hacking, store) and lands back on the splash,
                      // where CONTINUE now appears.
                      final NavigatorState nav = Navigator.of(context);
                      nav.popUntil((Route<dynamic> route) => route.isFirst);
                    },
                  ),
                ),
                // The panel takes the middle of the frame but never the whole
                // width: the fog has to stay visible on both sides or the phone
                // stops reading as an object in a place.
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: Padding(
                        // Wider margins than the first pass: at 14dp the slab
                        // sat almost edge to edge and read as the screen again
                        // rather than as an object held in front of one.
                        padding: const EdgeInsets.fromLTRB(26, 6, 26, 12),
                        child: _RelayPanel(
                          key: const Key('relay_board_panel'),
                          tab: _tab,
                          unreadTotal: game.unreadTotal,
                          onTab: (_InboxTab tab) => setState(() => _tab = tab),
                          onRefresh: () =>
                              ref.read(economyProvider.notifier).refresh(),
                          children: <Widget>[
                            for (final ChatThread thread in threads)
                              _RelayCard(
                                thread: thread,
                                unread: game.unreadByThread[thread.threadId] ?? 0,
                                lastMessage: ref
                                    .read(gameStateProvider.notifier)
                                    .lastMessageFor(thread.threadId),
                                typingName: ref
                                    .read(gameStateProvider.notifier)
                                    .typingNameFor(thread.threadId),
                                onTap: () => _openThread(thread),
                              ),
                            if (threads.isEmpty) const _EmptyBoard(),
                          ],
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
      bottomNavigationBar: _BottomDock(
        unreadTotal: game.unreadTotal,
        evidenceCount: game.evidence.length,
        onInbox: () {},
        onVault: () => _push(const EvidenceVaultScreen()),
        onHacking: () => _push(
          const HackingToolScreen(
            puzzleId: 'manual_relay_probe',
            difficulty: 'medium',
            targetFile: 'vid_abigail_corrupted_01.mp4',
            manual: true,
          ),
        ),
        onCloud: () => _showCloudSheet(context),
        onProfile: () => _push(const PlayerProfileScreen()),
      ),
    );
  }

  void _push(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => screen));
  }

  Future<void> _showCloudSheet(BuildContext context) async {
    final GameScreenState game = ref.read(gameStateProvider);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfacePhone,
      builder: (BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SectionHeading(kicker: 'cloud relay', title: 'Save status'),
              const SizedBox(height: 16),
              _cloudRow('last checkpoint', game.save?.environmentTime ?? '—'),
              _cloudRow('scene', game.save?.currentSceneLabel ?? 'ep1_start'),
              _cloudRow(
                'part',
                '${game.save?.partNumber ?? 1} of 4',
              ),
              _cloudRow(
                'last sync',
                game.lastSyncedAt == null
                    ? 'not synced this session'
                    : '${game.lastSyncedAt!.hour.toString().padLeft(2, '0')}:'
                        '${game.lastSyncedAt!.minute.toString().padLeft(2, '0')}',
              ),
              const SizedBox(height: 16),
              // A written action, not a Material filled button: this sheet was
              // the last place the console voice survived in the inbox.
              GestureDetector(
                onTap: () async {
                  await ref.read(gameStateProvider.notifier).autosaveNow(force: true);
                  if (context.mounted) Navigator.of(context).pop();
                },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Text(
                        'force a cloud sync',
                        style: AppTypography.scriptBody.copyWith(
                          fontSize: 19,
                          color: AppColors.accentTide,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.cloud_upload_rounded,
                        size: 18,
                        color: AppColors.accentTide,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cloudRow(String key, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 130,
              child: Text(
                key,
                style: AppTypography.scriptCaption.copyWith(fontSize: 14),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: AppTypography.scriptBody.copyWith(
                  fontSize: 16,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.game,
    required this.coins,
    required this.onStore,
    required this.onClose,
  });

  final GameScreenState game;
  final int coins;

  /// The coins pill opens the store: that is the only place the balance and
  /// the Multimedia Package can actually be changed.
  final VoidCallback onStore;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bool interfering = game.signalStrength <= 2;
    return GlassChrome(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 8),
        child: Row(
          children: <Widget>[
            InkResponse(
              onTap: onClose,
              radius: 22,
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(Icons.arrow_back_ios_new_rounded, size: 15, color: AppColors.textSecondary),
              ),
            ),
            Expanded(
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        game.environmentTime,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 14,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(width: 1, height: 9, color: AppColors.divider),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        game.environmentLocation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: interfering ? AppColors.accentCrimson : AppColors.accentSuccess,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        interfering ? 'relay interference' : game.networkStatus,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 13,
                          color: interfering
                              ? AppColors.accentCrimson
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              ),
            ),
            // Coins and the pack are one control: the single icon opens the
            // store, and the balance reads as part of it rather than as a
            // second, separate tap target.
            const SizedBox(width: 8),
            _CoinsPill(coins: coins, onTap: onStore),
            const SizedBox(width: 12),
            _SignalBars(strength: game.signalStrength),
            const SizedBox(width: 8),
            _Battery(level: game.batteryLevel),
          ],
        ),
      ),
    );
  }
}

/// One icon for the economy.
///
/// The bar used to carry two: a coin for the balance and a folder for the
/// pack. They opened the same sheet, so they are now a single pill — the
/// balance is a read-out inside it, not a second button.
class _CoinsPill extends StatelessWidget {
  const _CoinsPill({required this.coins, required this.onTap});

  final int coins;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: onTap,
      radius: 24,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.accentPremium.withValues(alpha: 0.10),
          border: Border.all(
            color: AppColors.accentPremium.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.toll_rounded,
              size: 14,
              color: AppColors.accentPremium.withValues(alpha: 0.95),
            ),
            const SizedBox(width: 5),
            Text(
              '$coins',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 14,
                color: AppColors.accentPremium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignalBars extends StatelessWidget {
  const _SignalBars({required this.strength});

  final int strength;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (int i = 0; i < 4; i++)
          Container(
            width: 2.6,
            height: 4.0 + i * 3.0,
            margin: const EdgeInsets.only(left: 1.6),
            decoration: BoxDecoration(
              color: i < strength ? AppColors.accentTide : AppColors.textMuted.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        if (strength >= 3) ...<Widget>[
          const SizedBox(width: 4),
          Text('5G', style: AppTypography.monoCaption.copyWith(fontSize: 8)),
        ],
      ],
    );
  }
}

class _Battery extends StatelessWidget {
  const _Battery({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 18,
          height: 9,
          padding: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.textSecondary, width: 1),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (level / 100).clamp(0.05, 1.0).toDouble(),
              child: Container(
                decoration: BoxDecoration(
                  color: level < 20 ? AppColors.accentCrimson : AppColors.textSecondary,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text('$level%', style: AppTypography.monoCaption.copyWith(fontSize: 7.5)),
      ],
    );
  }
}

/// The scene behind the phone: the cliff at night, the water under it, and a
/// fog bank that drifts.
///
/// The art is the title screen's plate, reused rather than redrawn — it is the
/// same island, and the player has already been taught to read it as "the
/// place". Two things make it a background instead of a picture: it is dimmed
/// and blurred to within an inch of abstraction, so no detail competes with
/// the panel, and a slow parallax drift keeps it moving. A still photograph
/// behind a still panel looks like a screenshot; something moving behind glass
/// looks like a window.
class InboxBackdrop extends StatefulWidget {
  const InboxBackdrop({super.key});

  @override
  State<InboxBackdrop> createState() => _InboxBackdropState();
}

class _InboxBackdropState extends State<InboxBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The drift is decoration; anyone who has told the OS to stop animating
    // things gets the still frame rather than a slower one. Decided here and
    // not in build, because starting and stopping a ticker is a side effect.
    if (MediaQuery.of(context).disableAnimations) {
      if (_drift.isAnimating) _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: AppColors.bootBlack),
          AnimatedBuilder(
            animation: _drift,
            builder: (BuildContext context, Widget? child) {
              final double t = _drift.value;
              return Transform.scale(
                // 1.14 -> 1.02: the plate is oversized so the drift can never
                // uncover an edge, and the scale *is* the parallax.
                scale: 1.14 - 0.06 * t,
                child: Transform.translate(
                  offset: Offset(0, 10 - 20 * t),
                  child: child,
                ),
              );
            },
            child: ImageFiltered(
              // Blurred to within an inch of abstraction: no detail on the
              // cliff is allowed to compete with the panel in front of it.
              imageFilter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
              // The plate is a moonlit night scene, which is the right art and
              // far too dark to survive being covered by a slab. Lifted here,
              // once, rather than by shipping a second brighter asset: fog you
              // can see is the whole point of the backdrop.
              child: ColorFiltered(
                colorFilter: const ColorFilter.matrix(<double>[
                  1.55, 0, 0, 0, 16,
                  0, 1.55, 0, 0, 22,
                  0, 0, 1.62, 0, 32,
                  0, 0, 0, 1, 0,
                ]),
                child: Image.asset(
                  AssetCatalog.titleBackground,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (
                    BuildContext context,
                    Object error,
                    StackTrace? stack,
                  ) =>
                      const ColoredBox(color: AppColors.bootBlack),
                ),
              ),
            ),
          ),
          // Mood: darken toward the edges so the panel is the brightest thing
          // in the frame — but only enough to steer the eye. The first pass
          // stacked three heavy layers over an already-dark plate and crushed
          // the cliff to black: the scene has to be legible, or the screen is
          // just a phone on a black rectangle.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 0.95,
                colors: <Color>[Color(0x00000000), Color(0x7A000000)],
                stops: <double>[0.10, 1.0],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  // Behind the status bar only: it is read against the sky.
                  Color(0x7A000000),
                  Color(0x00000000),
                  Color(0x33000000),
                ],
                stops: <double>[0.0, 0.30, 1.0],
              ),
            ),
          ),
          // The fog bank the phone is hanging in. A soft pool of cold light
          // behind the slab's centre: without it the plate reads as a flat dark
          // rectangle and the glass has nothing to lift, so the panel looks
          // pasted on instead of hovering. This is the one light in the scene
          // that is not the moon.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.0, -0.12),
                radius: 0.78,
                colors: <Color>[Color(0x1A9FC0D8), Color(0x00000000)],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.35, 0.55),
                radius: 0.7,
                colors: <Color>[Color(0x108FB4CC), Color(0x00000000)],
              ),
            ),
          ),
          // One red source high and off-centre: the tower's warning lights,
          // smeared by fog. Faint, and it is what keeps the frame from being
          // monochrome blue.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.45, -0.35),
                radius: 0.55,
                colors: <Color>[
                  AppColors.accentCrimson.withValues(alpha: 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          const SlateNoise(opacity: 0.05, spacing: 3),
        ],
      ),
    );
  }
}

/// The phone as an object: a frosted slab with the conversations pinned inside.
///
/// The blur behind the fill is what makes it read as glass — the fog on the
/// panel is the fog behind it, smeared, not a grey rectangle. The hairline edge
/// and the drop shadow do the rest: one light-catching top edge and a shadow
/// deep enough to lift the slab off the scene.
class _RelayPanel extends StatelessWidget {
  const _RelayPanel({
    super.key,
    required this.tab,
    required this.unreadTotal,
    required this.onTab,
    required this.onRefresh,
    required this.children,
  });

  final _InboxTab tab;
  final int unreadTotal;
  final ValueChanged<_InboxTab> onTab;
  final Future<void> Function() onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.72),
            blurRadius: 34,
            spreadRadius: 2,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: reduceMotion ? 10 : 18,
            sigmaY: reduceMotion ? 10 : 18,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              // Cold, almost opaque: the fog is visible as a *presence* behind
              // the panel, not as a texture competing with the text.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  const Color(0xFF1A2430).withValues(alpha: 0.62),
                  const Color(0xFF111A22).withValues(alpha: 0.78),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
                width: 0.9,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: <Widget>[
                _PanelHeader(tab: tab, unreadTotal: unreadTotal, onTab: onTab),
                Expanded(
                  child: RefreshIndicator(
                    color: AppColors.accentCrimson,
                    backgroundColor: const Color(0xFF1B242C),
                    onRefresh: onRefresh,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: children,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel title, the three filters, and the unread count.
///
/// The title is the one piece of console voice on the screen, and it is doing
/// work: it says what the cards are, so they do not have to.
///
/// It is deliberately *not* called the case board: that name already belongs to
/// the evidence vault (`episode_waiting_screen.dart` names it, and so does the
/// store copy), and one game cannot have two of them. "Relay" is the fiction's
/// own word for a conversation, so the inbox names its traffic.
class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.tab,
    required this.unreadTotal,
    required this.onTab,
  });

  final _InboxTab tab;
  final int unreadTotal;
  final ValueChanged<_InboxTab> onTab;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(width: 3, height: 14, color: AppColors.accentCrimson),
              const SizedBox(width: 9),
              // Wide letter-spacing is the first thing to break on a narrow
              // phone, and a header is not worth a layout warning: the status
              // is left out entirely when there is nothing to report, and the
              // title scales rather than clipping to "RELAY T...".
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'RELAY TRAFFIC',
                    maxLines: 1,
                    style: AppTypography.label.copyWith(
                      fontSize: 11,
                      letterSpacing: 2.4,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              if (unreadTotal > 0) ...<Widget>[
                const SizedBox(width: 10),
                StatusPill('$unreadTotal NEW',
                    color: AppColors.accentCrimson, filled: true),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              for (final _InboxTab option in _InboxTab.values)
                _FilterTab(
                  label: switch (option) {
                    _InboxTab.all => 'all',
                    _InboxTab.island => 'island',
                    _InboxTab.home => 'home',
                  },
                  selected: tab == option,
                  onTap: () => onTab(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = selected ? AppColors.textPrimary : AppColors.textMuted;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 2),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.transparent,
            border: Border.all(
              color: selected
                  ? Colors.white.withValues(alpha: 0.22)
                  : Colors.white.withValues(alpha: 0.08),
              width: 0.7,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            label,
            style: AppTypography.label.copyWith(
              fontSize: 9.5,
              letterSpacing: 1.4,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// One conversation, as evidence.
///
/// Left to right: who, what they last said, and a photograph of it if the last
/// thing they sent was one. The thumbnail is the reason the card exists — the
/// inbox used to say `[media]` in grey, which is a filing decision, not a
/// story beat. Being able to see the red flowers from the board is the beat.
class _RelayCard extends StatelessWidget {
  const _RelayCard({
    required this.thread,
    required this.unread,
    required this.onTap,
    this.lastMessage,
    this.typingName,
  });

  final ChatThread thread;
  final int unread;
  final VoidCallback onTap;
  final ChatMessage? lastMessage;

  /// Who is typing, resolved by the notifier, so a group thread names the
  /// sender instead of saying "someone".
  final String? typingName;

  @override
  Widget build(BuildContext context) {
    final String characterId = ChatThreads.characterForThread(thread.threadId);
    final Color accent = AppColors.forCharacter(characterId);
    final bool typing = thread.onlineStatus == ThreadStatus.typing;
    final bool fresh = unread > 0;
    final ChatMessage? media =
        (lastMessage != null && lastMessage!.isImage) ? lastMessage : null;

    // An unread card is lit from its left edge and carries a red rim; a read one
    // is plain glass. The glow is a soft outer shadow rather than a thicker
    // border, so "new" reads as heat rather than as an outline.
    final Widget card = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Material(
        color: Colors.transparent,
        // Ink under the InkWell, not inside it: the ripple paints on the
        // Material, so a decorated child would cover every splash.
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              // Opaque enough to be a card, thin enough to be glass. The fill
              // used to be almost fully transparent, which meant the red glow
              // drawn *behind* the card showed straight through it: the rim was
              // meant to be the signal and the whole slab went maroon. These are
              // frosted, not tinted — warm-tinted slate for unread, cool for
              // read — so the glow stays outside the edge where it belongs.
              colors: fresh
                  ? <Color>[
                      const Color(0xFF3B2027).withValues(alpha: 0.78),
                      const Color(0xFF1B232D).withValues(alpha: 0.88),
                    ]
                  : <Color>[
                      const Color(0xFF2C3742).withValues(alpha: 0.66),
                      const Color(0xFF202A34).withValues(alpha: 0.74),
                    ],
            ),
            border: Border.all(
              color: fresh
                  ? AppColors.accentCrimson.withValues(alpha: 0.70)
                  : Colors.white.withValues(alpha: 0.13),
              width: fresh ? 1.1 : 0.9,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: InkWell(
            onTap: onTap,
            splashColor: accent.withValues(alpha: 0.10),
            highlightColor: Colors.white.withValues(alpha: 0.03),
            child: Stack(
              children: <Widget>[
                // The lit left edge of an unread card.
                if (fresh)
                  Positioned(
                    left: 0,
                    top: 10,
                    bottom: 10,
                    child: Container(
                      width: 2,
                      color: AppColors.accentCrimson.withValues(alpha: 0.9),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      _CardAvatar(
                        thread: thread,
                        accent: accent,
                        onTap: () => _openDossier(context),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _CardText(
                          thread: thread,
                          unread: unread,
                          typing: typing,
                          typingName: typingName,
                          accent: accent,
                          lastMessage: lastMessage,
                        ),
                      ),
                      if (media != null) ...<Widget>[
                        const SizedBox(width: 10),
                        _CardThumbnail(message: media),
                      ] else if (unread > 0) ...<Widget>[
                        const SizedBox(width: 8),
                        _UnreadBadge(count: unread),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: fresh
            ? <BoxShadow>[
                BoxShadow(
                  color: AppColors.accentCrimson.withValues(alpha: 0.30),
                  blurRadius: 16,
                  spreadRadius: -2,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: card,
    );
  }

  /// A direct message's portrait opens that person's dossier; the group relay
  /// has no single person behind it, so the tap falls through to the card.
  void _openDossier(BuildContext context) {
    if (thread.isGroup) {
      onTap();
      return;
    }
    final String id = ChatThreads.characterForThread(thread.threadId);
    if (CastDirectory.byId(id) == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => CharacterProfileScreen(characterId: id),
      ),
    );
  }
}

/// The portrait, squared off rather than circled.
///
/// Round avatars are a chat app. A square plate with a hairline border is a
/// photograph pinned to a board, which is the thing this screen is imitating.
class _CardAvatar extends StatelessWidget {
  const _CardAvatar({
    required this.thread,
    required this.accent,
    required this.onTap,
  });

  final ChatThread thread;
  final Color accent;
  final VoidCallback onTap;

  static const double _size = 54;

  @override
  Widget build(BuildContext context) {
    final bool typing = thread.onlineStatus == ThreadStatus.typing;
    final bool online = thread.onlineStatus == ThreadStatus.online || typing;
    final String id = ChatThreads.characterForThread(thread.threadId);

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: _size,
        height: _size,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: accent.withValues(alpha: 0.45), width: 0.8),
                color: AppColors.surfaceElevated,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: thread.avatarPath.isEmpty || thread.isGroup
                    ? Center(
                        child: Icon(
                          thread.threadId == 'system'
                              ? Icons.article_outlined
                              : Icons.groups_2_outlined,
                          size: 24,
                          color: accent,
                        ),
                      )
                    : Image.asset(
                        thread.avatarPath,
                        width: _size,
                        height: _size,
                        fit: BoxFit.cover,
                        cacheWidth: (_size * 3).round(),
                        errorBuilder: (BuildContext context, Object error,
                                StackTrace? stack) =>
                            Center(
                          child: Text(
                            id.isEmpty ? '?' : id[0].toUpperCase(),
                            style: AppTypography.label.copyWith(color: accent),
                          ),
                        ),
                      ),
              ),
            ),
            if (online)
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: typing ? AppColors.accentTide : AppColors.accentSuccess,
                    border: Border.all(color: const Color(0xFF141C22), width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CardText extends StatelessWidget {
  const _CardText({
    required this.thread,
    required this.unread,
    required this.typing,
    required this.typingName,
    required this.accent,
    this.lastMessage,
  });

  final ChatThread thread;
  final int unread;
  final bool typing;
  final String? typingName;

  /// The sender's own colour, worn by the role line. Not decoration: in a
  /// group thread two cards can share a role, and the tint is what tells them
  /// apart at a glance.
  final Color accent;

  /// The newest line, for its stamp when the thread row has none.
  final ChatMessage? lastMessage;

  String get _stampFor {
    if (thread.lastUpdatedInGameTime.isNotEmpty) {
      return thread.lastUpdatedInGameTime;
    }
    final String stamp = lastMessage?.inGameTimestamp ?? '';
    return stamp.isEmpty ? 'no signal yet' : stamp;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // The name gets the line to itself. Side by side with its own badge it
        // ellipsised to "Sector Fo..." while a SECTOR FOUR plate took the
        // room — the one word that identifies the conversation, lost to its
        // caption.
        Text(
          thread.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.sectionTitle.copyWith(
            fontSize: 15.5,
            height: 1.18,
            color: AppColors.textPrimary,
          ),
        ),
        if (thread.badge != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            thread.badge!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelDim.copyWith(
              fontSize: 9,
              letterSpacing: 1.4,
              color: accent.withValues(alpha: 0.9),
            ),
          ),
        ],
        const SizedBox(height: 5),
        if (typing)
          Row(
            children: <Widget>[
              TypingDots(color: AppColors.accentTide, size: 3, gap: 3),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${(typingName ?? 'someone').toLowerCase()} is typing...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    fontSize: 12.5,
                    color: AppColors.accentTide,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          )
        else
          Text(
            thread.lastMessagePreview.isEmpty
                ? 'Open the relay'
                : thread.lastMessagePreview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 13.5,
              height: 1.38,
              color: unread > 0 ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        const SizedBox(height: 7),
        Row(
          children: <Widget>[
            Text(
              // The row's own stamp, then the message's: a conversation
              // restored from the mirror has messages before it has a row
              // time, and "no signal yet" on a card full of traffic is a lie
              // the player can see.
              _stampFor,
              style: AppTypography.labelDim.copyWith(
                fontSize: 9.5,
                letterSpacing: 1.0,
                color: unread > 0 ? AppColors.textSecondary : AppColors.textMuted,
              ),
            ),
            if (thread.isLockedOrLost) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                'RELAY LOST',
                style: AppTypography.labelDim.copyWith(
                  fontSize: 8.5,
                  letterSpacing: 1.1,
                  color: AppColors.accentCrimson,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// The photograph, if the last thing they sent was one.
///
/// Small, washed in the card's colour, and dimmed behind a scrim so it reads as
/// a glimpse stuck to the board rather than a picture to look at here — the
/// full image opens in the conversation.
class _CardThumbnail extends StatelessWidget {
  const _CardThumbnail({required this.message});

  final ChatMessage message;

  static const double _side = 54;

  @override
  Widget build(BuildContext context) {
    final String? path = message.mediaPath;
    final bool hidden = path == null || path.isEmpty || message.needsDecryption;

    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        width: _side,
        height: _side,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (hidden)
              ColoredBox(
                color: AppColors.surfaceElevated,
                child: Icon(
                  message.needsDecryption
                      ? Icons.lock_outline_rounded
                      : Icons.image_not_supported_outlined,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              )
            else
              Image.asset(
                path,
                fit: BoxFit.cover,
                cacheWidth: (_side * 3).round(),
                errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                    const ColoredBox(color: AppColors.surfaceElevated),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                  width: 0.8,
                ),
                borderRadius: BorderRadius.circular(7),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.35),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.accentCrimson,
        borderRadius: BorderRadius.circular(12),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.accentCrimson.withValues(alpha: 0.45),
            blurRadius: 10,
          ),
        ],
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppTypography.label.copyWith(
          fontSize: 10,
          color: Colors.white,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Nothing has written to the player yet.
class _EmptyBoard extends StatelessWidget {
  const _EmptyBoard();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 70, 8, 8),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.forum_outlined,
            size: 26,
            color: AppColors.textMuted.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 12),
          Text(
            'no active relays',
            style: AppTypography.label.copyWith(
              fontSize: 10,
              letterSpacing: 2,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'the island has not written to you yet',
            textAlign: TextAlign.center,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 12.5,
              color: AppColors.textMuted.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomDock extends StatelessWidget {
  const _BottomDock({
    required this.unreadTotal,
    required this.evidenceCount,
    required this.onInbox,
    required this.onVault,
    required this.onHacking,
    required this.onCloud,
    required this.onProfile,
  });

  final int unreadTotal;
  final int evidenceCount;
  final VoidCallback onInbox;
  final VoidCallback onVault;
  final VoidCallback onHacking;
  final VoidCallback onCloud;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfacePhone,
        border: Border(
          top: BorderSide(color: AppColors.divider.withValues(alpha: 0.9), width: 0.7),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: <Widget>[
              _DockItem(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'messages',
                active: true,
                badge: unreadTotal,
                onTap: onInbox,
              ),
              _DockItem(
                icon: Icons.folder_copy_outlined,
                label: 'evidence',
                badge: evidenceCount,
                onTap: onVault,
              ),
              _DockItem(
                icon: Icons.terminal_rounded,
                label: 'hacking',
                onTap: onHacking,
              ),
              _DockItem(
                icon: Icons.cloud_queue_rounded,
                label: 'cloud',
                onTap: onCloud,
              ),
              // The profile only lives here and on the splash; the hub that used
              // to own the avatar is gone.
              _DockItem(
                icon: Icons.person_outline_rounded,
                label: 'profile',
                onTap: onProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final Color color = active ? AppColors.accentTide : AppColors.textMuted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 1.5,
              width: active ? 22 : 0,
              color: AppColors.accentTide,
            ),
            const Spacer(),
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(icon, size: 20, color: color),
                if (badge > 0)
                  Positioned(
                    right: -8,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.accentCrimson,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge > 99 ? '99+' : '$badge',
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 12,
                color: color,
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}
