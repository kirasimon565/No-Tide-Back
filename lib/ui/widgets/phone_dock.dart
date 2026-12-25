import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/phone_os_provider.dart';

/// One app slot in the dock: a bespoke OS glyph over a small label, with
/// the same unread badge treatment as the home grid tiles.
class DockApp {
  const DockApp({
    required this.label,
    required this.painter,
    required this.onTap,
    this.badge = 0,
  });

  final String label;
  final CustomPainter painter;
  final VoidCallback onTap;
  final int badge;
}

/// The phone OS app dock (spec §1, revised): a frosted-glass bar carrying
/// favourite *apps* — Messages, Notes, Files, Terminal — never navigation
/// buttons (that job belongs to the gesture bar). It floats 20px off the
/// sides, blurs the wallpaper behind a real [BackdropFilter], and its
/// tint picks up the player's accent colour, so a Profile colour pick
/// recolours the glass next frame.
class PhoneDock extends ConsumerWidget {
  const PhoneDock({super.key, required this.apps});

  final List<DockApp> apps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            key: const Key('os-app-dock'),
            height: 86,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  accent.withValues(alpha: 0.16),
                  const Color(0xFF0B1116).withValues(alpha: 0.42),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: <Widget>[
                for (final DockApp app in apps) _DockSlot(app: app),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockSlot extends StatelessWidget {
  const _DockSlot({required this.app});

  final DockApp app;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: app.onTap,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                SizedBox(
                  width: 32,
                  height: 32,
                  child: CustomPaint(painter: app.painter),
                ),
                if (app.badge > 0)
                  Positioned(
                    top: -5,
                    right: -5,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5484D),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.7)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        app.badge > 99 ? '99+' : '${app.badge}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              app.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                // Deterministic line box: a two-line label (long locales,
                // e.g. "Nachrichten") must fit the 86px dock either way the
                // platform font metrics fall — 32 icon + 4 gap + 2 lines at
                // 1.05 = 59px of the 66px content height.
                height: 1.05,
                color: Colors.white,
                shadows: <Shadow>[Shadow(color: Colors.black87, blurRadius: 6)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
