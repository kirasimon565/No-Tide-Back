import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/i18n/app_localizations.dart';
import '../../models/phone_os.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/gesture_bar.dart';
import '../widgets/os_glyphs.dart';
import '../widgets/phone_dock.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/phone_navigator.dart';
import '../widgets/phone_wallpaper.dart';
import 'blue_lab_screen.dart';
import 'dead_reckoning_screen.dart';
import 'wallpaper_picker_screen.dart';
import 'evidence_vault_screen.dart';
import 'terminal_screen.dart';
import 'notes_screen.dart';
import 'phone_inbox_screen.dart';
import 'player_profile_screen.dart';
import 'settings_screen.dart';
import 'store_screen.dart';

/// The Phone OS home screen (Episode 2 spec §1/§9).
///
/// Full-screen OS — no floating phone, no cliff diorama. Wallpaper (free /
/// paid-animated / custom-over-40%-black), a home grid (Blue, Profile,
/// Settings, Store, Dead Reckoning), the frosted app dock (Messages, Notes, Files,
/// Terminal), the native gesture bar (accent pill tap-to-home, invisible
/// left-edge back strip), a swipe-up app drawer holding the full
/// alphabetical catalogue, edge-swipe back, and the idle "waiting" state:
/// after 10s with no chat open the screen dims 10% and a slow heartbeat
/// starts under the wallpaper.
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
        DeadReckoningScreen => 'dead_reckoning',
        EvidenceVaultScreen => 'evidence',
        PlayerProfileScreen => 'profile',
        SettingsScreen => 'settings',
        StoreScreen => 'store',
        TerminalScreen => 'tunerManual',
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

  /// Where an upward swipe on the grid started. A raw pointer Listener
  /// rides the grid area: it sidesteps the scroll view's gesture arena
  /// entirely, so a swipe-up always reaches the drawer.
  Offset? _drawerDragStart;

  /// Swipe up from the grid (or tap the chevron): the app drawer.
  void _openDrawer(List<_OsAppEntry> apps) {
    unawaited(ref.read(hapticsServiceProvider).openTap());
    final PhoneOsState os = ref.read(phoneOsProvider);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'os_app_drawer'),
        builder: (BuildContext _) => _AppDrawerScreen(
          apps: apps,
          wallpaper: os.wallpaper,
          customWallpaperPath: os.customWallpaperPath,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final GameScreenState game = ref.watch(gameStateProvider);
    final int unread = game.unreadTotal;

    // The whole OS catalogue (spec §1, revised inventory): eight apps,
    // no filler — every tile opens a working screen. Messages, Notes,
    // Files and Terminal ride the dock; Blue, Profile, Settings and
    // Store sit in the home grid (Store rides the grid so players find
    // it up front, not buried in the drawer); the drawer lists them
    // all alphabetically. Settings opens the Settings app, which
    // reaches the wallpaper picker as one of its groups. Dead
    // Reckoning (Kai's chart) joins the drawer as a ninth, bonus entry
    // while AppConfig.deadReckoningEnabled holds; flag off and the
    // catalogue is the original eight again.
    // (The retired titles "Signal Tuner" and "Evidence" never reach the
    // player: the tuner is Terminal, the vault is Files.)
    final List<_OsAppEntry> allApps = <_OsAppEntry>[
      _OsAppEntry(
        id: 'blue',
        label: context.tr('app.blue'),
        painter: const FlaskPainter(),
        onTap: () => _openApp(const BlueLabScreen()),
      ),
      if (AppConfig.deadReckoningEnabled)
        _OsAppEntry(
          id: 'dead_reckoning',
          label: context.tr('app.dead_reckoning'),
          painter: const ChartWakePainter(),
          onTap: () => _openApp(const DeadReckoningScreen()),
        ),
      _OsAppEntry(
        id: 'files',
        label: context.tr('app.files'),
        badge: game.evidence.length,
        painter: const EvidenceFolderPainter(),
        onTap: () => _openApp(const EvidenceVaultScreen()),
      ),
      _OsAppEntry(
        id: 'messages',
        label: context.tr('app.messages'),
        badge: unread,
        painter: const SecureCommsPainter(),
        onTap: () => _openApp(
          PhoneInboxScreen(firstLaunch: widget.firstLaunch),
        ),
      ),
      _OsAppEntry(
        id: 'notes',
        label: context.tr('app.notes'),
        painter: const NotepadPainter(),
        onTap: () => _openApp(const NotesScreen()),
      ),
      _OsAppEntry(
        id: 'profile',
        label: context.tr('app.profile'),
        painter: const ProfileGlyphPainter(),
        onTap: () => _openApp(const PlayerProfileScreen()),
      ),
      _OsAppEntry(
        id: 'settings',
        label: context.tr('app.settings'),
        painter: const GearPainter(),
        onTap: () => _openApp(const SettingsScreen()),
      ),
      _OsAppEntry(
        id: 'store',
        label: context.tr('app.store'),
        painter: const StoreBagPainter(),
        onTap: () => _openApp(const StoreScreen()),
      ),
      _OsAppEntry(
        id: 'terminal',
        label: context.tr('app.terminal'),
        painter: const GlitchTerminalPainter(),
        onTap: () => _openApp(
          const TerminalScreen.menu(),
        ),
      ),
    ];
    // Home grid, in display order: Blue, Profile, Settings, Store and
    // Dead Reckoning — the store and the minigame ride the main grid as
    // first-class apps, not buried in the drawer. The dock below keeps
    // Messages/Notes/Files/Terminal, and the drawer still lists all.
    final List<_OsAppEntry> gridApps = <_OsAppEntry>[
      for (final String appId in const <String>[
        'blue',
        'profile',
        'settings',
        'store',
        'dead_reckoning',
      ])
        for (final _OsAppEntry a in allApps)
          if (a.id == appId) a,
    ];
    _OsAppEntry byId(String appId) =>
        allApps.firstWhere((_OsAppEntry a) => a.id == appId);
    final List<DockApp> dockApps = <DockApp>[
      for (final String appId
          in <String>['messages', 'notes', 'files', 'terminal'])
        DockApp(
          label: byId(appId).label,
          painter: byId(appId).painter,
          badge: byId(appId).badge,
          onTap: byId(appId).onTap,
        ),
    ];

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
                    child: Listener(
                      key: const Key('os-drawer-swipe-zone'),
                      onPointerDown: (PointerDownEvent e) =>
                          _drawerDragStart = e.localPosition,
                      onPointerUp: (PointerUpEvent e) {
                        final Offset? start = _drawerDragStart;
                        _drawerDragStart = null;
                        if (start != null &&
                            e.localPosition.dy - start.dy < -70) {
                          _openDrawer(allApps);
                        }
                      },
                      onPointerCancel: (PointerCancelEvent _) =>
                          _drawerDragStart = null,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              // Spec §1 (revised again): the home grid carries
                              // Blue, Profile, Settings, Store and Dead
                              // Reckoning. The other four apps ride the dock
                              // below; everything lives in the drawer (swipe
                              // up). A Wrap, not a Row: five tiles at 64px
                              // plus up-to-96px labels overflow a narrow
                              // phone in one line — wrapped rows stay
                              // centred and let long DE/FR labels breathe.
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 16,
                                runSpacing: 18,
                                children: <Widget>[
                                  for (final _OsAppEntry app in gridApps)
                                    _OsAppIcon(
                                      label: app.label,
                                      badge: app.badge,
                                      painter: app.painter,
                                      onTap: app.onTap,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // The drawer's affordance: a faint chevron. Tapping it
                  // opens the drawer too; swiping up anywhere on the grid
                  // (the Listener above) does the same.
                  GestureDetector(
                    key: const Key('os-drawer-handle'),
                    onTap: () => _openDrawer(allApps),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 20,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  PhoneDock(apps: dockApps),
                ],
              ),
            ),
            // The native gesture bar rides above everything: the accent
            // pill (tap = home) and the invisible left-edge back strip.
            // The swipe half of back is EdgeSwipeBack's (it already wraps
            // this body), so the strip here answers taps only —
            // edgeDrag: false keeps one swipe from backing twice.
            Positioned.fill(
              child: GestureBar(
                edgeDrag: false,
                onHome: _wake,
                onBack: _backToTitle,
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
    // The frame is the Customize designer's work (round 14): shape,
    // thickness and glow live on the device prefs and repaint here live.
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final String? path = profile.photoPath;
    final bool hasPhoto = path != null && path.isNotEmpty && File(path).existsSync();
    const double side = 38;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: side,
        height: side,
        decoration: avatarFrameDecoration(os: os, side: side),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(os.radiusForSide(side)),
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
          // Capped so a long catalogue label (Dead Reckoning) wraps to
          // two lines inside its drawer row instead of pushing the row
          // past the screen edge.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: Text(
              widget.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                shadows: const <Shadow>[Shadow(color: Colors.black87, blurRadius: 6)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One entry in the OS catalogue: a label, its bespoke glyph, an optional
/// badge and the screen it opens.
class _OsAppEntry {
  const _OsAppEntry({
    required this.id,
    required this.label,
    required this.painter,
    required this.onTap,
    this.badge = 0,
  });

  /// Stable identity ('messages', 'notes', …), independent of the
  /// display language — grid/dock lookups key on this, never on
  /// the (translated) label.
  final String id;

  /// Display label, resolved in the active language at build time
  /// (Phase 1): 'Messages' / 'Nachrichten' / 'Messages'.
  final String label;
  final CustomPainter painter;
  final VoidCallback onTap;
  final int badge;
}

/// The app drawer (spec §1, revised): swipe up from the home grid. The
/// wallpaper blurs and darkens behind the alphabetical catalogue — Blue,
/// Files, Messages, Notes, Profile, Settings, Terminal — and nothing
/// else; the phone stays deliberately sparse. Swipe down, tap the
/// gesture pill, or pick an app to leave it; picking pops the drawer
/// first, then opens the app over Home.
class _AppDrawerScreen extends StatefulWidget {
  const _AppDrawerScreen({
    required this.apps,
    required this.wallpaper,
    required this.customWallpaperPath,
  });

  final List<_OsAppEntry> apps;
  final WallpaperDef wallpaper;
  final String? customWallpaperPath;

  @override
  State<_AppDrawerScreen> createState() => _AppDrawerScreenState();
}

class _AppDrawerScreenState extends State<_AppDrawerScreen> {
  Offset? _dragStart;

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final List<List<_OsAppEntry>> rows = <List<_OsAppEntry>>[];
    for (int i = 0; i < widget.apps.length; i += 3) {
      final int end = i + 3 > widget.apps.length ? widget.apps.length : i + 3;
      rows.add(widget.apps.sublist(i, end));
    }
    return Scaffold(
      key: const Key('os-app-drawer'),
      backgroundColor: const Color(0xFF0B1116),
      body: Listener(
        onPointerDown: (PointerDownEvent e) => _dragStart = e.localPosition,
        onPointerUp: (PointerUpEvent e) {
          final Offset? start = _dragStart;
          _dragStart = null;
          if (start != null && e.localPosition.dy - start.dy > 70) _close();
        },
        onPointerCancel: (PointerCancelEvent _) => _dragStart = null,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            PhoneWallpaper(
              def: widget.wallpaper,
              customPath: widget.customWallpaperPath,
            ),
            // Blurred + darkened: the catalogue floats over a dimmed,
            // out-of-focus copy of the wallpaper.
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(color: Colors.black.withValues(alpha: 0.45)),
            ),
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 34, 24, 40),
                child: Column(
                  children: <Widget>[
                    for (int r = 0; r < rows.length; r++) ...<Widget>[
                      if (r > 0) const SizedBox(height: 30),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          for (int i = 0; i < rows[r].length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 30),
                            _OsAppIcon(
                              label: rows[r][i].label,
                              badge: rows[r][i].badge,
                              painter: rows[r][i].painter,
                              onTap: () {
                                final _OsAppEntry app = rows[r][i];
                                Navigator.of(context).pop();
                                WidgetsBinding.instance
                                    .addPostFrameCallback(
                                  (_) => app.onTap(),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // The same gesture bar as everywhere else: pill tap or a
            // left-edge tap leaves the drawer for Home.
            Positioned.fill(
              child: GestureBar(onHome: _close, onBack: _close),
            ),
          ],
        ),
      ),
    );
  }
}
