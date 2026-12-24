import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_typography.dart';
import '../../core/util/story_clock.dart';
import '../../models/chat_message.dart';
import '../../models/chat_thread.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/chat_room_screen_route.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/ntb_status_bar.dart';
import 'character_profile_screen.dart';

/// Screen 4 — the phone's secure inbox (spec §2, revised).
///
/// A plain, modern messaging list on solid charcoal: one clean "Messages"
/// title, a single unified list sorted by recency (DMs and the group
/// together — phones do not sort chats by where people live), and rows in
/// the TDD shape: trust-coloured left rule, circular avatar, bold name,
/// one-line preview, relative stamp with the encryption lock beside it.
/// The spareness is deliberate.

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

  /// The row's trust-rule colour (spec §2): green at trust >= 7, yellow
  /// at 4-6, red at <= 3 — read from the character's `trust_<character>`
  /// script variable. A DM reads its own character; the group averages
  /// the island cast it speaks for. Unknown reads neutral (yellow).
  Color _trustColorFor(ChatThread thread, GameScreenState game) {
    final Map<String, dynamic> vars =
        game.save?.variables ?? const <String, dynamic>{};
    int? trustFor(String id) {
      final Object? v = vars['trust_$id'];
      return v is num ? v.toInt() : null;
    }
    final int? trust;
    if (thread.isGroup) {
      final List<int> values = <int>[
        for (final String id in const <String>[
          'abigail',
          'beatrice',
          'jessica',
          'maya',
          'kathy',
          'kai',
        ])
          if (trustFor(id) != null) trustFor(id)!,
      ];
      trust = values.isEmpty
          ? null
          : values.fold<int>(0, (int a, int b) => a + b) ~/ values.length;
    } else {
      trust = trustFor(
        ChatThreads.characterForThread(thread.threadId),
      );
    }
    if (trust != null && trust >= 7) return const Color(0xFF34C759);
    if (trust == null || trust >= 4) return const Color(0xFFFFCC00);
    return const Color(0xFFFF3B30);
  }

  /// Applies a thread-open to the run, best-effort. `openThread` sets its
  /// state synchronously; only its persist tail is async, and navigation
  /// must never wait on that (see `NotificationBannerHost` — a tap that
  /// awaits the write can dismiss-and-open-nothing).
  Future<void> _openThreadBestEffort(String threadId) async {
    try {
      await ref.read(gameStateProvider.notifier).openThread(threadId);
    } catch (error) {
      debugPrint('PhoneInbox: opening $threadId failed: $error');
    }
  }

  Future<void> _openThread(ChatThread thread) async {
    unawaited(_openThreadBestEffort(thread.threadId));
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
    unawaited(_openThreadBestEffort(thread.threadId));
    if (!mounted) return;
    _followedChoiceThread = threadId;
    await _pushThread(thread);
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    // One unified list, most recent first: phones sort chats by recency,
    // not by where the other person lives.
    final List<ChatThread> threads = <ChatThread>[
      ...ref.watch(visibleThreadsProvider(null)),
    ]..sort((ChatThread a, ChatThread b) =>
          _byRecency(a, b, game.environmentTime));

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
    // signpost, and the follow is kept only for a conversation the board
    // has no row for.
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

    // Solid charcoal, full-bleed (spec §2, revised): no wallpaper, no
    // glass slab, no radio chrome. The status bar sits directly on the
    // charcoal and the panel below it is the same colour, so the whole
    // screen reads as one flat phone surface.
    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: EdgeSwipeBack(child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const InboxBackdrop(),
          // The notch floor: SafeArea carries the device's real inset,
          // with a minimum so a shallow cutout cannot tuck the clock
          // under the camera.
          SafeArea(
            top: true,
            bottom: false,
            minimum: const EdgeInsets.only(top: 10),
            child: Column(
              children: <Widget>[
                NtbStatusBar(game: game),
                Expanded(
                  child: _MessagesPanel(
                    panelKey: const Key('relay_board_panel'),
                    onRefresh: () =>
                        ref.read(economyProvider.notifier).refresh(),
                    children: <Widget>[
                      for (int i = 0; i < threads.length; i++)
                        _ChatRow(
                          thread: threads[i],
                          showSeparator: i < threads.length - 1,
                          nowTime: game.environmentTime,
                          trustColor: _trustColorFor(threads[i], game),
                          secretTeamUnlocked: game
                                  .save?.variables['secret_team_unlocked'] ==
                              true,
                          unread:
                              game.unreadByThread[threads[i].threadId] ?? 0,
                          lastMessage: ref
                              .read(gameStateProvider.notifier)
                              .lastMessageFor(threads[i].threadId),
                          typingName: ref
                              .read(gameStateProvider.notifier)
                              .typingNameFor(threads[i].threadId),
                          onTap: () => _openThread(threads[i]),
                        ),
                      if (threads.isEmpty) const _EmptyBoard(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // The native gesture bar's pill (spec §1, revised) replaces
          // the old frosted dock: tap = Home (one popUntil — Home is
          // the route underneath Messages). Messages already answers
          // left-edge back with EdgeSwipeBack, so the strip stays off.
          Positioned.fill(
            child: GestureBar(
              edgeBack: false,
              onHome: () => Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      )),
    );
  }
}

/// The screen's ground (spec §2, revised): solid deep charcoal, nothing
/// else. Kept under its old name because screens/tests refer to the type.
class InboxBackdrop extends StatelessWidget {
  const InboxBackdrop({super.key});

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFF0F0F0F));
}

/// The message list surface (round 10): the trapezoid header over a
/// floating rounded panel — `#1A1A1A`, 24px corners, 16px gutters, a
/// sharp `#FF3B30` top border with a soft red glow bleeding upward
/// (`boxShadow` offset `0,-4`), and a 1px `#333333` rule on the other
/// three sides against the charcoal ground. Pull-to-refresh stays (it
/// refreshes the economy), recoloured to the OS blue.
class _MessagesPanel extends StatelessWidget {
  const _MessagesPanel({
    required this.panelKey,
    required this.onRefresh,
    required this.children,
  });

  /// Rides the [DecoratedBox] below so exactly one widget carries the key
  /// (tests measure the panel rect through it).
  final Key panelKey;

  final Future<void> Function() onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: panelKey,
      decoration: const BoxDecoration(color: Color(0xFF0F0F0F)),
      child: Column(
        children: <Widget>[
          const _MessagesHeader(),
          Expanded(
            child: Padding(
              // Vertical breathing room so the panel truly floats and the
              // upward red glow has charcoal to bleed into above it.
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.circular(24),
                  // Uniform 1px `#333333` on all sides; the 2px red top
                  // edge is painted over it by _PanelTopEdgePainter (a
                  // non-uniform Border is not painted with a radius).
                  border: Border.all(color: const Color(0xFF333333)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color:
                          const Color(0xFFFF3B30).withValues(alpha: 0.4),
                      blurRadius: 12,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(23),
                      child: RefreshIndicator(
                        color: const Color(0xFF0A84FF),
                        backgroundColor: const Color(0xFF1C1C1E),
                        onRefresh: onRefresh,
                        child: ListView(
                          padding: EdgeInsets.zero,
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: children,
                        ),
                      ),
                    ),
                    const Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _PanelTopEdgePainter(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The title bar (spec §2, revised round 9): "Messenger" centred in
/// an inverted trapezoid — full-width top, diagonal sides angling in
/// to a 50%-width tail — over an 8px charcoal bar. The trapezoid is
/// the header container clipped by _TrapezoidClipper; a 1px painter
/// stroke defines the diagonals.
class _MessagesHeader extends StatelessWidget {
  const _MessagesHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 112,
          child: Stack(
            children: <Widget>[
              ClipPath(
                clipper: const _TrapezoidClipper(),
                child: Container(
                  color: const Color(0xFF1C1C1E),
                  alignment: Alignment.center,
                  child: const Text(
                    'Messenger',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0A84FF),
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: CustomPaint(painter: _TrapezoidEdgePainter()),
              ),
            ],
          ),
        ),
        // The tail bar: list charcoal, full width, 8px.
        Container(height: 8, color: const Color(0xFF0F0F0F)),
      ],
    );
  }
}

/// Inverted trapezoid (round 9): full-width top edge, straight
/// diagonal sides angling inward to a bottom edge half the screen
/// width (25%..75%). Everything outside the trapezoid is clipped
/// away, showing the charcoal list beside the header.
class _TrapezoidClipper extends CustomClipper<Path> {
  const _TrapezoidClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width * 0.75, size.height)
      ..lineTo(size.width * 0.25, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_TrapezoidClipper oldClipper) => false;
}

/// The 1px `#333333` stroke defining the trapezoid's diagonal sides.
class _TrapezoidEdgePainter extends CustomPainter {
  const _TrapezoidEdgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()
      ..color = const Color(0xFF333333)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      const Offset(0, 0),
      Offset(size.width * 0.25, size.height),
      stroke,
    );
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width * 0.75, size.height),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_TrapezoidEdgePainter old) => false;
}

/// The list panel's sharp red top edge (round 10): a 2px `#FF3B30`
/// stroke following the panel's rounded top corners (24px outer
/// radius; this painter receives the content box, already inset by
/// the 1px uniform border, so its corner radius is 23). The upward
/// red glow comes from the panel decoration's `boxShadow`.
class _PanelTopEdgePainter extends CustomPainter {
  const _PanelTopEdgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const double radius = 23;
    final Path topEdge = Path()
      ..moveTo(0, radius)
      ..arcTo(
        Rect.fromCircle(center: const Offset(radius, radius), radius: radius),
        3.141592653589793,
        1.5707963267948966,
        false,
      )
      ..lineTo(size.width - radius, 0)
      ..arcTo(
        Rect.fromCircle(
          center: Offset(size.width - radius, radius),
          radius: radius,
        ),
        -1.5707963267948966,
        1.5707963267948966,
        false,
      );
    final Paint stroke = Paint()
      ..color = const Color(0xFFFF3B30)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawPath(topEdge, stroke);
  }

  @override
  bool shouldRepaint(_PanelTopEdgePainter old) => false;
}

/// Minutes from [raw] to [now] on the story clock, wrapping past
/// midnight. Null when either stamp does not parse.
int? _ageMinutes(String raw, String now) {
  final DateTime? then = StoryClock.parse(raw);
  final DateTime? current = StoryClock.parse(now);
  if (then == null || current == null) return null;
  int minutes = current.difference(then).inMinutes;
  if (minutes < 0) minutes += 24 * 60;
  return minutes;
}

/// Row stamp (spec §2): `now`, `2m`, `1h`, `Yesterday` — a phone list
/// never shows a raw clock time.
String _inboxStamp(String raw, String now) {
  final int? minutes = _ageMinutes(raw, now);
  if (minutes == null) return raw;
  if (minutes < 1) return 'now';
  if (minutes < 60) return '${minutes}m';
  final int hours = minutes ~/ 60;
  if (hours < 24) return '${hours}h';
  return 'Yesterday';
}

/// Most-recent-first for the unified list (spec §2): by age against the
/// story clock, so a late-evening thread viewed after midnight sinks to
/// the bottom instead of floating to the top. Unparseable stamps
/// compare equal and sink with their peers.
int _byRecency(ChatThread a, ChatThread b, String now) {
  final int? ageA = _ageMinutes(a.lastUpdatedInGameTime, now);
  final int? ageB = _ageMinutes(b.lastUpdatedInGameTime, now);
  if (ageA == null || ageB == null) return 0;
  return ageA.compareTo(ageB);
}

/// One conversation row (spec §2, revised round 10): 76px tall inside
/// the floating panel — a 3px trust rule on the panel's inner left
/// edge, 50px circular avatar (dimmed under a 30% black overlay when
/// the character is offline), 17px bold name, 14px grey one-line
/// preview, relative stamp with the encryption lock beside it, and a
/// 1px `#2C2C2E` separator inset 76px from the left (under the text
/// column) — and, when unread, a `#1C1C1E` fill with a 6px blue dot
/// right of the avatar. Nothing else: no badges, no thumbnails, no
/// exclamation marks.
class _ChatRow extends StatelessWidget {
  const _ChatRow({
    required this.thread,
    required this.unread,
    required this.onTap,
    required this.nowTime,
    required this.trustColor,
    this.lastMessage,
    this.typingName,
    this.secretTeamUnlocked = false,
    this.showSeparator = true,
  });

  final ChatThread thread;

  /// The 1px separator under this row (inset 76px from the left);
  /// suppressed on the panel's last row.
  final bool showSeparator;
  final int unread;
  final VoidCallback onTap;
  final ChatMessage? lastMessage;

  /// Who is typing, resolved by the notifier, so a group thread names the
  /// sender instead of saying "someone".
  final String? typingName;

  /// Trust-rule colour from [_trustColorFor] (spec §2).
  final Color trustColor;

  /// `secret_team_unlocked`: the row lock turns green and pulses (§2).
  final bool secretTeamUnlocked;

  /// The story clock right now (`@environment` time), for the row stamp.
  final String nowTime;

  @override
  Widget build(BuildContext context) {
    final bool fresh = unread > 0;
    final bool typing = thread.onlineStatus == ThreadStatus.typing;
    // Local copy so the null check below promotes (fields never do).
    final ChatMessage? lastMessage = this.lastMessage;
    final String rawStamp = thread.lastUpdatedInGameTime.isNotEmpty
        ? thread.lastUpdatedInGameTime
        : (lastMessage?.inGameTimestamp ?? '');
    final String stamp = _inboxStamp(rawStamp, nowTime);
    final String name =
        thread.isGroup ? 'Island Group' : thread.displayName;
    final String lastText = lastMessage?.bodyText ?? '';
    final String preview = lastText.isNotEmpty
        ? lastText
        : thread.lastMessagePreview.isNotEmpty
            ? thread.lastMessagePreview
            : (lastMessage != null && lastMessage.isImage ? 'Photo' : '');

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: fresh ? const Color(0xFF1C1C1E) : const Color(0xFF1A1A1A),
          border: Border(
            left: BorderSide(color: trustColor, width: 3),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.white.withValues(alpha: 0.05),
          highlightColor: Colors.white.withValues(alpha: 0.03),
          child: SizedBox(
            height: 76,
            child: Stack(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                  child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    _CardAvatar(
                      thread: thread,
                      onTap: () => _openDossier(context),
                    ),
                    if (fresh)
                      const Positioned(
                        right: -10,
                        top: 22,
                        child: SizedBox(
                          width: 6,
                          height: 6,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF0A84FF),
                            ),
                          ),
                        ),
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
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        typing
                            ? '${(typingName ?? 'someone').toLowerCase()} is typing…'
                            : preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontStyle:
                              typing ? FontStyle.italic : FontStyle.normal,
                          color: const Color(0xFF8E8E93),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      stamp,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: Color(0xFF8E8E93),
                      ),
                    ),
                    const SizedBox(width: 5),
                    if (secretTeamUnlocked)
                      const _PulsingLock()
                    else
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 10,
                        color: Color(0xFF8E8E93),
                      ),
                  ],
                ),
              ],
            ),
                ),
                if (showSeparator)
                  const Positioned(
                    left: 76,
                    right: 0,
                    bottom: 0,
                    height: 1,
                    child: ColoredBox(color: Color(0xFF2C2C2E)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A direct message's portrait opens that person's dossier; the group
  /// thread has no single person behind it, so its tap falls through to
  /// the card.
  void _openDossier(BuildContext context) {
    if (thread.isGroup) {
      onTap();
      return;
    }
    final String id = ChatThreads.characterForThread(thread.threadId);
    if (CastDirectory.byId(id) == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: 'dossier', arguments: id),
        builder: (BuildContext _) => CharacterProfileScreen(characterId: id),
      ),
    );
  }
}

/// The 50px circular avatar (spec §2, round 10). An offline character dims under a
/// 30% black overlay; there is no presence dot — online-ness reads from
/// the overlay alone, the way a real phone list does it.
class _CardAvatar extends StatelessWidget {
  const _CardAvatar({
    required this.thread,
    required this.onTap,
  });

  final ChatThread thread;
  final VoidCallback onTap;

  static const double _size = 50;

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
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12), width: 0.8),
                color: const Color(0xFF1C1C1E),
              ),
              child: ClipOval(
                child: thread.avatarPath.isEmpty || thread.isGroup
                    ? Center(
                        child: Icon(
                          thread.threadId == 'system'
                              ? Icons.article_outlined
                              : Icons.groups_2_outlined,
                          size: 24,
                          color: Colors.white70,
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
                            style: AppTypography.label
                                .copyWith(color: Colors.white70),
                          ),
                        ),
                      ),
              ),
            ),
            if (!online)
              const Positioned.fill(
                child: ClipOval(
                  child: ColoredBox(color: Color(0x4D000000)),
                ),
              ),
          ],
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
    return const Padding(
      padding: EdgeInsets.fromLTRB(8, 70, 8, 8),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.forum_outlined,
            size: 26,
            color: Color(0xFF48484A),
          ),
          SizedBox(height: 12),
          Text(
            'No messages',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.white70,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'When someone writes to you, it will show up here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: Color(0xFF8E8E93),
            ),
          ),
        ],
      ),
    );
  }
}

/// The unlocked-thread lock (spec §2): green, breathing slowly — opacity
/// 0.5 -> 1.0 over 2s, there and back. Locked rows keep the plain grey
/// outline lock beside the stamp.
class _PulsingLock extends StatefulWidget {
  const _PulsingLock();

  @override
  State<_PulsingLock> createState() => _PulsingLockState();
}

class _PulsingLockState extends State<_PulsingLock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return const Icon(Icons.lock_rounded,
          size: 10, color: Color(0xFF34C759));
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Opacity(
          opacity: 0.5 + 0.5 * _controller.value,
          child: child,
        );
      },
      child: const Icon(Icons.lock_rounded,
          size: 10, color: Color(0xFF34C759)),
    );
  }
}
