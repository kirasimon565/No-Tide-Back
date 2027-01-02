import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/i18n/app_localizations.dart';
import '../../providers/game_state_provider.dart';
import '../../core/constants/asset_catalog.dart';
import '../../models/chat_thread.dart';
import 'chat_room_screen_route.dart';
import 'glitch_effects.dart';
import '../screens/phone_inbox_screen.dart';

/// The app's navigator, reachable from above it.
///
/// [NotificationBannerHost] is wrapped around the navigator in `app.dart`, so
/// `Navigator.of(context)` from inside the host finds nothing — the key is how
/// the pop-up opens the conversation it is announcing.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Interactive top banner raised when a bubble lands in a conversation the
/// player is not reading. Tapping it jumps straight into the pinged chat.
class NotificationBannerHost extends ConsumerStatefulWidget {
  const NotificationBannerHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<NotificationBannerHost> createState() => _NotificationBannerHostState();
}

class _NotificationBannerHostState extends ConsumerState<NotificationBannerHost> {
  // No auto-dismiss timer, by design: the card stays until the player
  // taps it open, taps the close button, or swipes it down. Queued
  // cards wait in the provider and advance on dismissal.

  /// Applies the thread-open to the run without letting its persist tail
  /// gate navigation.
  ///
  /// `openThread` sets its state synchronously and only then awaits the
  /// thread-state write (every thread, every message, the evidence list —
  /// through a mirror that may not be open yet early in a session, where
  /// the `db` getter throws). Awaiting it here meant a slow or failing
  /// write dismissed the card and opened nothing: the tap looked dead.
  Future<void> _openThreadBestEffort(String threadId) async {
    try {
      await ref.read(gameStateProvider.notifier).openThread(threadId);
    } catch (error) {
      debugPrint('NotificationBannerHost: opening $threadId failed: $error');
    }
  }

  Future<void> _open(InAppNotification notification) async {
    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    notifier.dismissNotification();
    // This host now lives above the navigator, so `Navigator.of(context)` has
    // nothing to find: the root navigator is reached by key.
    final NavigatorState? navigator = rootNavigatorKey.currentState;
    final GameScreenState state = ref.read(gameStateProvider);
    final bool alreadyThere = state.openThreadId == notification.threadId;
    unawaited(_openThreadBestEffort(notification.threadId));
    if (!mounted || navigator == null || alreadyThere) return;
    // Land on the canonical stack [home, inbox, chat] instead of pushing
    // over whatever screen is on top: a chat opened over Settings made
    // Back tour Settings -> ... -> Messenger. A live puzzle keeps the
    // old behaviour (the chat covers the tool; Back returns to it).
    if (state.puzzleRequest != null) {
      unawaited(navigator.push(chatRoomRoute(notification.threadId)));
      return;
    }
    bool foundInbox = false;
    navigator.popUntil((Route<dynamic> route) {
      if (route.settings.name == 'inbox') foundInbox = true;
      return route.settings.name == 'inbox' ||
          route.settings.name == 'phone';
    });
    if (!foundInbox) {
      navigator.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'inbox'),
          builder: (BuildContext _) => const PhoneInboxScreen(),
        ),
      );
    }
    unawaited(navigator.push(chatRoomRoute(notification.threadId)));
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    final GameScreenState state = ref.watch(gameStateProvider);
    final InAppNotification? notification = state.pendingNotification;

    return Stack(
      children: <Widget>[
        Positioned.fill(child: widget.child),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: AnimatedSlide(
              offset: notification == null ? const Offset(0, -1.4) : Offset.zero,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: notification == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: notification == null
                    ? const SizedBox(height: 0)
                    : Dismissible(
                        key: ValueKey<InAppNotification>(notification),
                        direction: DismissDirection.down,
                        background: const SizedBox.shrink(),
                        onDismissed: (DismissDirection _) => ref
                            .read(gameStateProvider.notifier)
                            .dismissNotification(),
                        child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                        // Episode 2 glass, same family as the status bar and
                        // the dock: sigma-20 frost over the #0B1116 tint, a
                        // divider hairline, 20px corners. The shadow lives on
                        // the outer box so the clip cannot crop it.
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 18,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(
                                sigmaX: reduceMotion ? 0 : 20,
                                sigmaY: reduceMotion ? 0 : 20,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0B1116)
                                      .withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color:
                                        AppColors.divider.withValues(alpha: 0.85),
                                    width: 0.8,
                                  ),
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () => _open(notification),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        11,
                                        6,
                                        11,
                                      ),
                                      child: Row(
                                children: <Widget>[
                                  // Their face, not a bell: a pop-up from the
                                  // cast should look like the cast.
                                  ClipOval(
                                    child: SizedBox(
                                      width: 30,
                                      height: 30,
                                      child: Image.asset(
                                        AssetCatalog.avatar(
                                          ChatThreads.characterForThread(
                                            notification.threadId,
                                          ),
                                        ),
                                        fit: BoxFit.cover,
                                        errorBuilder: (BuildContext c, Object e,
                                                StackTrace? s) =>
                                            const ColoredBox(
                                          color: AppColors.surfaceElevated,
                                          child: Icon(
                                            Icons.person_rounded,
                                            size: 16,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Row(
                                          children: <Widget>[
                                            // The Ep2 unread mark: same blue
                                            // dot the inbox rows pulse.
                                            const PulseDot(
                                              color: AppColors.unreadDot,
                                              size: 7,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                // Through the conversation's own
                                                // name field, so the pop-up can
                                                // never drift from the chat list
                                                // (and follows the display-names-
                                                // stay-EN decision automatically):
                                                // 'Island Group', as named in
                                                // ChatThreads.seed.
                                                notification.threadId
                                                        .startsWith('group')
                                                    ? ChatThreads.displayNameFor(notification.threadId, context.l10n)
                                                    : notification.senderName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTypography.sectionTitle
                                                    .copyWith(fontSize: 14.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          notification.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.bodySmall.copyWith(
                                            fontSize: 12.5,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () =>
                                        ref.read(gameStateProvider.notifier).dismissNotification(),
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 15,
                                      color: AppColors.textMuted,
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
