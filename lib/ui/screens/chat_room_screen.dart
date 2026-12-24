import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../engine/ntb_interpreter.dart';
import '../../models/chat_message.dart';
import '../../models/chat_thread.dart';
import '../../models/player_profile.dart';
import '../../models/ntb_ast_node.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../core/util/story_clock.dart';
import '../../providers/phone_os_provider.dart';
import '../widgets/glitch_effects.dart';
import '../widgets/choice_drawer.dart';
import '../widgets/common_widgets.dart';
import '../widgets/message_bubble.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/store_modal_sheet.dart';
import '../widgets/typing_indicator_bubble.dart';
import 'character_profile_screen.dart';
import 'hacking_tool_screen.dart';

/// Screen 5 — Chat room where the `.ntb` script plays out.
class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({
    required this.threadId,
    this.readOnly = false,
    super.key,
  });

  final String threadId;

  /// Archive mode: the thread scrolls like history, and the choice drawer /
  /// composer / puzzle push are suppressed. Used by the waiting screen's
  /// "Review Chat Logs" so re-reading cannot advance or spend anything.
  final bool readOnly;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen> {
  final ScrollController _scrollController = ScrollController();
  int _lastMessageCount = 0;
  bool _budgetSheetOpen = false;

  /// The last purchase request the store sheet was opened for, so one script
  /// request opens it once rather than on every rebuild. `-1` means "nothing
  /// handled yet", so the very first request (token 0) still fires.
  int _handledPurchaseRequest = -1;

  /// Set while the newest bubbles are below the fold, i.e. the player scrolled
  /// up to read. Drives the "jump to latest" pill.
  bool _newMessageUnread = false;

  bool _lastTyping = false;

  /// Where the live run starts inside this thread.
  ///
  /// A conversation that already has history (you read it, answered a choice,
  /// came back) gets a written marker between what was there and what the story
  /// is saying now — the player asked for exactly that line, and without it the
  /// new bubbles read as if they had always been there.
  int? _newDividerAt;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// True while the player is parked near the bottom of the thread.
  ///
  /// Auto-scroll must not fight the player: reading back through the history
  /// used to snap back to the newest bubble the moment the script spoke again.
  bool get _pinnedToBottom {
    if (!_scrollController.hasClients) return true;
    final ScrollPosition position = _scrollController.position;
    return (position.maxScrollExtent - position.pixels) < 80;
  }

  void _scrollToBottom({bool animate = true}) {
    if (!_scrollController.hasClients) return;
    _newMessageUnread = false;
    final double target = _scrollController.position.maxScrollExtent;
    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  Future<void> _handlePremiumBudget(GameScreenState game) async {
    if (widget.readOnly) return;
    if (_budgetSheetOpen) return;
    final int? cost = game.pendingChoiceCost;
    if (cost == null || cost <= 0) return;
    // One sheet per request. Keying on the request token (not the cost) means
    // dismissing the sheet cannot reopen it on the next rebuild, while asking
    // for the same option again is still a fresh request.
    if (game.pendingPurchaseRequest == _handledPurchaseRequest) return;
    _handledPurchaseRequest = game.pendingPurchaseRequest;
    _budgetSheetOpen = true;
    await showStoreModalSheet(context, missingCoins: cost);
    if (!mounted) return;
    _budgetSheetOpen = false;
    // Retrying clears the pending request whether or not the player bought;
    // leaving it set is what kept the sheet coming back.
    await ref.read(gameStateProvider.notifier).retryPendingChoice();
  }

  Future<void> _onChoiceSelected(NtbNode option) async {
    if (option.name == 'choice_locked') {
      final bool? unlocked = await ref
          .read(economyProvider.notifier)
          .unlockPremiumAction(option.intParam('cost', 10));
      if (unlocked == false) {
        if (!mounted) return;
        await showStoreModalSheet(
          context,
          missingCoins: option.intParam('cost', 10),
        );
        if (!mounted) return;
        // After topping up, retry by re-selecting the same option.
        final PlayerEconomyState economy = ref.read(economyProvider);
        if (economy.multimediaUnlocked ||
            economy.coins >= option.intParam('cost', 10)) {
          await _onChoiceSelected(option);
        }
        return;
      }
      if (unlocked == null) {
        if (!mounted) return;
        final String message = ref.read(economyProvider).lastError ??
            'Sign in and reconnect to confirm your coin balance, then try again.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
        return;
      }
    }
    await ref.read(gameStateProvider.notifier).chooseOption(option);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  Future<void> _openHacking(String targetFile) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => HackingToolScreen(
          puzzleId: 'manual_decrypt_${DateTime.now().millisecondsSinceEpoch}',
          difficulty: 'medium',
          targetFile: targetFile,
          manual: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final ChatThread thread = game.thread(widget.threadId) ??
        ChatThreads.byId(widget.threadId) ??
        ChatThreads.seed.first;
    final List<ChatMessage> messages = ref.watch(threadMessagesProvider(widget.threadId));
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final bool typing = thread.onlineStatus == ThreadStatus.typing;
    final Color playerAccent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));

    if (messages.length != _lastMessageCount) {
      final bool grew = messages.length > _lastMessageCount;
      if (_lastMessageCount > 0 && grew && !widget.readOnly && _newDividerAt == null) {
        _newDividerAt = _lastMessageCount;
      }
      // Decide from the position *before* the new bubble is laid out.
      final bool wasPinned = _pinnedToBottom;
      _lastMessageCount = messages.length;
      if (grew) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (wasPinned) {
            _scrollToBottom();
          } else if (!_newMessageUnread) {
            setState(() => _newMessageUnread = true);
          }
        });
      }
    }

    // Budget gate → open the store sheet over the chat without losing the
    // script position.
    if (game.pendingChoiceCost != null &&
        (game.pendingChoiceCost ?? 0) > 0 &&
        game.pendingPurchaseRequest != _handledPurchaseRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handlePremiumBudget(game));
    }


    // A typing indicator is a content change too: follow it when pinned.
    if (typing != _lastTyping && _pinnedToBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
    _lastTyping = typing;

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: Container(
        color: AppColors.bgVoid,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Opacity(
                opacity: 0.07,
                child: Image.asset(
                  AssetCatalog.chatBackground,
                  fit: BoxFit.cover,
                  errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
            Positioned.fill(child: SlateNoise(opacity: 0.05)),
            SafeArea(
              bottom: false,
              child: Stack(
                children: <Widget>[
                  Column(
                    children: <Widget>[
                      Expanded(
                        child: Stack(
                          // The anchor avatar hangs 20px below the feed's
                          // bottom edge, over the choice/input zone.
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Positioned.fill(
                              child: ClipPath(
                                clipper: const _FeedNotchClipper(),
                                child: Stack(
                                  children: <Widget>[
                                    NotificationListener<ScrollNotification>(
                                      onNotification: (ScrollNotification notification) {
                                        if (notification is ScrollEndNotification &&
                                            _newMessageUnread &&
                                            _pinnedToBottom) {
                                          setState(() => _newMessageUnread = false);
                                        }
                                        return false;
                                      },
                                      child: ListView.builder(
                                        controller: _scrollController,
                                        // Bottom room clears the notch arch
                                        // (40px) plus air, so the resting
                                        // last bubble never sits under the
                                        // anchor avatar (round 5 §4).
                                        padding: const EdgeInsets.fromLTRB(14, 112, 14, 56),
                                        itemCount: messages.length +
                                            (_newDividerAt == null ? 0 : 1),
                                        itemBuilder: (BuildContext context, int index) {
                                          final int dividerAt = _newDividerAt ?? -1;
                                          if (dividerAt >= 0 && index == dividerAt) {
                                            return _NewMessagesRule(
                                              count: messages.length - dividerAt,
                                            );
                                          }
                                          final int at = dividerAt >= 0 && index > dividerAt
                                              ? index - 1
                                              : index;
                                          final ChatMessage message = messages[at];
                                          return MessageBubble(
                                            message: message,
                                            isGroup: thread.isGroup,
                                            playerAccent: playerAccent,
                                            playerName: game.profile.playerName,
                                            showTimestamp: _startsCluster(messages, at),
                                            hallucinatingCharacter:
                                                game.hallucinatingCharacter,
                                            onOpenSender: (String senderId) =>
                                                _openDossier(context, senderId),
                                            onDecrypt: message.needsDecryption
                                                ? () => _openHacking(message.mediaFile ?? '')
                                                : null,
                                          );
                                        },
                                      ),
                                    ),
                                    if (_newMessageUnread)
                                      Positioned(
                                        right: 14,
                                        bottom: 10,
                                        child: _JumpToLatest(onTap: () => _scrollToBottom()),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            // The player's anchor: centred in the feed's
                            // bottom notch (round 5 §4). Non-interactive.
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: -20,
                              child: Center(
                                child: _FeedAnchorAvatar(
                                  profile: game.profile,
                                  accent: playerAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Typing bars float directly above the reply/input
                      // area: no bubble, no background (master prompt §3).
                      if (typing)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 2, 16, 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TypingIndicatorBubble(),
                          ),
                        ),
                      if (widget.readOnly)
                        _ReadOnlyFooter(thread: thread)
                      else if (!economy.multimediaUnlocked &&
                          game.packageNoticePart != null)
                        _PackageOffer(
                          part: game.packageNoticePart!,
                          onDismiss: () => ref.read(gameStateProvider.notifier).dismissPackageNotice(),
                          onOpen: () => showStoreModalSheet(context, focusMultimedia: true),
                        )
                      else if (game.activeChoice != null &&
                          game.activeChoice!.isNotEmpty &&
                          game.interpreterStatus ==
                              InterpreterStatus.awaitingChoice &&
                          _ownsChoice(game))
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            ChoiceDrawer(
                              options: game.activeChoice!,
                              economy: economy,
                              playerAccent: playerAccent,
                              profile: game.profile,
                              onSelected: _onChoiceSelected,
                            ),
                            const _InputAnchorBar(onTap: null),
                          ],
                        )
                      else if (game.bootError != null)
                        _FaultPlate(
                          message: game.bootError!,
                          onRetry: () => ref.read(gameStateProvider.notifier).resume(),
                        )
                      else if (game.interpreterStatus ==
                          InterpreterStatus.awaitingChoice)
                        _ChoiceElsewhere(
                          onOpen: () {
                            Navigator.of(context).pop();
                          },
                        )
                      else if (game.puzzleRequest != null)
                        _ToolNotOnScreen(
                          onOpen: () => ref.read(gameStateProvider.notifier).reopenPuzzle(),
                        )
                      else if (game.interpreterStatus == InterpreterStatus.awaitingInput &&
                          game.waitingOnThreadId != null)
                        _WaitingOnThread(
                          waitingOnThisThread: game.waitingOnThreadId == widget.threadId,
                          onOpen: () => Navigator.of(context).pop(),
                        )
                      else
                        _InputAnchorBar(
                          onTap: game.interpreterStatus ==
                                  InterpreterStatus.awaitingInput
                              ? () => ref.read(gameStateProvider.notifier).tapToContinue()
                              : null,
                        ),
                    ],
                  ),
                  // The header floats over the feed under a blur, so
                  // bubbles smear behind it while scrolling (§1C).
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: _ChatHeader(
                      thread: thread,
                      dossierId: _dossierIdFor(thread),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The drawer belongs to one conversation. Rendering it in every open chat
  /// meant a choice asked in the group could be answered from a private DM,
  /// and the log that followed landed in the wrong thread.
  bool _ownsChoice(GameScreenState game) {
    final String? owner = game.choiceThreadId;
    if (owner == null) return true; // older saves without the field
    return owner == widget.threadId;
  }

  /// Opens a character's dossier. The sender id from a script is the same id
  /// the cast directory keys on, so no mapping is needed; unknown ids (the
  /// player, a system line) simply do nothing.
  void _openDossier(BuildContext context, String characterId) {
    if (characterId.isEmpty || characterId == 'player' || characterId == 'system') {
      return;
    }
    if (CastDirectory.byId(characterId) == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: 'dossier', arguments: characterId),
        builder: (BuildContext _) =>
            CharacterProfileScreen(characterId: characterId),
      ),
    );
  }

}

/// "New messages" pill: the thread is still running while the player reads back.
class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          border: Border.all(color: AppColors.accentTide.withValues(alpha: 0.6), width: 0.8),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.arrow_downward_rounded, size: 12, color: AppColors.accentTide),
            const SizedBox(width: 7),
            Text(
              'new messages',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 13,
                color: AppColors.accentTide,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pushes a character dossier (header avatar/name taps, master prompt §1).
void _pushDossier(BuildContext context, String characterId) {
  if (CastDirectory.byId(characterId) == null) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(name: 'dossier', arguments: characterId),
      builder: (BuildContext _) =>
          CharacterProfileScreen(characterId: characterId),
    ),
  );
}

/// The chat header (master prompt §1): `#1C1C1E` at 80% over a 10px blur,
/// back chevron far left, identity dead-centre. Groups centre the name
/// over an overlapping row of member avatars (tap -> that member's
/// dossier; offline faces dimmed 40%). DMs centre the name alone with
/// the 1px profile outline at the right edge (tap -> dossier) — no
/// avatar image, no relay/status chrome.
class _ChatHeader extends ConsumerWidget {
  const _ChatHeader({required this.thread, required this.dossierId});

  final ChatThread thread;

  /// Set for a private relay: the profile outline opens this dossier.
  final String? dossierId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final String characterId = ChatThreads.characterForThread(thread.threadId);
    final bool glitching = game.hallucinatingCharacter != null &&
        (game.hallucinatingCharacter == characterId ||
            game.hallucinatingCharacter == dossierId);
    const TextStyle titleStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: Colors.white,
    );
    final Widget title = glitching
        ? ChromaticText(thread.displayName, style: titleStyle)
        : Text(
            thread.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: titleStyle,
          );
    final Widget centre = thread.isGroup
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              title,
              const SizedBox(height: 6),
              // Member discs overlap by 8px: a fixed-width stack with
              // explicit offsets (each face 24px, stepped 16px).
              SizedBox(
                width: 24.0 + (CastDirectory.island.length - 1) * 16,
                height: 24,
                child: Stack(
                  children: <Widget>[
                    for (int i = 0; i < CastDirectory.island.length; i++)
                      Positioned(
                        left: i * 16.0,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _pushDossier(
                              context, CastDirectory.island[i].id),
                          child: Stack(
                            children: <Widget>[
                              Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFF1C1C1E),
                                    width: 1.5,
                                  ),
                                ),
                                child: CharacterAvatar(
                                  assetPath: ChatThreads.byId(
                                              'dm_${CastDirectory.island[i].id}')
                                          ?.avatarPath ??
                                      '',
                                  size: 24,
                                  label: CastDirectory.island[i].name,
                                ),
                              ),
                              if (!game
                                  .presenceFor(CastDirectory.island[i].id)
                                  .online)
                                const Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0x66000000),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          )
        : title;

    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          color: const Color(0xFF1C1C1E).withValues(alpha: 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              NtbStatusBar(game: game),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                child: Row(
                  children: <Widget>[
                    GestureDetector(
                      onTap: () {
                        unawaited(
                            ref.read(hapticsServiceProvider).closeThud());
                        Navigator.of(context).pop();
                      },
                      behavior: HitTestBehavior.opaque,
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: CustomPaint(painter: _ChevronLeftPainter()),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.center,
                        child: centre,
                      ),
                    ),
                    if (thread.isGroup)
                      const SizedBox(width: 40, height: 40)
                    else
                      GestureDetector(
                        onTap: dossierId == null
                            ? null
                            : () => _pushDossier(context, dossierId!),
                        behavior: HitTestBehavior.opaque,
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CustomPaint(
                                  painter: _ProfileOutlinePainter()),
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

/// The back chevron (master prompt §1C): one thin white stroke, no fill.
class _ChevronLeftPainter extends CustomPainter {
  const _ChevronLeftPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path chevron = Path()
      ..moveTo(w * 0.62, h * 0.18)
      ..lineTo(w * 0.34, h * 0.5)
      ..lineTo(w * 0.62, h * 0.82);
    canvas.drawPath(chevron, stroke);
  }

  @override
  bool shouldRepaint(_ChevronLeftPainter old) => false;
}

/// The DM profile outline (master prompt §1B): person silhouette inside
/// a circle, thin white stroke, no fill.
class _ProfileOutlinePainter extends CustomPainter {
  const _ProfileOutlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.44, stroke);
    canvas.drawCircle(Offset(w * 0.5, h * 0.40), w * 0.13, stroke);
    final Path shoulders = Path()
      ..moveTo(w * 0.30, h * 0.78)
      ..quadraticBezierTo(w * 0.5, h * 0.56, w * 0.70, h * 0.78);
    canvas.drawPath(shoulders, stroke);
  }

  @override
  bool shouldRepaint(_ProfileOutlinePainter old) => false;
}

/// Shown in place of the input anchor while the run waits for the player to walk
/// into a conversation.
///
/// Deliberately not a black veil: the whole point is that the player can get to
/// the inbox and open the thread. In the thread being waited on it reads as an
/// invitation; in every other thread it names where to go.
class _WaitingOnThread extends StatelessWidget {
  const _WaitingOnThread({
    required this.waitingOnThisThread,
    required this.onOpen,
  });

  final bool waitingOnThisThread;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surfacePhone,
          border: Border(
            top: BorderSide(color: AppColors.divider.withValues(alpha: 0.9), width: 0.7),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              waitingOnThisThread
                  ? 'she is waiting for your answer'
                  : 'someone is waiting for you in another conversation',
              textAlign: TextAlign.center,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 16,
                color: AppColors.accentTide,
              ),
            ),
            if (!waitingOnThisThread) ...<Widget>[
              const SizedBox(height: 6),
              TextButton(
                onPressed: onOpen,
                child: Text(
                  'back to the inbox',
                  style: AppTypography.labelDim.copyWith(fontSize: 10),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The rule that separates what the player had already read from what the story
/// has just said. Written, not a chip: it is a line in the transcript.
class _NewMessagesRule extends StatelessWidget {
  const _NewMessagesRule({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 1,
              color: AppColors.accentTide.withValues(alpha: 0.35),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'new messages · $count',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 13,
                color: AppColors.accentTide,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 1,
              color: AppColors.accentTide.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// The inline "there is more behind this" line under a part's free sample.
///
/// It disappears when the pack is bought (the branch above is not reachable
/// then) and when the player dismisses it, so it never becomes a wall.
class _PackageOffer extends StatelessWidget {
  const _PackageOffer({
    required this.part,
    required this.onDismiss,
    required this.onOpen,
  });

  final String part;
  final VoidCallback onDismiss;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        border: Border(
          top: BorderSide(
            color: AppColors.accentPremium.withValues(alpha: 0.35),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'multimedia package · part $part',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 13,
                    color: AppColors.accentPremium,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'three more finds and five private conversations from this '
                  'part are still in the file.',
                  style: AppTypography.scriptBody.copyWith(
                    fontSize: 15,
                    height: 1.3,
                    color: AppColors.textSecondary,
                  ),
                ),
                GestureDetector(
                  onTap: onOpen,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'open the rest',
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 15,
                        color: AppColors.accentTide,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.accentTide,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 16),
            color: AppColors.textMuted,
          ),
        ],
      ),
    );
  }
}

/// The input anchor (round 5 §1): the persistent write-message field at
/// the foot of the conversation, above the gesture pill. It is not a
/// text entry — the blinking cursor sells "about to type"; tapping it
/// is the reader's turn to advance (with choices pending, the canned
/// replies above it carry the turn instead). No game chrome: no status
/// line, no speed control, no mute glyph.
class _InputAnchorBar extends StatelessWidget {
  const _InputAnchorBar({required this.onTap});

  /// Null when a choice is pending or the run is mid-scene: the bar is
  /// scenery then.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        // Top room clears the notch avatar hanging below the feed.
        padding: const EdgeInsets.fromLTRB(16, 26, 16, 10),
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF333333), width: 1),
            ),
            child: Row(
              children: <Widget>[
                const Text(
                  'write message',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    color: Color(0xFF666666),
                  ),
                ),
                const SizedBox(width: 3),
                const _BlinkingCursor(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The cursor after "write message": a 1x18px white bar hard-blinking on
/// an 0.8s cycle (1.6s controller, thresholded at the midpoint).
class _BlinkingCursor extends StatefulWidget {
  const _BlinkingCursor();

  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Opacity(
          opacity: _controller.value < 0.5 ? 1.0 : 0.0,
          child: const SizedBox(
            width: 1,
            height: 18,
            child: ColoredBox(color: Color(0xFFFFFFFF)),
          ),
        );
      },
    );
  }
}

/// The player's anchor avatar (round 5 §4): a 56px disc floating in the
/// feed's bottom notch — `#1E1E1E` fill, 2px accent ring, soft accent
/// glow (8px blur, 30%), the player's initial (or their uploaded photo)
/// centred. Purely a visual anchor for whose turn it is; no tap target.
class _FeedAnchorAvatar extends StatelessWidget {
  const _FeedAnchorAvatar({required this.profile, required this.accent});

  final PlayerProfile profile;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final String? photoPath = profile.photoPath;
    final String? photo = photoPath != null &&
            photoPath.isNotEmpty &&
            File(photoPath).existsSync()
        ? photoPath
        : null;
    final Widget core = photo != null
        ? Image.file(
            File(photo),
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                _initialDisc(),
          )
        : _initialDisc();
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF1E1E1E),
        border: Border.all(color: accent, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.3),
            blurRadius: 8,
          ),
        ],
      ),
      child: ClipOval(child: core),
    );
  }

  Widget _initialDisc() {
    final String name = profile.playerName.trim();
    final String initial =
        name.isEmpty ? 'N' : name.substring(0, 1).toUpperCase();
    return Center(
      child: Text(
        initial,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// The feed's bottom edge (round 5 §4): straight sides, then one smooth
/// arch scooping UP into the feed at dead centre (120px wide, 40px
/// deep). The anchor avatar floats in the scoop.
class _FeedNotchClipper extends CustomClipper<Path> {
  const _FeedNotchClipper();

  @override
  Path getClip(Size size) {
    final double w = size.width;
    final double h = size.height;
    final double cx = w / 2;
    const double halfWidth = 60;
    const double depth = 40;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(cx + halfWidth, h)
      ..quadraticBezierTo(cx, h - 2 * depth, cx - halfWidth, h)
      ..lineTo(0, h)
      ..close();
  }

  @override
  bool shouldReclip(_FeedNotchClipper oldClipper) => false;
}

/// Footer shown in read-only archive mode instead of the input anchor.
/// Shown in a conversation that is not the one a pending choice belongs to.
class _ToolNotOnScreen extends StatelessWidget {
  const _ToolNotOnScreen({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        decoration: BoxDecoration(
          color: AppColors.surfaceCard.withValues(alpha: 0.92),
          border: Border(
            top: BorderSide(color: AppColors.divider.withValues(alpha: 0.8)),
          ),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.terminal_rounded,
                size: 16, color: AppColors.accentTide),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'The decryption tool is waiting to open',
                style: AppTypography.bodySmall.copyWith(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Text(
              'open it',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 15,
                color: AppColors.accentTide,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceElsewhere extends StatelessWidget {
  const _ChoiceElsewhere({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        decoration: BoxDecoration(
          color: AppColors.surfaceCard.withValues(alpha: 0.92),
          border: Border(
            top: BorderSide(color: AppColors.divider.withValues(alpha: 0.8)),
          ),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.alt_route_rounded,
                size: 16, color: AppColors.accentTide),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'A choice is waiting in another conversation',
                style: AppTypography.bodySmall.copyWith(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Text(
              'back to the inbox',
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 15,
                color: AppColors.accentTide,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyFooter extends StatelessWidget {
  const _ReadOnlyFooter({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 14),
      decoration: const BoxDecoration(
        color: AppColors.surfacePhone,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.lock_clock_rounded, size: 13, color: AppColors.textMuted),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              'read-only archive · no signal to ${thread.displayName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.scriptCaption.copyWith(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// The character a private relay belongs to, or null for the group thread.
///
/// Only a direct message has one person behind it, and only a person who has a
/// dossier entry can be opened — a system thread must not create a dead link.
/// Cluster rule (master prompt §2B): only a cluster's first message
/// carries the outside timestamp — a cluster is one sender speaking with
/// under five minutes between lines (system/thought lines always break).
bool _startsCluster(List<ChatMessage> messages, int index) {
  if (index <= 0) return true;
  final ChatMessage prev = messages[index - 1];
  final ChatMessage cur = messages[index];
  bool breaks(ChatMessage m) =>
      m.messageType == MessageType.system ||
      m.messageType == MessageType.thought;
  if (prev.senderId != cur.senderId || breaks(prev) || breaks(cur))
    return true;
  final DateTime? a = StoryClock.parse(prev.inGameTimestamp);
  final DateTime? b = StoryClock.parse(cur.inGameTimestamp);
  if (a == null || b == null) return true;
  int gap = b.difference(a).inMinutes;
  if (gap < 0) gap += 24 * 60;
  return gap >= 5;
}

String? _dossierIdFor(ChatThread thread) {
  if (thread.isGroup) return null;
  final String id = ChatThreads.characterForThread(thread.threadId);
  return CastDirectory.byId(id) == null ? null : id;
}

/// What the player sees when the run stops on a fault.
///
/// The message is already written for a person (see `core/util/report.dart`);
/// this only has to be calm, legible, and offer one thing to do.
class _FaultPlate extends StatelessWidget {
  const _FaultPlate({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: AppColors.surfacePhone,
          border: Border(
            top: BorderSide(
              color: AppColors.accentCrimson.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(width: 12, height: 1, color: AppColors.accentCrimson),
                const SizedBox(width: 8),
                Text(
                  'the relay dropped',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 14,
                    color: AppColors.accentCrimson,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: AppTypography.bodySmall),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: onRetry,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.accentTide, width: 0.9),
                ),
                child: Text(
                  'TRY AGAIN',
                  style: AppTypography.label.copyWith(
                    fontSize: 11,
                    color: AppColors.accentTide,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
