import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/chat_message.dart';
import '../../models/chat_thread.dart';
import '../../providers/auth_store_provider.dart';
import '../../models/phone_os.dart' show TrustBand;
import '../../providers/app_providers.dart' show hapticsServiceProvider;
import '../../providers/chat_threads_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/common_widgets.dart';
import '../widgets/glitch_effects.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/phone_dock.dart';
import '../widgets/phone_wallpaper.dart';
import '../widgets/store_modal_sheet.dart';
import 'character_profile_screen.dart';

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
    // **Every route back into the story passes through here**, so this is where
    // the chapter-arrival check belongs rather than on one button of the title
    // screen. A player who never taps that button - they were already signed in, or
    // they came back to a running app - would otherwise never be told the chapter
    // they were waiting for had landed. It is idempotent: once the flag is written
    // the check says nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(gameStateProvider.notifier).noteEpisodeArrival(
            ref.read(gameStateProvider).save,
          );
    });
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

  /// Trust colour for a row's left rule (spec §2). A DM reads its own
  /// `trust_<character>`; the group averages the island cast it speaks for.
  TrustBand _trustBandFor(ChatThread thread, GameScreenState game) {
    final Map<String, dynamic> vars = game.save?.variables ?? const <String, dynamic>{};
    int? trustFor(String id) {
      final Object? v = vars['trust_$id'];
      return v is num ? v.toInt() : null;
    }
    if (thread.isGroup) {
      final List<int> values = <int>[
        for (final String id in const <String>[
          'abigail', 'beatrice', 'jessica', 'maya', 'kathy', 'kai',
        ])
          if (trustFor(id) != null) trustFor(id)!,
      ];
      if (values.isEmpty) return TrustBand.neutral;
      final int avg = values.fold<int>(0, (int a, int b) => a + b) ~/ values.length;
      return TrustBand.forTrust(avg);
    }
    return TrustBand.forTrust(trustFor(ChatThreads.characterForThread(thread.threadId)));
  }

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
    // The board now flags the waiting conversation instead of navigating to it.
    //
    // The auto-follow existed for one case: a scripted `@ui open` moving to a DM
    // the player never opened, where the drawer had nowhere to appear. It also
    // fired on every choice, which yanked the player out of the board mid-glance
    // and left the new `!` visible for a single frame. The flag is now the
    // signpost, and the follow is kept only for a conversation the player cannot
    // see: one the category filter hides, or one the board has no row for.
    final bool choiceIsOnBoard =
        threads.any((ChatThread t) => t.threadId == choiceThread);
    if (choiceThread != null &&
        !choiceIsOnBoard &&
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
          // The notch. SafeArea already carries the device's real inset, but
          // with the system bars hidden a device that reports a shallow or
          // zero cutout would leave the clock tucked under the camera, so a
          // floor is enforced as well: whichever is larger wins. The backdrop
          // is *outside* this, so the art still runs to the physical edge —
          // only the game's own chrome is kept out of the cutout.
          SafeArea(
            top: true,
            bottom: false,
            minimum: const EdgeInsets.only(top: 10, left: 4, right: 4),
            child: Column(
              children: <Widget>[
                // The bar floats over the sky now instead of sitting on a solid
                // header, so it carries its own wash: a hairline scrim behind
                // the clock and the battery, fading into the scene.
                DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0x8C000000),
                        Color(0x00000000),
                      ],
                    ),
                  ),
                  child: NtbStatusBar(
                    game: game,
                    coins: economy.coins,
                    onStore: () => showStoreModalSheet(context),
                    onClose: () {
                      // Messages sits on the OS home screen now: back means
                      // one pop, to the grid — the title screen is Home's back.
                      Navigator.of(context).maybePop();
                    },
                  ),
                ),
                // The panel takes the middle of the frame but never the whole
                // width: the fog has to stay visible on both sides or the phone
                // stops reading as an object in a place.
                Expanded(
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
                                trustBand: _trustBandFor(thread, game),
                                secretTeamUnlocked:
                                    game.save?.variables['secret_team_unlocked'] == true,
                                unread: game.unreadByThread[thread.threadId] ?? 0,
                                lastMessage: ref
                                    .read(gameStateProvider.notifier)
                                    .lastMessageFor(thread.threadId),
                                typingName: ref
                                    .read(gameStateProvider.notifier)
                                    .typingNameFor(thread.threadId),
                                // Only the conversation the script is actually
                                // paused on. `pendingChoiceThread` is already
                                // normalised, so a group choice names the group.
                                awaitingChoice: choiceThread == thread.threadId,
                                onTap: () => _openThread(thread),
                              ),
                            if (threads.isEmpty) const _EmptyBoard(),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: PhoneDock(
        accent: ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor)),
        onHome: () {
          unawaited(ref.read(hapticsServiceProvider).openTap());
          // One pop: Home is the route underneath Messages in the OS stack.
          Navigator.of(context).maybePop();
        },
        onBack: () {
          unawaited(ref.read(hapticsServiceProvider).closeThud());
          Navigator.of(context).maybePop();
        },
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

class InboxBackdrop extends StatelessWidget {
  const InboxBackdrop({super.key});

  /// The Messages backdrop (Episode 2 OS): the player's home wallpaper,
  /// dark-washed so white 16px names stay readable over any photograph.
  /// Kept under its old name because screens/tests refer to the type.
  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? child) {
        final os = ref.watch(phoneOsProvider);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            PhoneWallpaper(def: os.wallpaper, customPath: os.customWallpaperPath),
            const ColoredBox(color: Color(0xCC0A0F14)),
          ],
        );
      },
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
    // Spec §2: flat, full-screen list — no floating slab, no 3D frame. The
    // wallpaper shows through at the edges under a dark wash (InboxBackdrop
    // is mostly black by the time rows sit on it), rows separate by hairlines.
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xD90D1216)),
      child: Column(
        children: <Widget>[
          _PanelHeader(tab: tab, unreadTotal: unreadTotal, onTab: onTab),
          const Divider(height: 1, thickness: 0.8, color: Color(0xFF2A3239)),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.accentCrimson,
              backgroundColor: const Color(0xFF1B242C),
              onRefresh: onRefresh,
              child: ListView(
                padding: EdgeInsets.zero,
                physics: const AlwaysScrollableScrollPhysics(),
                children: children,
              ),
            ),
          ),
        ],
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
          // Scrollable rather than a bare Row: three chips at 9.5pt with 1.4
          // letter-spacing need ~234dp, and the panel's own margins have
          // already spent most of a 320dp phone. A Row that cannot fit is a
          // layout fault on the narrowest devices; a row that can scroll is
          // not, and at normal widths it looks identical.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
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
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 2),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            // Same red as the dock: an active filter and an active tab are the
            // same statement — this is where you are.
            color: selected
                ? AppColors.accentEye.withValues(alpha: 0.16)
                : Colors.transparent,
            border: Border.all(
              color: selected
                  ? AppColors.accentEye.withValues(alpha: 0.75)
                  : Colors.white.withValues(alpha: 0.08),
              width: selected ? 1.0 : 0.7,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            label,
            style: AppTypography.label.copyWith(
              fontSize: 9.5,
              letterSpacing: 1.4,
              color: selected ? Colors.white : AppColors.textMuted,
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
class _RelayCard extends StatefulWidget {
  const _RelayCard({
    required this.thread,
    required this.unread,
    required this.onTap,
    this.lastMessage,
    this.typingName,
    this.awaitingChoice = false,
    this.trustBand = TrustBand.neutral,
    this.secretTeamUnlocked = false,
  });

  final ChatThread thread;
  final int unread;
  final VoidCallback onTap;
  final ChatMessage? lastMessage;

  /// Who is typing, resolved by the notifier, so a group thread names the
  /// sender instead of saying "someone".
  final String? typingName;

  /// True while the script is parked on a choice in *this* conversation.
  ///
  /// Distinct from unread on purpose: an unread card says "something happened
  /// here", this says "the story cannot continue until you answer here", which
  /// is the only thing on the board that is actually blocking.
  final bool awaitingChoice;

  /// Left-rule colour from the player's trust with this character (§2).
  final TrustBand trustBand;

  /// `secret_team_unlocked`: the row lock turns green and pulses (§2).
  final bool secretTeamUnlocked;

  @override
  State<_RelayCard> createState() => _RelayCardState();
}

class _RelayCardState extends State<_RelayCard>
    with SingleTickerProviderStateMixin {
  /// Drives the pulse. Only runs while a choice is waiting, so a board of
  /// twenty cards is not animating twenty controllers.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    if (widget.awaitingChoice) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_RelayCard old) {
    super.didUpdateWidget(old);
    if (widget.awaitingChoice == old.awaitingChoice) return;
    if (widget.awaitingChoice) {
      _pulse.repeat(reverse: true);
    } else {
      // Back to rest rather than to zero: the badge disappears entirely when
      // nothing is waiting, so the value only matters if it is kept.
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ChatThread thread = widget.thread;
    final int unread = widget.unread;
    final VoidCallback onTap = widget.onTap;
    final ChatMessage? lastMessage = widget.lastMessage;
    final String? typingName = widget.typingName;
    final bool awaiting = widget.awaitingChoice;
    final String characterId = ChatThreads.characterForThread(thread.threadId);
    final Color accent = AppColors.forCharacter(characterId);
    final bool typing = thread.onlineStatus == ThreadStatus.typing;
    final bool fresh = unread > 0;
    final ChatMessage? media =
        (lastMessage != null && lastMessage.isImage) ? lastMessage : null;
    final Color trustColor = widget.trustBand.color;
    final String stamp = thread.lastUpdatedInGameTime.isNotEmpty
        ? thread.lastUpdatedInGameTime
        : (lastMessage?.inGameTimestamp ?? '');

    // Spec §2 row: 48px circular avatar, bold white name, one-line grey
    // preview, 12px timestamp + lock, 2px trust rule on the left edge, unread
    // rows on #2C2C2E with a pulsing blue dot by the avatar. Awaiting-choice
    // keeps its crimson breathing border: it is the one state that blocks
    // the story, so it outranks decoration.
    final Widget card = Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: fresh
              ? AppColors.rowUnread
              : const Color(0xFF12181E).withValues(alpha: 0.92),
          border: Border(
            left: BorderSide(color: trustColor, width: 2),
            bottom: const BorderSide(color: Color(0xFF232B32), width: 0.8),
            top: awaiting
                ? BorderSide(
                    color: AppColors.accentCrimson
                        .withValues(alpha: 0.55 + 0.45 * _pulse.value),
                    width: 1.4,
                  )
                : BorderSide.none,
            right: awaiting
                ? BorderSide(
                    color: AppColors.accentCrimson
                        .withValues(alpha: 0.55 + 0.45 * _pulse.value),
                    width: 1.4,
                  )
                : BorderSide.none,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          splashColor: accent.withValues(alpha: 0.10),
          highlightColor: Colors.white.withValues(alpha: 0.03),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    _CardAvatar(
                      thread: thread,
                      accent: accent,
                      onTap: () => _openDossier(context),
                    ),
                    if (fresh)
                      const Positioned(
                        left: -4,
                        top: -2,
                        child: PulseDot(color: AppColors.unreadDot, size: 9),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        thread.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (typing)
                        Text(
                          '${(typingName ?? 'someone').toLowerCase()} is typing…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontStyle: FontStyle.italic,
                            color: accent,
                          ),
                        )
                      else
                        Text(
                          thread.lastMessagePreview.isEmpty
                              ? 'Open the relay'
                              : thread.lastMessagePreview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            color: Color(0xFF9AA3AA),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (awaiting)
                  Semantics(
                    label: 'Choice waiting. The story cannot continue '
                        'until you answer here.',
                    child: _ChoiceWaitingBadge(pulse: _pulse),
                  )
                else if (media != null)
                  _CardThumbnail(message: media),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          stamp,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: Color(0xFF7A868F),
                          ),
                        ),
                        const SizedBox(width: 5),
                        if (widget.secretTeamUnlocked)
                          const PulseDot(color: Color(0xFF3FB96B), size: 7)
                        else
                          const Icon(Icons.lock_outline_rounded,
                              size: 11, color: Color(0xFF5C666E)),
                      ],
                    ),
                    if (thread.isLockedOrLost) ...<Widget>[
                      const SizedBox(height: 4),
                      const Text(
                        'RELAY LOST',
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 8.5,
                          letterSpacing: 1.1,
                          color: AppColors.accentCrimson,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return card;
  }

  /// A direct message's portrait opens that person's dossier; the group relay
  /// has no single person behind it, so the tap falls through to the card.
  void _openDossier(BuildContext context) {
    if (widget.thread.isGroup) {
      widget.onTap();
      return;
    }
    final String id = ChatThreads.characterForThread(widget.thread.threadId);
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

  static const double _size = 48;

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
                shape: BoxShape.circle,
                border: Border.all(color: accent.withValues(alpha: 0.45), width: 0.8),
                color: AppColors.surfaceElevated,
              ),
              child: ClipOval(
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

/// The flag for "the story is stopped in this conversation".
///
/// Deliberately not the unread count: that number means "there is something
/// here", which is true of half the board after a quiet minute. This is the only
/// state that blocks progress, so it gets its own mark — a crimson `!` that
/// breathes with the card's border, so the two read as one thing.
class _ChoiceWaitingBadge extends StatelessWidget {
  const _ChoiceWaitingBadge({required this.pulse});

  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulse,
      builder: (BuildContext context, Widget? child) {
        final double lift = 0.35 + 0.65 * pulse.value;
        return Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.accentCrimson.withValues(alpha: 0.18 + 0.22 * lift),
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.accentCrimson.withValues(alpha: 0.6 + 0.4 * lift),
              width: 1.2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: AppColors.accentCrimson.withValues(alpha: 0.30 * lift),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Text(
            '!',
            style: AppTypography.label.copyWith(
              fontSize: 15,
              height: 1,
              color: Color.lerp(
                AppColors.accentCrimson.withValues(alpha: 0.75),
                Colors.white,
                lift,
              ),
            ),
          ),
        );
      },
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
