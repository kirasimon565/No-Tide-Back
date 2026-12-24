import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_typography.dart';
import '../../core/util/report.dart';
import '../../models/phone_os.dart' show HsvAccent;
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/device_share.dart';
import '../../services/local_store.dart';
import '../../services/profile_photo.dart';
import '../widgets/ntb_status_bar.dart';

/// The player's own profile — a full-screen modal (round 13), not a tab
/// and not a dossier page.
///
/// Opens from the Home floating avatar / Profile icon. Dark `#0F0F0F`
/// throughout (no teal, no dotted band), a thin white X top-right and
/// swipe-down to dismiss. Identity only: who you are and how your avatar
/// looks. Device behaviour (sound, playback, wallpaper, account) lives
/// in the Settings app; coins and the Multimedia Package live in Store.
///
/// Type rule for this screen: the handwriting font (Caveat) is kept for
/// the player's name only. Everything else is clean sans (Inter).
class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({super.key});

  @override
  ConsumerState<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  final ScrollController _scrollController = ScrollController();
  List<String> _deviceExports = const <String>[];
  late PlayerGender _gender;
  bool _busy = false;

  /// Bumped on every successful photo save so the avatar evicts the
  /// decoded file and shows the new picture at once.
  int _revision = 0;

  /// Text is written 400 ms after typing stops.
  Timer? _saveDebounce;

  Future<SharedPreferences>? _prefs;

  /// Swipe-down-to-dismiss bookkeeping: where the drag began and whether
  /// the sheet was already scrolled (a mid-sheet downward scroll must
  /// never pop the modal).
  double? _dragStartY;
  double _dragStartOffset = 0;

  @override
  void initState() {
    super.initState();
    final PlayerProfile profile = ref.read(gameStateProvider).profile;
    _nameController = TextEditingController(
      text: profile.playerName == 'Player' ? '' : profile.playerName,
    );
    _bioController = TextEditingController(text: profile.bio);
    _gender = profile.gender;
    unawaited(
      DeviceShare.deviceExportImages().then((List<String> paths) {
        if (mounted) setState(() => _deviceExports = paths);
      }),
    );
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _nameController.dispose();
    _bioController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  PlayerProfile get _profile => ref.read(gameStateProvider).profile;

  void _persist() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _flush);
  }

  Future<void> _flush() async {
    if (!mounted) return;
    // The name is locked once chosen (dialogue interpolates it), so a
    // locked profile only flushes the fields that are still editable.
    final bool nameOpen = !_profile.hasChosenName;
    final String name = _nameController.text.trim();
    await ref.read(gameStateProvider.notifier).updateProfileText(
          playerName: nameOpen && name.isNotEmpty ? name : null,
          gender: _gender,
          bio: _bioController.text.trim(),
          notes: '',
        );
  }

  /// Pronouns save instantly (spec §3): no debounce on a tap.
  void _pickGender(PlayerGender gender) {
    if (gender == _gender) return;
    setState(() => _gender = gender);
    _saveDebounce?.cancel();
    unawaited(_flush());
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String? path = await ProfilePhoto.pick(source: source);
      if (path == null) return; // backed out, not an error
      await ref
          .read(gameStateProvider.notifier)
          .saveProfile(_profile.copyWith(photoPath: path));
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF1C1C1E),
          content: Text(
            Report.fault(
              'PlayerProfileScreen.photo',
              error,
              playerMessage: 'That image could not be read. Try a different '
                  'photo.',
            ),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: Color(0xFF8E8E93),
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto() async {
    await ref
        .read(gameStateProvider.notifier)
        .saveProfile(_profile.copyWith(clearPhoto: true));
    if (mounted) setState(() => _revision++);
  }

  void _openPhotoSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 16),
            _SheetRow(
              icon: Icons.photo_camera_outlined,
              label: 'Take a photo',
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.camera);
              },
            ),
            _SheetRow(
              icon: Icons.photo_library_outlined,
              label: 'Choose from gallery',
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.gallery);
              },
            ),
            if (ProfilePhoto.exists(_profile.photoPath))
              _SheetRow(
                icon: Icons.delete_outline_rounded,
                label: 'Remove photo',
                color: const Color(0xFFFF3B30),
                onTap: () {
                  Navigator.of(sheet).pop();
                  _removePhoto();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Long-press the account line: copy the FULL uid, toast "Copied".
  Future<void> _copyUid(String uid) async {
    if (uid.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: uid));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF1C1C1E),
        duration: Duration(seconds: 2),
        content: Text(
          'Copied',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }

  /// Leaving the modal must not lose the debounce's pending write.
  void _close() {
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      unawaited(_flush());
    }
    unawaited(ref.read(hapticsServiceProvider).closeThud());
    Navigator.of(context).maybePop();
  }

  void _showExport(String path) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => _ExportPreviewPage(path: path),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Watch the state object so a save from elsewhere is reflected here.
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerProfile profile = game.profile;
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final Color accent = os.accentColor;
    final String displayName = profile.hasChosenName
        ? profile.playerName
        : 'Your name';
    final String uid = ref.watch(authUserProvider).value?.uid ??
        LocalStore.instance?.activeAccountUid ??
        '';

    return PopScope(
      // A hardware back press bypasses `_close`, so flush the pending
      // write as the route is popped.
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) return;
        if (_saveDebounce?.isActive ?? false) {
          _saveDebounce!.cancel();
          unawaited(_flush());
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F0F0F),
        body: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent e) {
            _dragStartY = e.position.dy;
            _dragStartOffset =
                _scrollController.hasClients ? _scrollController.offset : 0;
          },
          onPointerUp: (PointerUpEvent e) {
            final double? startY = _dragStartY;
            _dragStartY = null;
            if (startY != null &&
                e.position.dy - startY > 110 &&
                _dragStartOffset < 4) {
              _close();
            }
          },
          onPointerCancel: (PointerCancelEvent _) => _dragStartY = null,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                NtbStatusBar(game: game),
                // The close X: thin white, 24px, top-right (spec §0).
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    onPressed: _close,
                    icon: const Icon(
                      Icons.close,
                      size: 24,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(24, 2, 24, 32),
                    children: <Widget>[
                      // ------------------------------------------------ header
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          _ModalAvatar(
                            profile: profile,
                            os: os,
                            accent: accent,
                            revision: _revision,
                            onTap: _openPhotoSheet,
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                // The one handwriting voice on this screen.
                                Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTypography.script,
                                    fontSize: 24,
                                    color: Color(0xFFFFFFFF),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _gender.shortPronouns.replaceAll(' / ', '/'),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    color: Color(0xFF8E8E93),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                // The real account reference, dynamic from
                                // the signed-in uid (spec §2). Long-press
                                // copies the full uid.
                                GestureDetector(
                                  onLongPress: () => _copyUid(uid),
                                  child: Text(
                                    _accountLineText(uid),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'JetBrainsMono',
                                      fontSize: 12,
                                      color: Color(0xFF8E8E93),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // The single curved divider (trapezoid language).
                      const SizedBox(
                        height: 14,
                        child: CustomPaint(painter: _CurvedDividerPainter()),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ identity
                      const _FieldLabel('Name the crew calls you'),
                      const SizedBox(height: 14),
                      if (profile.hasChosenName)
                        Container(
                          height: 48,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF333333)),
                          ),
                          child: Text(
                            profile.playerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 16,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        )
                      else
                        TextField(
                          controller: _nameController,
                          onChanged: (_) => _persist(),
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 16,
                            color: Color(0xFFFFFFFF),
                          ),
                          cursorColor: accent,
                          decoration: _fieldDecoration(
                            hint: 'Your name',
                            accent: accent,
                          ),
                        ),
                      const SizedBox(height: 24),

                      const _FieldLabel('Pronouns'),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _PronounPill(
                              label: 'he/him',
                              selected: _gender == PlayerGender.male,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.male),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _PronounPill(
                              label: 'she/her',
                              selected: _gender == PlayerGender.female,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.female),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _PronounPill(
                              label: 'they/them',
                              selected: _gender == PlayerGender.neutral,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.neutral),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),

                      const _FieldLabel('One line about you'),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _bioController,
                        onChanged: (_) => _persist(),
                        minLines: 3,
                        maxLines: null,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          color: Color(0xFFFFFFFF),
                        ),
                        cursorColor: accent,
                        decoration: _fieldDecoration(
                          hint: 'Something true',
                          accent: accent,
                        ),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ colour
                      const _SectionHeader('Your colour'),
                      const SizedBox(height: 4),
                      const _SectionSubtitle(
                        'drives your bubbles, the home button and active '
                        'states. saved on this phone only.',
                      ),
                      const SizedBox(height: 14),
                      _AccentWheel(onAccent: _applyAccent),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ frame
                      const _SectionHeader('Portrait frame'),
                      const SizedBox(height: 4),
                      const _SectionSubtitle(
                        'the ring, the glow and the corners of your picture, '
                        'here and on the home screen.',
                      ),
                      const SizedBox(height: 14),
                      const _FrameControls(),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ saved
                      const _SectionHeader('Saved to Device'),
                      const SizedBox(height: 4),
                      const _SectionSubtitle(
                        'clues and note pages you exported from this phone.',
                      ),
                      const SizedBox(height: 14),
                      if (_deviceExports.isEmpty)
                        SizedBox(
                          width: 190,
                          height: 64,
                          child: CustomPaint(
                            painter: const _DashedBorderPainter(),
                            child: const Center(
                              child: Text(
                                'Nothing saved yet',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: Color(0xFF8E8E93),
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        SizedBox(
                          height: 64,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _deviceExports.length,
                            separatorBuilder:
                                (BuildContext context, int index) =>
                                    const SizedBox(width: 10),
                            itemBuilder: (BuildContext context, int index) {
                              final String path = _deviceExports[index];
                              return GestureDetector(
                                onTap: () => _showExport(path),
                                child: Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFF333333),
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.file(
                                      File(path),
                                      fit: BoxFit.cover,
                                      errorBuilder: (BuildContext context,
                                              Object error,
                                              StackTrace? stack) =>
                                          const ColoredBox(
                                        color: Color(0xFF1C1C1E),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Wheel/slider input (spec §4): repaint the whole OS through
  /// `phoneOsProvider.setAccent` and mirror the hex into prefs.
  void _applyAccent(HsvAccent next) {
    ref.read(phoneOsProvider.notifier).setAccent(next);
    _prefs ??= SharedPreferences.getInstance();
    unawaited(_prefs!.then((SharedPreferences prefs) {
      unawaited(prefs.setString(
        'accent_hex',
        next.toColor().toARGB32().toRadixString(16),
      ));
    }));
  }
}

/// `Account ID · ETN0-DRF3` — the first 8 characters of the signed-in
/// uids, grouped 4-4 and upper-cased. Dynamic: a different account
/// signing in changes it. Never hardcoded.
String _accountLineText(String uid) {
  final String compact = uid.replaceAll(RegExp('[^A-Za-z0-9]'), '');
  if (compact.isEmpty) return 'Account ID · ————';
  if (compact.length < 8) return 'Account ID · ${compact.toUpperCase()}';
  final String first8 = compact.substring(0, 8);
  return 'Account ID · '
      '${first8.substring(0, 4)}-${first8.substring(4)}'.toUpperCase();
}

InputDecoration _fieldDecoration({required String hint, required Color accent}) {
  final OutlineInputBorder border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: Color(0xFF333333)),
  );
  return InputDecoration(
    filled: true,
    fillColor: const Color(0xFF1C1C1E),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    hintText: hint,
    hintStyle: const TextStyle(
      fontFamily: 'Inter',
      fontSize: 16,
      color: Color(0xFF8E8E93),
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: border,
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Color(0xFFFFFFFF),
        ),
      );
}

class _SectionSubtitle extends StatelessWidget {
  const _SectionSubtitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: Color(0xFF6E6E73),
        ),
      );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          color: Color(0xFF8E8E93),
        ),
      );
}

class _PronounPill extends StatelessWidget {
  const _PronounPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accent : const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? accent : const Color(0xFF333333),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: selected ? const Color(0xFFFFFFFF) : const Color(0xFF8E8E93),
          ),
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = const Color(0xFFFFFFFF),
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color, size: 22),
      title: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          color: color,
        ),
      ),
      onTap: onTap,
    );
  }
}

/// The 84px header avatar: uploaded photo or the player's initial,
/// framed by the portrait-frame choices (inner ring, outer glow,
/// corners) and badged with the camera glyph in the accent colour.
class _ModalAvatar extends StatelessWidget {
  const _ModalAvatar({
    required this.profile,
    required this.os,
    required this.accent,
    required this.revision,
    required this.onTap,
  });

  final PlayerProfile profile;
  final PhoneOsState os;
  final Color accent;
  final int revision;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool hasPhoto = profile.photoPath != null &&
        profile.photoPath!.isNotEmpty &&
        File(profile.photoPath!).existsSync();
    final double radius = os.frameRadius;
    final bool circle = radius >= 999;
    final Color? inner =
        os.frameInner == null ? null : Color(os.frameInner!);
    final Color? glow = os.frameGlow == null ? null : Color(os.frameGlow!);
    final String initial = profile.playerName.isEmpty
        ? '?'
        : profile.playerName.substring(0, 1).toUpperCase();

    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: circle ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: circle ? null : BorderRadius.circular(radius),
              color: const Color(0xFF232B32),
              border: Border.all(
                color: inner ?? const Color(0xFF333333),
                width: inner == null ? 1 : 2,
              ),
              boxShadow: glow == null
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: glow.withValues(alpha: 0.8),
                        blurRadius: 12,
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(circle ? 999 : radius),
              child: hasPhoto
                  ? Image.file(
                      File(profile.photoPath!),
                      key: ValueKey('${profile.photoPath}-$revision'),
                      fit: BoxFit.cover,
                    )
                  : Center(
                      child: Text(
                        initial,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 34,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFFFFFF),
                        ),
                      ),
                    ),
            ),
          ),
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF1C1C1E),
                border: Border.all(color: const Color(0xFF333333)),
              ),
              child: Icon(
                Icons.photo_camera_outlined,
                size: 22,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The curved divider under the identity band: one 1px `#262626` arc
/// sagging across the width — the trapezoid language, quieter here.
class _CurvedDividerPainter extends CustomPainter {
  const _CurvedDividerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path()
      ..moveTo(0, 3)
      ..quadraticBezierTo(size.width / 2, size.height + 6, size.width, 3);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF262626)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_CurvedDividerPainter old) => false;
}

/// A dashed `#333333` rounded-rect outline (the empty Saved-to-Device box).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
          const Radius.circular(8),
        ),
      );
    final Paint stroke = Paint()
      ..color = const Color(0xFF333333)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double run = math.min(7.0, metric.length - distance);
        canvas.drawPath(metric.extractPath(distance, distance + run), stroke);
        distance += run + 5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => false;
}

// ------------------------------------------------------------ accent wheel

/// The HSV accent wheel (spec §4): hue around the ring, saturation out
/// from the centre, brightness on the slider to its right. Every change
/// calls [onAccent], which repaints the whole OS live.
class _AccentWheel extends ConsumerStatefulWidget {
  const _AccentWheel({required this.onAccent});

  final ValueChanged<HsvAccent> onAccent;

  @override
  ConsumerState<_AccentWheel> createState() => _AccentWheelState();
}

class _AccentWheelState extends ConsumerState<_AccentWheel> {
  int _lastApplyMicros = 0;

  void _apply(HsvAccent next) {
    final int now = DateTime.now().microsecondsSinceEpoch;
    if (now - _lastApplyMicros < 60000) return; // 60ms throttle while dragging
    _lastApplyMicros = now;
    widget.onAccent(next);
  }

  void _seekWheel(Offset local, Size size, HsvAccent current) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final Offset d = local - center;
    final double radius = math.min(size.width, size.height) / 2;
    if (radius <= 0) return;
    final double hue =
        (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
    final double saturation = (d.distance / radius).clamp(0.0, 1.0).toDouble();
    _apply(current.copyWith(hue: hue, saturation: saturation));
  }

  @override
  Widget build(BuildContext context) {
    final HsvAccent accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accent));
    final Color color = accent.toColor();
    final String hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
    const Size wheelSize = Size(170, 170);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent e) =>
              _seekWheel(e.localPosition, wheelSize, accent),
          onPointerMove: (PointerMoveEvent e) =>
              _seekWheel(e.localPosition, wheelSize, accent),
          child: CustomPaint(
            size: wheelSize,
            painter: _HsvWheelPainter(
              hue: accent.hue,
              saturation: accent.saturation,
              value: accent.value,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  // 180px where the phone allows it; narrower phones give
                  // the slider whatever the wheel leaves them.
                  final double w = math.min(180.0, constraints.maxWidth);
                  void seek(Offset local) {
                    _apply(accent.copyWith(
                      value: (local.dx / w).clamp(0.02, 1.0).toDouble(),
                    ));
                  }

                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (PointerDownEvent e) => seek(e.localPosition),
                    onPointerMove: (PointerMoveEvent e) => seek(e.localPosition),
                    child: SizedBox(
                      width: w,
                      height: 28,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 9,
                            child: Container(
                              height: 10,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: <Color>[
                                    HSVColor.fromAHSV(
                                        1, accent.hue, accent.saturation, 0)
                                        .toColor(),
                                    HSVColor.fromAHSV(
                                        1, accent.hue, accent.saturation, 1)
                                        .toColor(),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                          Positioned(
                            left: (accent.value * w - 9).clamp(0.0, w - 18).toDouble(),
                            top: 5,
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: const Color(0xFF333333)),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hex,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 14,
                  color: Color(0xFF8E8E93),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HsvWheelPainter extends CustomPainter {
  const _HsvWheelPainter({
    required this.hue,
    required this.saturation,
    required this.value,
  });

  final double hue;
  final double saturation;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = math.min(size.width, size.height) / 2 - 4;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    // Hue ring segments (angle matches the drag mapping: atan2 in canvas
    // coordinates, so hue climbs clockwise).
    for (int step = 0; step < 120; step++) {
      final double startDeg = step * 3.0;
      final Color c = HSVColor.fromAHSV(1, startDeg, 1, value).toColor();
      canvas.drawArc(
        rect,
        startDeg * math.pi / 180,
        3.4 * math.pi / 180,
        false,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.42
          ..strokeCap = StrokeCap.butt,
      );
    }
    // Thumb: angle = hue, distance = saturation.
    final double rad = hue * math.pi / 180;
    final Offset thumb = center +
        Offset(math.cos(rad), math.sin(rad)) * radius * 0.79 * saturation;
    final Color current =
        HSVColor.fromAHSV(1, hue, saturation, value).toColor();
    canvas.drawCircle(
      thumb,
      11,
      Paint()
        ..color = current
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      thumb,
      11,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawCircle(center, 2.5, Paint()..color = Colors.white24);
  }

  @override
  bool shouldRepaint(_HsvWheelPainter old) =>
      old.hue != hue || old.saturation != saturation || old.value != value;
}

// ---------------------------------------------------------- portrait frame

/// Portrait-frame controls (spec §5): inner ring and outer glow swatches
/// (none, white, red, yellow, teal, purple) plus corner shape text
/// options. Values persist on [phoneOsProvider] and apply to the modal
/// avatar and the Home floating disc alike.
class _FrameControls extends ConsumerWidget {
  const _FrameControls();

  static const List<int> _presets = <int>[
    0xFFFFFFFF, // white
    0xFFFF3B30, // red
    0xFFFFCC00, // yellow
    0xFF2EC4B6, // teal
    0xFF8B7CF6, // purple
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final Color accent = os.accentColor;
    final PhoneOsNotifier notifier = ref.read(phoneOsProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _FieldLabel('Inner ring'),
        const SizedBox(height: 14),
        _SwatchRow(
          selected: os.frameInner,
          onPick: notifier.setFrameInner,
        ),
        const SizedBox(height: 16),
        const _FieldLabel('Outer glow'),
        const SizedBox(height: 14),
        _SwatchRow(
          selected: os.frameGlow,
          onPick: notifier.setFrameGlow,
        ),
        const SizedBox(height: 16),
        const _FieldLabel('Corners'),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            for (final ({String label, String value}) option
                in const <({String label, String value})>[
              (label: 'Circle', value: 'circle'),
              (label: 'Soft', value: 'soft'),
              (label: 'Squared', value: 'squared'),
            ]) ...<Widget>[
              GestureDetector(
                onTap: () => notifier.setFrameCorners(option.value),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    option.label,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: os.frameCorners == option.value
                          ? const Color(0xFFFFFFFF)
                          : const Color(0xFF8E8E93),
                      decoration: os.frameCorners == option.value
                          ? TextDecoration.underline
                          : TextDecoration.none,
                      decorationColor: accent,
                      decorationThickness: 2,
                    ),
                  ),
                ),
              ),
              if (option.value != 'squared') const SizedBox(width: 18),
            ],
          ],
        ),
      ],
    );
  }
}

class _SwatchRow extends StatelessWidget {
  const _SwatchRow({required this.selected, required this.onPick});

  /// ARGB of the selected swatch; null = "none" selected.
  final int? selected;
  final ValueChanged<int?> onPick;

  @override
  Widget build(BuildContext context) {
    Widget swatch(int? value) {
      final bool isSelected = value == selected;
      return GestureDetector(
        onTap: () => onPick(value),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: value == null ? const Color(0xFF1C1C1E) : Color(value),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFFFFFFF)
                  : const Color(0xFF333333),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: isSelected
              ? Icon(
                  Icons.check,
                  size: 14,
                  color: value == 0xFFFFFFFF
                      ? const Color(0xFF1C1C1E)
                      : const Color(0xFFFFFFFF),
                )
              : value == null
                  ? const Icon(
                      Icons.block_rounded,
                      size: 13,
                      color: Color(0xFF8E8E93),
                    )
                  : null,
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: <Widget>[
        swatch(null),
        for (final int v in _FrameControls._presets) swatch(v),
      ],
    );
  }
}

/// Full-screen preview of a "Saved to Device" export, with the native
/// share sheet one tap away (spec §6).
class _ExportPreviewPage extends ConsumerWidget {
  const _ExportPreviewPage({required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    final String mime = path.toLowerCase().endsWith('.png')
        ? 'image/png'
        : 'image/jpeg';
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Center(
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                errorBuilder: (BuildContext context, Object error,
                        StackTrace? stack) =>
                    const Text(
                  'that file could not be opened',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: Color(0xFF8E8E93),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(
                  Icons.close,
                  size: 24,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 32,
              child: Center(
                child: ElevatedButton(
                  onPressed: () => DeviceShare.shareFile(
                    path,
                    mimeType: mime,
                    chooserTitle: 'Share',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: const Color(0xFFFFFFFF),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  child: const Text(
                    'Share',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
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
