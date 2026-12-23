import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../engine/ntb_interpreter.dart';
import '../../models/chat_message.dart';
import '../../models/chat_thread.dart';
import '../../models/ntb_ast_node.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../models/phone_os.dart' show CharacterPresence;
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
              child: Column(
            children: <Widget>[
              _ChatHeader(
                thread: thread,
                dossierId: _dossierIdFor(thread),
                economy: economy,
                playerName:
                    ref.read(gameStateProvider.notifier).profile.playerName,
                typingName: ref
                    .read(gameStateProvider.notifier)
                    .typingNameFor(thread.threadId),
              ),
              Expanded(
                child: Stack(
                  children: <Widget>[
                    NotificationListener<ScrollNotification>(
                      onNotification: (ScrollNotification notification) {
                        // `ScrollEnd` is a scroll *activity*; the notification is
                        // `ScrollEndNotification`.
                        if (notification is ScrollEndNotification &&
                            _newMessageUnread &&
                            _pinnedToBottom) {
                          setState(() => _newMessageUnread = false);
                        }
                        return false;
                      },
                      child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
                      itemCount: messages.length +
                          (typing ? 1 : 0) +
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
                        if (at >= messages.length) {
                          return TypingIndicatorBubble(
                            // Named from the sender the script is about to
                            // speak as, so a group thread says "Maya is typing"
                            // rather than "Someone".
                            name: ref
                                    .read(gameStateProvider.notifier)
                                    .typingNameFor(thread.threadId) ??
                                _displayName(thread.threadId, thread),
                            accent: AppColors.forCharacter(
                              ChatThreads.characterForThread(thread.threadId),
                            ),
                          );
                        }
                        final ChatMessage message = messages[at];
                        return MessageBubble(
                          message: message,
                          isGroup: thread.isGroup,
                          playerAccent: playerAccent,
                          hallucinatingCharacter: game.hallucinatingCharacter,
                          onOpenSender: (String senderId) =>
                              _openDossier(context, senderId),
                          onDecrypt: message.needsDecryption
                              ? () => _openHacking(message.mediaFile ?? '')
                              : null,
                        );
                      },
                      ),
                    ),
                    // Shown only when the player has scrolled up and the
                    // script kept talking underneath.
                    if (_newMessageUnread)
                      Positioned(
                        right: 14,
                        bottom: 10,
                        child: _JumpToLatest(onTap: () => _scrollToBottom()),
                      ),
                    if (messages.isEmpty)
                      Center(
                        child: Text(
                          '> NO MESSAGES ON THIS RELAY YET',
                          style: AppTypography.monoCaption.copyWith(letterSpacing: 1.6),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.readOnly)
                _ReadOnlyFooter(thread: thread)
              else if (!economy.multimediaUnlocked &&
                  game.packageNoticePart != null)
                // The free sample of this part has just been read. Say what it
                // was part of, where the player is looking, and get on with the
                // episode — a store sheet would stop the story dead.
                _PackageOffer(
                  part: game.packageNoticePart!,
                  onDismiss: () =>
                      ref.read(gameStateProvider.notifier).dismissPackageNotice(),
                  onOpen: () => showStoreModalSheet(context, focusMultimedia: true),
                )
              else if (game.activeChoice != null &&
                  game.activeChoice!.isNotEmpty &&
                  // Only offer options while the interpreter is genuinely
                  // parked on them. `activeChoice` is plain state and can
                  // outlive the choice it belongs to; the interpreter's own
                  // status is published on every transition, so pairing the two
                  // makes a stale, already-answered drawer impossible.
                  game.interpreterStatus ==
                      InterpreterStatus.awaitingChoice &&
                  _ownsChoice(game))
                ChoiceDrawer(
                  options: game.activeChoice!,
                  economy: economy,
                  // The drawer is where the player speaks as themselves, so it
                  // carries their face and their name.
                  profile: game.profile,
                  avatarCacheKey: game.profile.photoPath,
                  onSelected: _onChoiceSelected,
                )
              else if (game.bootError != null)
                // An interpreter fault used to leave this screen simply
                // stopped: `bootError` was written and read by no widget, so
                // there was no message, no retry and no way to tell a fault
                // from a quiet scene. It has a plate of its own now.
                _FaultPlate(
                  message: game.bootError!,
                  onRetry: () => ref
                      .read(gameStateProvider.notifier)
                      .resume(),
                )
              else if (game.interpreterStatus ==
                  InterpreterStatus.awaitingChoice)
                // A choice is waiting, but it belongs to another conversation.
                // Showing the composer here would look like nothing is happening
                // while the story is actually parked — say where it is instead.
                _ChoiceElsewhere(
                  onOpen: () {
                    // The inbox owns the choice-following: popping back is
                    // enough, it reads `pendingChoiceThread` and opens the right
                    // conversation. Opening here as well would stack two routes.
                    Navigator.of(context).pop();
                  },
                )
              else if (game.puzzleRequest != null)
                // A tool request is live but no tool is on screen: the run is
                // parked on an answer nothing can give. This is the reported
                // freeze, and the composer underneath it just looked idle. Say
                // what is holding the story and offer the restart.
                _ToolNotOnScreen(
                  onOpen: () =>
                      ref.read(gameStateProvider.notifier).reopenPuzzle(),
                )
              else if (game.interpreterStatus == InterpreterStatus.awaitingInput &&
                  game.waitingOnThreadId != null)
                // The story is holding a conversation for the player. In the
                // thread it is waiting on that is an invitation; anywhere else
                // it says where to go, because the composer is not the answer.
                _WaitingOnThread(
                  waitingOnThisThread: game.waitingOnThreadId == widget.threadId,
                  onOpen: () => Navigator.of(context).pop(),
                )
              else if (game.interpreterStatus == InterpreterStatus.awaitingInput)
                _TapToContinue(
                  onTap: () => ref.read(gameStateProvider.notifier).tapToContinue(),
                )
              else
                _Composer(
                  muted: game.isMuted,
                  onMute: () => ref.read(gameStateProvider.notifier).toggleMute(),
                  pace: game.paceMultiplier,
                  onPace: (double value) =>
                      ref.read(gameStateProvider.notifier).setPace(value),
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

  String _displayName(String threadId, ChatThread thread) {
    if (thread.isGroup) return 'Someone';
    final String id = ChatThreads.characterForThread(threadId);
    return id.isEmpty ? thread.displayName : id[0].toUpperCase() + id.substring(1);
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

class _ChatHeader extends ConsumerWidget {
  const _ChatHeader({
    required this.thread,
    required this.dossierId,
    required this.economy,
    required this.playerName,
    this.typingName,
  });

  final ChatThread thread;

  /// Set for a private relay: tapping the avatar or the name opens that
  /// person's dossier. The group relay has no single person to open.
  final String? dossierId;
  final PlayerEconomyState economy;
  final String playerName;

  /// Who is typing, when the script identified them.
  final String? typingName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent = AppColors.forCharacter(
      ChatThreads.characterForThread(thread.threadId),
    );
    final bool records = thread.threadId == 'system';
    final GameScreenState gameNow = ref.read(gameStateProvider);
    final String characterId = ChatThreads.characterForThread(thread.threadId);
    final CharacterPresence presence = gameNow.presenceFor(characterId);
    final bool glitching = gameNow.hallucinatingCharacter != null &&
        (gameNow.hallucinatingCharacter == characterId ||
            gameNow.hallucinatingCharacter == dossierId);
    // Spec §3 status line: Online / Offline / "Last seen: [Location], [Time]"
    // from @environment/@location presence. Typing keeps naming its sender.
    final String lastSeen = presence.lastSeenLabel;
    final String status = records
        ? 'archive'
        : switch (thread.onlineStatus) {
            ThreadStatus.online => 'Online',
            ThreadStatus.offline =>
              lastSeen.isEmpty ? 'Offline' : 'Last seen: $lastSeen',
            // A group thread is never just "typing": name the sender.
            ThreadStatus.typing =>
              typingName == null ? 'typing back' : '${typingName!} is typing',
          };

    // The console bar, the same one the inbox draws: clock and balance in the
    // same place on every screen that has a back arrow. The conversation's own
    // state — who is typing, whether the relay is live — rides under the clock,
    // and the who-am-I-talking-to block sits beside it.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        NtbStatusBar(
          game: ref.watch(gameStateProvider)),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 12, 8),
          child: Row(
            children: <Widget>[
              // The way back (spec §1 took it out of the status bar): a
              // quiet chevron and a medium thud; the thread itself closes
              // in dispose.
              GestureDetector(
                onTap: () {
                  unawaited(ref.read(hapticsServiceProvider).closeThud());
                  Navigator.of(context).pop();
                },
                behavior: HitTestBehavior.opaque,
                child: const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 18,
                    color: Color(0xFF9AA7B1),
                  ),
                ),
              ),
              GestureDetector(
                onTap: dossierId == null
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            settings: RouteSettings(name: 'dossier', arguments: dossierId),
                            builder: (BuildContext _) =>
                                CharacterProfileScreen(characterId: dossierId!),
                          ),
                        ),
                child: CharacterAvatar(
                  assetPath: thread.avatarPath,
                  label: thread.displayName,
                  isGroup: thread.isGroup,
                  icon: thread.threadId == 'system'
                      ? Icons.article_outlined
                      : null,
                  size: 30,
                  accent: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: dossierId == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              settings: RouteSettings(name: 'dossier', arguments: dossierId),
                            builder: (BuildContext _) =>
                                  CharacterProfileScreen(characterId: dossierId!),
                            ),
                          ),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Flexible(
                            child: glitching
                                ? ChromaticText(
                                    thread.displayName,
                                    style: AppTypography.sectionTitle.copyWith(
                                      fontSize: 14.5,
                                      color: AppColors.textPrimary,
                                    ),
                                  )
                                : Text(
                                    thread.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.sectionTitle.copyWith(
                                      fontSize: 14.5,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                          ),
                          if (dossierId != null) ...<Widget>[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 15,
                              color: AppColors.textMuted.withValues(alpha: 0.8),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                records
                    ? 'public records'
                    : (thread.isGroup ? 'group relay' : 'private relay'),
                style: AppTypography.scriptCaption.copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
/// Shown in place of the composer while the run waits for the player to walk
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

class _TapToContinue extends StatelessWidget {
  const _TapToContinue({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: AppColors.surfacePhone,
          border: Border(
            top: BorderSide(color: AppColors.divider.withValues(alpha: 0.9), width: 0.7),
          ),
        ),
        // The reader's turn, written as an invitation rather than a bar of
        // console type.
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Semantics(
            button: true,
            label: 'tap to continue',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    'tap to continue',
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 18,
                      color: AppColors.accentTide,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: AppColors.accentTide,
                  ),
                ],
              ),
            ),
          ),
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

class _Composer extends StatelessWidget {
  const _Composer({
    required this.muted,
    required this.onMute,
    required this.pace,
    required this.onPace,
  });

  final bool muted;
  final VoidCallback onMute;
  final double pace;
  final ValueChanged<double> onPace;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 7, 10, 8),
        decoration: BoxDecoration(
          color: AppColors.surfacePhone,
          border: Border(
            top: BorderSide(color: AppColors.divider.withValues(alpha: 0.9), width: 0.7),
          ),
        ),
        child: Row(
          children: <Widget>[
            InkResponse(
              onTap: onMute,
              radius: 20,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  size: 16,
                  color: muted ? AppColors.textMuted : AppColors.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Container(
                height: 36,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCard.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: AppColors.divider.withValues(alpha: 0.8),
                    width: 0.7,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Container(width: 5, height: 5, color: AppColors.accentTide),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'awaiting transmission',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.scriptCaption.copyWith(
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            PopupMenuButton<double>(
              tooltip: 'Playback pacing',
              color: AppColors.surfaceCard,
              onSelected: onPace,
              itemBuilder: (BuildContext context) => <PopupMenuEntry<double>>[
                const PopupMenuItem<double>(value: 1, child: Text('1x — authored pacing')),
                const PopupMenuItem<double>(value: 2, child: Text('2x — faster')),
                const PopupMenuItem<double>(value: 6, child: Text('6x — fastest')),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCard.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: AppColors.divider.withValues(alpha: 0.8),
                    width: 0.7,
                  ),
                ),
                child: Text(
                  '${pace.toStringAsFixed(0)}x',
                  style: AppTypography.label.copyWith(fontSize: 8.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Footer shown in read-only archive mode instead of the composer.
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
