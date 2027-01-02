import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/phone_os_provider.dart';

/// Tap-the-pill Home navigation, shared by every OS screen.
///
/// Pops back to the Phone OS home route (`'phone'`) and keeps it on the
/// stack. Popping to the first route instead unmounts Phone Home and
/// lands on the root router — the studio intro/splash — so the pill
/// read as "go to splash", never "go home". Falls back to the first
/// route only when no Phone Home is in the stack (tests, deep links).
void goToPhoneHome(BuildContext context) {
  Navigator.of(context).popUntil(
    (Route<dynamic> route) =>
        route.settings.name == 'phone' || route.isFirst,
  );
}

/// Pops to the Messenger inbox route (`'inbox'`), stopping at Phone Home
/// (`'phone'`) when no inbox sits below it.
///
/// The conversation back rule: Back from a chat always lands on Messenger,
/// never on whichever screen happened to open it — a dossier pushed from
/// the inbox, a notification hop over Settings, a restored stack.
void popToInbox(BuildContext context) {
  Navigator.of(context).popUntil(
    (Route<dynamic> route) =>
        route.settings.name == 'inbox' || route.settings.name == 'phone',
  );
}

/// The native gesture bar (spec §1, revised): what a real phone actually
/// has at the bottom — no floating Home/Back buttons, no labels, no icons.
///
/// * The home indicator: a fully-rounded pill, 134×5, centred horizontally
///   8px from the bottom edge, coloured with the player's accent. Tap it
///   and you are Home.
/// * Back: an invisible 20px-wide strip down the far-left edge, full
///   height. Tap it — or swipe right from it — and you go back.
///
/// The pill reads the accent exactly the way the rest of the OS does
/// (`phoneOsProvider.accentColor` via `select`), so a Profile colour
/// pick recolours it next frame. Screens that already own the left edge
/// with a swipe (`EdgeSwipeBack`) pass [edgeBack] false and keep only
/// the pill; screens whose left edge is free also take the strip's drag.
class GestureBar extends ConsumerWidget {
  const GestureBar({
    super.key,
    required this.onHome,
    required this.onBack,
    this.edgeBack = true,
    this.edgeDrag = true,
  });

  /// Tap the pill: go Home.
  final VoidCallback onHome;

  /// Tap (or swipe) the left-edge strip: go back.
  final VoidCallback onBack;

  /// Show the invisible left-edge back strip at all.
  final bool edgeBack;

  /// Answer a horizontal swipe on the strip as well as a tap. Off when a
  /// screen's own edge-swipe already owns the gesture (Home), so one
  /// swipe never backs twice.
  final bool edgeDrag;

  /// The home-indicator pill: 134×5, fully rounded, 8px off the bottom.
  static const double pillWidth = 134;
  static const double pillHeight = 5;
  static const double pillBottom = 8;

  /// Width of the invisible left-edge back detector.
  static const double backEdgeWidth = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    return Stack(
      children: <Widget>[
        if (edgeBack)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: backEdgeWidth,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onBack,
              onHorizontalDragEnd: edgeDrag
                  ? (DragEndDetails details) {
                      if ((details.primaryVelocity ?? 0) > 0) onBack();
                    }
                  : null,
              child: const SizedBox.expand(),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Center(
            child: SizedBox(
              width: pillWidth,
              height: pillBottom + pillHeight + 14,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onHome,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: pillBottom),
                    child: Container(
                      key: const Key('gesture-pill-home'),
                      width: pillWidth,
                      height: pillHeight,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(pillHeight / 2),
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
