import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/phone_dock.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/phone_navigator.dart';
import '../widgets/phone_wallpaper.dart';
import 'blue_lab_screen.dart';
import 'wallpaper_picker_screen.dart';
import 'evidence_vault_screen.dart';
import 'hacking_tool_screen.dart';
import 'notes_screen.dart';
import 'phone_inbox_screen.dart';
import 'player_profile_screen.dart';

/// The Phone OS home screen (Episode 2 spec §1/§9).
///
/// Full-screen OS — no floating phone, no cliff diorama. Wallpaper (free /
/// paid-animated / custom-over-40%-black), a centred 2×2 app grid with the
/// bespoke icons, Blue sitting apart beneath it (Maya's personal app, not
/// part of the work grid), the frosted dock, edge-swipe back, and the
/// idle "waiting" state: after 10s with no chat open the screen dims 10%
/// and a slow heartbeat starts under the wallpaper.
class PhoneHomeScreen extends ConsumerStatefulWidget {
  const PhoneHomeScreen({this.firstLaunch = false, super.key});

  /// True straight after registration: forwarded to the inbox, which closes
  /// the thread registration opened (its long-standing first-frame rule).
  final bool firstLaunch;

  @override
  ConsumerState<PhoneHomeScreen> createState() => _PhoneHomeScreenState();
}

class _PhoneHomeScreenState extends ConsumerState<PhoneHomeScreen> {
  Timer? _idleTimer;
  Timer? _heartbeatTimer;
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _armIdleTimer();
    // Leave-and-resume (spec §10.3): replay the persisted OS stack above
    // this Home if the app died inside an app or a chat. Guarded on being
    // the current route so a frame-late restore can never double-push
    // over something the player already opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ModalRoute<dynamic>? route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      final PhoneOsState os = ref.read(phoneOsProvider);
      restoreNavStack(context, os.navStack, os.notes);
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _heartbeatTimer?.cancel();
    super.dispose();
  }

  /// Any touch wakes the screen (spec §9 hangs off inactivity, not the clock).
  void _wake() {
    if (_waiting) {
      setState(() => _waiting = false);
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
    }
    _armIdleTimer();
  }

  void _armIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      // Only when no chat is active: opening Messages hands the screen to
      // the story, which owns the waiting beats from there.
      if (ref.read(gameStateProvider).openThreadId != null) return;
      setState(() => _waiting = true);
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (AudioService.canUsePlatform) {
          unawaited(ref.read(audioServiceProvider).playSfx('heartbeat_slow.mp3', volume: 0.5));
        }
      });
    });
  }

  void _backToTitle() {
    unawaited(ref.read(hapticsServiceProvider).closeThud());
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// The leave-and-resume route name for a grid app (spec §10.3).
  String _routeNameFor(Widget screen) => switch (screen.runtimeType) {
        PhoneInboxScreen => 'inbox',
        NotesScreen => 'notes',
        BlueLabScreen => 'blue',
        EvidenceVaultScreen => 'evidence',
        PlayerProfileScreen => 'profile',
        HackingToolScreen => 'tunerManual',
        _ => 'phone_app',
      };

  Future<void> _openApp(Widget screen) async {
    // Fire-and-forget: navigation must never wait on a platform channel
    // (in widget tests the reply is not guaranteed to land, and on device
    // a slow haptic service would make every app open feel drunk).
    unawaited(ref.read(hapticsServiceProvider).openTap());
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: _routeNameFor(screen)),
        builder: (BuildContext _) => screen,
      ),
    );
    if (mounted) _wake();
  }

  @override
  Widget build(BuildContext context) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final GameScreenState game = ref.watch(gameStateProvider);
    final int unread = game.unreadTotal;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1116),
      body: EdgeSwipeBack(
        onDown: _wake,
        onEdgeBack: _backToTitle,
        // _backToTitle plays its own close thud.
        hapticOnEdge: false,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            PhoneWallpaper(def: os.wallpaper, customPath: os.customWallpaperPath),
            // Long-press anywhere on the wallpaper opens the picker (§1).
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: () => _openApp(const WallpaperPickerScreen()),
              child: const SizedBox.expand(),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  NtbStatusBar(
                    game: game),
                  // Spec §1: Home is a phone's home screen, not a game menu —
                  // no episode/location readout. The framed portrait disc
                  // stays top-right: the profile entry, drawn as OS chrome.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        _ProfileDisc(
                          onTap: () => _openApp(const PlayerProfileScreen()),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                _OsAppIcon(
                                  label: 'Messages',
                                  badge: unread,
                                  onTap: () => _openApp(PhoneInboxScreen(firstLaunch: widget.firstLaunch)),
                                  painter: const _SecureCommsPainter(),
                                ),
                                const SizedBox(width: 34),
                                _OsAppIcon(
                                  label: 'Signal Tuner',
                                  onTap: () => _openApp(
                                    const HackingToolScreen(
                                      puzzleId: 'manual_relay_probe',
                                      difficulty: 'medium',
                                      targetFile: 'vid_abigail_corrupted_01.mp4',
                                      manual: true,
                                    ),
                                  ),
                                  painter: const _GlitchTerminalPainter(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 30),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                _OsAppIcon(
                                  label: 'Notes',
                                  onTap: () => _openApp(const NotesScreen()),
                                  painter: const _NotepadPainter(),
                                ),
                                const SizedBox(width: 34),
                                _OsAppIcon(
                                  label: 'Evidence',
                                  badge: game.evidence.length,
                                  onTap: () => _openApp(const EvidenceVaultScreen()),
                                  painter: const _EvidencePainter(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 30),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                _OsAppIcon(
                                  label: 'Blue',
                                  onTap: () => _openApp(const BlueLabScreen()),
                                  painter: const _FlaskPainter(),
                                ),
                                const SizedBox(width: 34),
                                _OsAppIcon(
                                  label: 'Settings',
                                  onTap: () => _openApp(const WallpaperPickerScreen()),
                                  painter: const _GearPainter(),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PhoneDock(
                    onHome: () => _wake(),
                    onBack: _backToTitle,
                  ),
                ],
              ),
            ),
            // The waiting dim (§9): 10% darker, heartbeat already ticking.
            if (_waiting)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(color: Colors.black.withValues(alpha: 0.10)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The player's framed portrait in the home header — tap opens the dossier.
class _ProfileDisc extends ConsumerWidget {
  const _ProfileDisc({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(gameStateProvider.select((g) => g.profile));
    final String? path = profile.photoPath;
    final bool hasPhoto = path != null && path.isNotEmpty && File(path).existsSync();
    final Color? inner = profile.frameInnerColor == null
        ? null
        : Color(profile.frameInnerColor!);
    final Color? glow = profile.frameGlowColor == null
        ? null
        : Color(profile.frameGlowColor!);
    final double radius =
        profile.frameRadius >= 999 ? 999 : profile.frameRadius.clamp(0, 40).toDouble();
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: radius >= 999 ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: radius >= 999 ? null : BorderRadius.circular(radius),
          color: const Color(0xFF232B32),
          border: Border.all(color: inner ?? Colors.white24, width: inner == null ? 1 : 2),
          boxShadow: glow == null
              ? null
              : <BoxShadow>[BoxShadow(color: glow.withValues(alpha: 0.8), blurRadius: 12)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius >= 999 ? 999 : radius),
          child: hasPhoto
              ? Image.file(File(path), fit: BoxFit.cover)
              : Center(
                  child: Text(
                    profile.playerName.isEmpty
                        ? '?'
                        : profile.playerName.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// One OS icon (spec §1): flat 64px tile, 16px corners,
/// bespoke glyph, label, press-shrink to 0.95.
class _OsAppIcon extends StatefulWidget {
  const _OsAppIcon({
    required this.label,
    required this.onTap,
    required this.painter,
    this.badge = 0,
  });

  final String label;
  final VoidCallback onTap;
  final CustomPainter painter;
  final int badge;

  @override
  State<_OsAppIcon> createState() => _OsAppIconState();
}

class _OsAppIconState extends State<_OsAppIcon> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    const double side = 64;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedScale(
            scale: _pressed ? 0.90 : 1.0,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: side,
                  height: side,
                  decoration: BoxDecoration(
                    color: const Color(0xFF141B21).withValues(alpha: 0.72),
                    // Quarter-side corners: 16px on the 64px tile, no shadow.
                    borderRadius: BorderRadius.circular(side * 0.25),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: CustomPaint(painter: widget.painter),
                ),
                if (widget.badge > 0)
                  Positioned(
                    top: -6,
                    right: -6,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5484D),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.7)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        widget.badge > 99 ? '99+' : '${widget.badge}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              shadows: const <Shadow>[Shadow(color: Colors.black87, blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- bespoke glyphs

/// Messages: an angular secure-comms bubble with a keyhole — deliberately
/// not the stock chat bubble (§1).
class _SecureCommsPainter extends CustomPainter {
  const _SecureCommsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final Path bubble = Path()
      ..moveTo(w * 0.20, h * 0.22)
      ..lineTo(w * 0.80, h * 0.22)
      ..lineTo(w * 0.80, h * 0.62)
      ..lineTo(w * 0.46, h * 0.62)
      ..lineTo(w * 0.30, h * 0.80)
      ..lineTo(w * 0.30, h * 0.62)
      ..lineTo(w * 0.20, h * 0.62)
      ..close();
    canvas.drawPath(bubble, stroke);
    // Keyhole.
    canvas.drawCircle(Offset(w * 0.5, h * 0.38), 4.2, Paint()..color = const Color(0xFF4D7CFE));
    final Path stem = Path()
      ..moveTo(w * 0.5, h * 0.42)
      ..lineTo(w * 0.5, h * 0.54);
    canvas.drawPath(
      stem,
      Paint()
        ..color = const Color(0xFF4D7CFE)
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SecureCommsPainter old) => false;
}

/// Hacking tool: glitchy corrupted terminal — `>_` split red/green (§1).
class _GlitchTerminalPainter extends CustomPainter {
  const _GlitchTerminalPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final TextPainter base = TextPainter(
      text: TextSpan(
        text: '>_',
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontWeight: FontWeight.w700,
          fontSize: size.width * 0.36,
          color: const Color(0xFF3FB96B),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final Offset at = Offset(
      (size.width - base.width) / 2,
      (size.height - base.height) / 2,
    );
    final TextStyle baseStyle = (base.text as TextSpan).style!;
    for (final (Offset shift, Color color) in <(Offset, Color)>[
      (const Offset(2, 0), const Color(0xFFE5484D).withValues(alpha: 0.75)),
      (const Offset(-2, 0), const Color(0xFF39C2D7).withValues(alpha: 0.75)),
      (Offset.zero, const Color(0xFF3FB96B)),
    ]) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: '>_', style: baseStyle.copyWith(color: color)),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(at.dx + shift.dx, at.dy + shift.dy);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }
    // Scanline tears.
    final Paint tear = Paint()..color = const Color(0xFF3FB96B).withValues(alpha: 0.5);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.16, size.height * 0.34, size.width * 0.68, 1.6), tear);
    canvas.drawRect(Rect.fromLTWH(size.width * 0.22, size.height * 0.66, size.width * 0.5, 1.4), tear);
  }

  @override
  bool shouldRepaint(_GlitchTerminalPainter old) => false;
}

/// Notes: Maya's minimalist notepad — sheet, ring holes, three rules (§1).
class _NotepadPainter extends CustomPainter {
  const _NotepadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final RRect sheet = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.26, h * 0.16, w * 0.48, h * 0.68),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.94)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(Offset(w * 0.5, h * 0.16), 3.4, Paint()..color = const Color(0xFF8FA3B0));
    final Paint line = Paint()
      ..color = const Color(0xFF9FB2BE)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final double y = h * (0.36 + i * 0.14);
      canvas.drawLine(Offset(w * 0.34, y), Offset(w * (i == 1 ? 0.60 : 0.66), y), line);
    }
  }

  @override
  bool shouldRepaint(_NotepadPainter old) => false;
}

/// Evidence: locked folder with a magnifier (§1).
class _EvidencePainter extends CustomPainter {
  const _EvidencePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    const Color amber = Color(0xFFF0B93E);
    final Path folder = Path()
      ..moveTo(w * 0.18, h * 0.30)
      ..lineTo(w * 0.42, h * 0.30)
      ..lineTo(w * 0.50, h * 0.38)
      ..lineTo(w * 0.82, h * 0.38)
      ..lineTo(w * 0.82, h * 0.78)
      ..lineTo(w * 0.18, h * 0.78)
      ..close();
    canvas.drawPath(
      folder,
      Paint()
        ..color = amber.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    // Magnifier.
    final Offset lens = Offset(w * 0.62, h * 0.58);
    canvas.drawCircle(
      lens,
      w * 0.13,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawLine(
      Offset(lens.dx + w * 0.09, lens.dy + w * 0.09),
      Offset(w * 0.80, h * 0.78),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_EvidencePainter old) => false;
}

/// Blue: ultra-thin silver flask outline (§8's glassware language).
class _FlaskPainter extends CustomPainter {
  const _FlaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint stroke = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final Path flask = Path()
      ..moveTo(w * 0.38, h * 0.18)
      ..lineTo(w * 0.62, h * 0.18)
      ..moveTo(w * 0.44, h * 0.18)
      ..lineTo(w * 0.44, h * 0.44)
      ..lineTo(w * 0.26, h * 0.78)
      ..quadraticBezierTo(w * 0.5, h * 0.86, w * 0.74, h * 0.78)
      ..lineTo(w * 0.56, h * 0.44)
      ..lineTo(w * 0.56, h * 0.18);
    canvas.drawPath(flask, stroke);
    // Bioluminescent fill, low in the flask.
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.70),
      w * 0.10,
      Paint()..color = const Color(0xFF3FA9F5).withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_FlaskPainter old) => false;
}

/// Settings (the wallpaper picker door): a gear in the same silver
/// line-work as the flask — ring, eight teeth, hub.
class _GearPainter extends CustomPainter {
  const _GearPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Offset c = Offset(w * 0.5, h * 0.5);
    final Paint teeth = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 8; i++) {
      final double a = (i * 45 - 90) * math.pi / 180;
      final Offset dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * (w * 0.24), c + dir * (w * 0.335), teeth);
    }
    final Paint ring = Paint()
      ..color = const Color(0xFFC9D2D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(c, w * 0.225, ring);
    canvas.drawCircle(c, w * 0.09, ring);
  }

  @override
  bool shouldRepaint(_GearPainter old) => false;
}
