import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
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

/// Screen 4 — Simulated phone inbox.
///
/// The always-on chrome for the game: status bar, thread list and the bottom
/// dock (Messages / Evidence / Hacking Tool / Cloud Save).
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

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _StatusBar(
              game: game,
              coins: economy.coins,
              onStore: () => showStoreModalSheet(context),
              onClose: () {
                // The phone sits on the title screen, which is the route it was
                // opened from. Popping to `isFirst` is therefore always correct:
                // it closes whatever the phone opened (evidence, hacking, store)
                // and lands back on the splash, where CONTINUE now appears.
                final NavigatorState nav = Navigator.of(context);
                nav.popUntil((Route<dynamic> route) => route.isFirst);
              },
            ),
            _TabStrip(
              current: _tab,
              unreadTotal: game.unreadTotal,
              onChanged: (_InboxTab tab) => setState(() => _tab = tab),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.accentTide,
                backgroundColor: AppColors.surfaceCard,
                onRefresh: () => ref.read(economyProvider.notifier).refresh(),
                child: threads.isEmpty
                    ? ListView(
                        children: <Widget>[
                          const SizedBox(height: 120),
                          Center(
                            child: Text(
                              'no active relays',
                              style: AppTypography.scriptCaption.copyWith(fontSize: 16),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: threads.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            const NtbDivider(indent: 78),
                        itemBuilder: (BuildContext context, int index) {
                          final ChatThread thread = threads[index];
                          return _ThreadTile(
                            thread: thread,
                            unread: game.unreadByThread[thread.threadId] ?? 0,
                            typingName: ref
                                .read(gameStateProvider.notifier)
                                .typingNameFor(thread.threadId),
                            onTap: () => _openThread(thread),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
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
                    Text(
                      game.environmentTime,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 14,
                        color: AppColors.textPrimary,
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

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.current,
    required this.onChanged,
    required this.unreadTotal,
  });

  final _InboxTab current;
  final ValueChanged<_InboxTab> onChanged;
  final int unreadTotal;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: <Widget>[
          for (final _InboxTab tab in _InboxTab.values)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(tab),
                behavior: HitTestBehavior.opaque,
                child: Column(
                  children: <Widget>[
                    Text(
                      switch (tab) {
                        _InboxTab.all => 'all',
                        _InboxTab.island => 'island',
                        _InboxTab.home => 'home',
                      },
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 16,
                        color: current == tab
                            ? AppColors.accentTide
                            : AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 1.5,
                      color: current == tab ? AppColors.accentTide : Colors.transparent,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 10),
          if (unreadTotal > 0)
            StatusPill('$unreadTotal NEW', filled: true)
          else
            Text(
              _label,
              style: AppTypography.scriptCaption.copyWith(fontSize: 14),
            ),
        ],
      ),
    );
  }

  String get _label => switch (current) {
        _InboxTab.all => 'all relays',
        _InboxTab.island => 'island',
        _InboxTab.home => 'home',
      };
}

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({
    required this.thread,
    required this.unread,
    required this.onTap,
    this.typingName,
  });

  final ChatThread thread;
  final int unread;
  final VoidCallback onTap;

  /// Who is typing, resolved by the notifier, so a group thread names the
  /// sender instead of saying "someone".
  final String? typingName;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppColors.forCharacter(
      thread.threadId.startsWith('dm_') ? thread.threadId.substring(3) : thread.threadId,
    );
    final bool typing = thread.onlineStatus == ThreadStatus.typing;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 16, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            // A direct message's avatar opens that person's dossier; the group
            // relay has no single person behind it, so it just opens the
            // thread like the rest of the row.
            GestureDetector(
              onTap: thread.isGroup
                  ? null
                  : () {
                      final String id =
                          ChatThreads.characterForThread(thread.threadId);
                      if (CastDirectory.byId(id) == null) return;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (BuildContext _) =>
                              CharacterProfileScreen(characterId: id),
                        ),
                      );
                    },
              child: CharacterAvatar(
                assetPath: thread.avatarPath,
                label: thread.displayName,
                isGroup: thread.isGroup,
                // The records line has no owner: a document glyph, and no
                // presence dot (nobody is online).
                icon: thread.threadId == 'system'
                    ? Icons.article_outlined
                    : null,
                size: 48,
                accent: accent,
                showStatus: !thread.isGroup && thread.threadId != 'system',
                isOnline: thread.onlineStatus != ThreadStatus.offline,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          thread.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.sectionTitle.copyWith(
                            fontSize: 14.5,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (thread.badge != null) ...<Widget>[
                        const SizedBox(width: 7),
                        StatusPill(thread.badge!, color: accent, filled: false),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    typing
                        ? '${(typingName ?? 'someone').toLowerCase()} is typing...'
                        : (thread.lastMessagePreview.isEmpty
                            ? 'Open the relay'
                            : thread.lastMessagePreview),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      fontSize: 12.5,
                      color: typing
                          ? AppColors.accentTide
                          : (unread > 0 ? AppColors.textPrimary : AppColors.textMuted),
                      fontStyle: typing ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  thread.lastUpdatedInGameTime,
                  style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 6),
                if (unread > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accentTide,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '$unread',
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 13,
                        color: AppColors.bgVoid,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else if (typing)
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.4,
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.accentTide),
                    ),
                  ),
              ],
            ),
          ],
        ),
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
