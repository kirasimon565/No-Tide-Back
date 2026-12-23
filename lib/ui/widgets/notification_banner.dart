import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/game_state_provider.dart';
import '../../core/constants/asset_catalog.dart';
import '../../models/chat_thread.dart';
import 'chat_room_screen_route.dart';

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
  InAppNotification? _shown;
  Timer? _timer;

  void _scheduleDismiss(InAppNotification notification) {
    _timer?.cancel();
    _timer = Timer(notification.at, () {
      if (!mounted) return;
      // A banner can be cleared by opening its thread or starting a new run.
      // Its old timer must never dismiss a different card that arrived later.
      if (!identical(
        ref.read(gameStateProvider).pendingNotification,
        notification,
      )) {
        return;
      }
      ref.read(gameStateProvider.notifier).dismissNotification();
    });
  }

  Future<void> _open(InAppNotification notification) async {
    final GameStateNotifier notifier = ref.read(gameStateProvider.notifier);
    notifier.dismissNotification();
    // This host now lives above the navigator, so `Navigator.of(context)` has
    // nothing to find: the root navigator is reached by key.
    final NavigatorState? navigator = rootNavigatorKey.currentState;
    final GameScreenState state = ref.read(gameStateProvider);
    final bool alreadyThere = state.openThreadId == notification.threadId;
    await notifier.openThread(notification.threadId);
    if (!mounted || navigator == null || alreadyThere) return;
    await navigator.push(chatRoomRoute(notification.threadId));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    final GameScreenState state = ref.watch(gameStateProvider);
    final InAppNotification? notification = state.pendingNotification;

    if (notification == null) {
      _timer?.cancel();
      _timer = null;
      _shown = null;
    } else if (!identical(notification, _shown)) {
      _shown = notification;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleDismiss(notification));
    }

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
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                        // Episode 2 glass, same family as the status bar and
                        // the dock: sigma-20 frost over the #0B1116 tint, a
                        // divider hairline, 20px corners. The shadow lives on
                        // the outer box so the clip cannot crop it.
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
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
                                        Text(
                                          notification.threadId.startsWith('group')
                                              ? 'the island group'
                                              : '${notification.senderName} · private',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.scriptCaption.copyWith(
                                            fontSize: 14,
                                            color: AppColors.accentTide,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          notification.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.bodySmall.copyWith(
                                            fontSize: 12.5,
                                            color: AppColors.textPrimary,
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
      ],
    );
  }
}
