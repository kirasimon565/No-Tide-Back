import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import '../../core/i18n/app_localizations.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'customize_screen.dart';
import '../../core/theme/app_typography.dart';
import '../../core/util/report.dart';
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../providers/interests_provider.dart';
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
              playerMessage: context.tr('profile.photo.error'),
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
              label: sheet.tr('profile.photo.take'),
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.camera);
              },
            ),
            _SheetRow(
              icon: Icons.photo_library_outlined,
              label: sheet.tr('profile.photo.gallery'),
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.gallery);
              },
            ),
            if (ProfilePhoto.exists(_profile.photoPath))
              _SheetRow(
                icon: Icons.delete_outline_rounded,
                label: sheet.tr('profile.photo.remove'),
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
      SnackBar(
        backgroundColor: Color(0xFF1C1C1E),
        duration: Duration(seconds: 2),
        content: Text(
          context.tr('profile.copied'),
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
        : context.tr('profile.field.name');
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
                                  switch (_gender) {
                                    PlayerGender.male =>
                                      context.tr('profile.pronouns.he'),
                                    PlayerGender.female =>
                                      context.tr('profile.pronouns.she'),
                                    PlayerGender.neutral =>
                                      context.tr('profile.pronouns.they'),
                                  },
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
                                    _accountLineText(uid, context.l10n),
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

                      // -------------------------------------------------- about
                      const _InterestsAbout(),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ identity
                      _FieldLabel(context.tr('profile.field.name_label')),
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
                            hint: context.tr('profile.field.name'),
                            accent: accent,
                          ),
                        ),
                      const SizedBox(height: 24),

                      _FieldLabel(context.tr('profile.pronouns.heading')),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _PronounPill(
                              label: context.tr('profile.pronouns.he'),
                              selected: _gender == PlayerGender.male,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.male),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _PronounPill(
                              label: context.tr('profile.pronouns.she'),
                              selected: _gender == PlayerGender.female,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.female),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _PronounPill(
                              label: context.tr('profile.pronouns.they'),
                              selected: _gender == PlayerGender.neutral,
                              accent: accent,
                              onTap: () => _pickGender(PlayerGender.neutral),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),

                      _FieldLabel(context.tr('profile.field.bio_label')),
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
                          hint: context.tr('profile.field.bio_hint'),
                          accent: accent,
                        ),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ customize
                      GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            settings: const RouteSettings(name: 'customize'),
                            builder: (BuildContext _) =>
                                const CustomizeScreen(),
                          ),
                        ),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(14),
                            border:
                                Border.all(color: const Color(0xFF2C2C2E)),
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.tune_rounded,
                                size: 22,
                                color: accent,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      context.tr('profile.customize.button'),
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFFFFFFF),
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      context.tr('profile.customize.subtitle'),
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 12,
                                        color: Color(0xFF8E8E93),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                size: 20,
                                color: Color(0xFF8E8E93),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------------------------ saved
                      _SectionHeader(context.tr('profile.exports.saved_title')),
                      const SizedBox(height: 4),
                      _SectionSubtitle(context.tr('profile.exports.saved_body')),
                      const SizedBox(height: 14),
                      if (_deviceExports.isEmpty)
                        SizedBox(
                          width: 190,
                          height: 64,
                          child: CustomPaint(
                            painter: const _DashedBorderPainter(),
                            child: Center(
                              child: Text(
                                context.tr('profile.exports.empty'),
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

}

/// `Account ID · ETN0-DRF3` — the first 8 characters of the signed-in
/// uids, grouped 4-4 and upper-cased. Dynamic: a different account
/// signing in changes it. Never hardcoded.
String _accountLineText(String uid, AppLocalizations l10n) {
  final String compact = uid.replaceAll(RegExp('[^A-Za-z0-9]'), '');
  final String id;
  if (compact.isEmpty) {
    id = '————';
  } else if (compact.length < 8) {
    id = compact.toUpperCase();
  } else {
    final String first8 = compact.substring(0, 8);
    id = '${first8.substring(0, 4)}-${first8.substring(4)}'.toUpperCase();
  }
  return l10n.tf('profile.account_id', <String, Object?>{'id': id});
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

/// Read-only "About" card under the profile header: the three interests
/// the crew sees, pulled from the same [interestsProvider] Customize writes
/// to — so an edit there is here the moment the player returns. Empty fields
/// are omitted entirely rather than shown blank; with nothing saved, the
/// card says so once, muted.
class _InterestsAbout extends ConsumerWidget {
  const _InterestsAbout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final InterestsState interests = ref.watch(interestsProvider);
    final List<(String, String)> rows = <(String, String)>[
      if (interests.movies.trim().isNotEmpty)
        (context.tr('profile.about.movies'), interests.movies.trim()),
      if (interests.music.trim().isNotEmpty)
        (context.tr('profile.about.music'), interests.music.trim()),
      if (interests.love.trim().isNotEmpty)
        (context.tr('profile.about.likes'), interests.love.trim()),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: rows.isEmpty
          ? Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(
                  context.tr('profile.about.empty'),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: Color(0xFF8E8E93),
                  ),
                ),
              ),
            )
          : Column(
              children: <Widget>[
                for (int i = 0; i < rows.length; i++) ...<Widget>[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFF2C2C2E),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: <Widget>[
                        Text(
                          rows[i].$1,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: Color(0xFF8E8E93),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            rows[i].$2,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 14,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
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
            decoration: avatarFrameDecoration(os: os, side: 84),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(os.radiusForSide(84)),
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
                    Text(
                  context.tr('profile.file_error'),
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
                    chooserTitle: context.tr('profile.share'),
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
                  child: Text(
                    context.tr('profile.share'),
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
