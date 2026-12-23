import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/player_note.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../../services/device_share.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/phone_dock.dart';
import '../widgets/store_modal_sheet.dart';

/// The Notes app (spec §6): a premium dark notes surface. Flat `#2C2C2E`
/// cards in a two-column masonry-style grid, colour tag on the left edge,
/// long-press to pin / recolour / delete, FAB to create, and an editor that
/// auto-saves on every keystroke and exports to the real device.
class NotesScreen extends ConsumerWidget {
  const NotesScreen({super.key});

  static Color tagColor(NoteTag tag) => switch (tag) {
        NoteTag.grey => const Color(0xFF8E8E93),
        NoteTag.red => const Color(0xFFE5484D),
        NoteTag.blue => const Color(0xFF4D7CFE),
        NoteTag.yellow => const Color(0xFFE8B93E),
      };

  static String stamp(DateTime at) {
    const List<String> months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final String h = at.hour.toString().padLeft(2, '0');
    final String m = at.minute.toString().padLeft(2, '0');
    return '${at.day} ${months[at.month - 1]} · $h:$m';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final List<PlayerNote> notes = ref.watch(phoneOsProvider.notifier).sortedNotes;
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerEconomyState economy = ref.watch(economyProvider);

    Future<void> openEditor(PlayerNote note) async {
      // Fire-and-forget: navigation never waits on a platform channel.
      unawaited(ref.read(hapticsServiceProvider).openTap());
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: 'notesEditor', arguments: note.id),
          builder: (BuildContext _) => NoteEditorScreen(noteId: note.id),
        ),
      );
    }

    // True masonry (spec §6A): two columns, cards at intrinsic height,
    // dealt alternately. Notes are few enough that building them all in a
    // scroll view costs less than a lazy staggered grid would save.
    Widget masonryColumn(int start) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = start; i < notes.length; i += 2) ...<Widget>[
            _NoteCard(
              note: notes[i],
              onTap: () => openEditor(notes[i]),
              onLongPress: () => _showCardMenu(context, ref, notes[i]),
            ),
            if (i + 2 < notes.length) const SizedBox(height: 12),
          ],
        ],
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0D0F12),
      body: EdgeSwipeBack(child: Stack(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                NtbStatusBar(
                  game: game,
                  coins: economy.coins,
                  onStore: () => showStoreModalSheet(context),
                  onClose: () {
                    unawaited(ref.read(hapticsServiceProvider).closeThud());
                    Navigator.of(context).maybePop();
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      const Text(
                        'Notes',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        notes.isEmpty
                            ? ''
                            : notes.length == 1
                                ? '1 note'
                                : '${notes.length} notes',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: notes.isEmpty
                      ? const _EmptyNotes()
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 110),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(child: masonryColumn(0)),
                              const SizedBox(width: 12),
                              Expanded(child: masonryColumn(1)),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 18,
            bottom: 92,
            child: GestureDetector(
              onTap: () {
                final PlayerNote note =
                    ref.read(phoneOsProvider.notifier).createNote();
                openEditor(note);
              },
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: os.accentColor,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: os.accentColor.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded, size: 30, color: Colors.white),
              ),
            ),
          ),
        ],
      )),
      bottomNavigationBar: PhoneDock(
        accent: os.accentColor,
        onHome: () => Navigator.of(context).maybePop(),
        onBack: () => Navigator.of(context).maybePop(),
      ),
    );
  }

  void _showCardMenu(BuildContext context, WidgetRef ref, PlayerNote note) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(14),
          topRight: Radius.circular(14),
        ),
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _MenuRow(
              icon: note.pinned ? Icons.push_pin : Icons.push_pin_outlined,
              label: note.pinned ? 'Unpin' : 'Pin to Top',
              onTap: () {
                ref.read(phoneOsProvider.notifier).saveNote(
                      note.copyWith(pinned: !note.pinned, updatedAt: DateTime.now()),
                    );
                Navigator.of(sheet).pop();
              },
            ),
            _MenuRow(
              icon: Icons.palette_outlined,
              label: 'Change Color',
              onTap: () async {
                Navigator.of(sheet).pop();
                await _showColorPicker(context, ref, note);
              },
            ),
            _MenuRow(
              icon: Icons.delete_outline_rounded,
              label: 'Delete',
              danger: true,
              onTap: () {
                ref.read(phoneOsProvider.notifier).deleteNote(note.id);
                Navigator.of(sheet).pop();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static Future<void> _showColorPicker(
    BuildContext context,
    WidgetRef ref,
    PlayerNote note,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (BuildContext sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('Colour tag',
                  style: TextStyle(
                      fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  for (final NoteTag tag in NoteTag.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: GestureDetector(
                        onTap: () {
                          ref.read(phoneOsProvider.notifier).saveNote(
                                note.copyWith(tag: tag, updatedAt: DateTime.now()),
                              );
                          Navigator.of(sheet).pop();
                        },
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: tagColor(tag).withValues(alpha: 0.25),
                            border: Border.all(
                              color: tagColor(tag),
                              width: note.tag == tag ? 2.4 : 1.2,
                            ),
                          ),
                          child: Icon(
                            note.tag == tag ? Icons.check_rounded : null,
                            size: 18,
                            color: tagColor(tag),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.onTap,
    required this.onLongPress,
  });

  final PlayerNote note;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final String title = note.title.trim().isEmpty ? 'Untitled' : note.title.trim();
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.noteCard,
          borderRadius: BorderRadius.circular(10),
          border: Border(
            left: BorderSide(color: NotesScreen.tagColor(note.tag), width: 3),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (note.pinned)
                  const Icon(Icons.push_pin_rounded, size: 14, color: Color(0xFF8E8E93)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              note.preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                height: 1.4,
                color: Color(0xFFAEAEB2),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                NotesScreen.stamp(note.updatedAt),
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 12,
                  color: Color(0xFF636366),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyNotes extends StatelessWidget {
  const _EmptyNotes();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.note_alt_outlined, size: 44, color: Color(0xFF48484A)),
            const SizedBox(height: 14),
            const Text(
              'No notes yet',
              style: TextStyle(
                  fontFamily: 'Inter', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap + and start writing. Names, times, who you do not believe — '
              'it saves as you type, on this phone only.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(color: const Color(0xFF8E8E93)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color color = danger ? const Color(0xFFE5484D) : Colors.white;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 14),
            Text(label,
                style: TextStyle(fontFamily: 'Inter', fontSize: 16, color: color)),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- editor

/// The note editor (spec §6B/§6C): title + auto-expanding body, bespoke
/// toolbar (bold / italic / strikethrough / checklist as selection wrapping),
/// a faint mechanical key click per keystroke, checklist haptics, and
/// instant auto-save into [PhoneOsNotifier].
class NoteEditorScreen extends ConsumerStatefulWidget {
  const NoteEditorScreen({required this.noteId, super.key});

  final String noteId;

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  final GlobalKey _exportBoundary = GlobalKey();
  NoteTag _tag = NoteTag.grey;
  DateTime _updatedAt = DateTime.now();
  int _lastClickMicros = 0;

  PlayerNote? get _note {
    for (final PlayerNote n in ref.read(phoneOsProvider).notes) {
      if (n.id == widget.noteId) return n;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final PlayerNote? note = _note;
    _title = TextEditingController(text: note?.title ?? '');
    _body = TextEditingController(text: note?.body ?? '');
    _tag = note?.tag ?? NoteTag.grey;
    _updatedAt = note?.updatedAt ?? DateTime.now();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final DateTime now = DateTime.now();
    _updatedAt = now;
    ref.read(phoneOsProvider.notifier).saveNote(
          PlayerNote(
            id: widget.noteId,
            title: _title.text,
            body: _body.text,
            tag: _tag,
            pinned: _note?.pinned ?? false,
            createdAt: _note?.createdAt ?? now,
            updatedAt: now,
          ),
        );
  }

  void _onTyped() {
    // Faint crisp key click, throttled so fast typing does not layer a pool
    // of players (spec §6B). Respects the SFX switch inside AudioService.
    final int now = DateTime.now().microsecondsSinceEpoch;
    if (now - _lastClickMicros > 70000) {
      _lastClickMicros = now;
      if (AudioService.canUsePlatform) {
        unawaited(ref.read(audioServiceProvider).keyClick());
      }
    }
    setState(() {});
    _save();
  }

  void _wrap(String marker) {
    final TextEditingValue value = _body.value;
    final ({String text, int cursor}) result = PlayerNote.wrapSelection(
      value.text,
      value.selection.start < 0 ? value.text.length : value.selection.start,
      value.selection.end < 0 ? value.text.length : value.selection.end,
      marker,
    );
    _body.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursor),
    );
    _onTyped();
  }

  void _insertChecklist() {
    final TextEditingValue value = _body.value;
    final int at = value.selection.start < 0 ? value.text.length : value.selection.start;
    final String insertion = '${at == 0 || value.text.startsWith('\n', at - 1) ? '' : '\n'}- [ ] ';
    final String next = value.text.replaceRange(at, at, insertion);
    _body.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + insertion.length),
    );
    _onTyped();
  }

  void _toggleCheck(int lineIndex) {
    unawaited(ref.read(hapticsServiceProvider).checkClick());
    final List<String> lines = _body.text.split('\n');
    _body.text = NoteCheckItem.toggleIn(lines, lineIndex).join('\n');
    _onTyped();
  }

  Future<void> _exportText() async {
    final PlayerNote? note = _note;
    if (note == null) return;
    _save();
    final PlayerNote current = _note ?? note;
    final bool ok = await DeviceShare.shareTextFile(
      '${_safeName(current)} .txt'.replaceAll(' ', ''),
      current.toExportText(),
    );
    if (!mounted) return;
    if (!ok) {
      await DeviceShare.copyTextFallback(current.toExportText());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('no share sheet here — note copied instead')),
        );
      }
    }
  }

  Future<void> _exportPng() async {
    _save();
    final PlayerNote? note = _note;
    if (note == null) return;
    final OverlayState? overlay = Overlay.of(context);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (BuildContext context) => Positioned.fill(
        child: IgnorePointer(
          child: Center(
            child: RepaintBoundary(
              key: _exportBoundary,
              child: _ExportCard(note: note),
            ),
          ),
        ),
      ),
    );
    if (overlay == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('the card could not be rendered')),
        );
      }
      return;
    }
    overlay.insert(entry);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final Uint8List? bytes = await DeviceShare.captureBoundary(_exportBoundary);
    entry.remove();
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('the card could not be rendered')),
      );
      return;
    }
    final bool ok = await DeviceShare.shareBytes(
      '${_safeName(note)}.png',
      bytes,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('saved on this phone — no share sheet here')),
      );
    }
  }

  String _safeName(PlayerNote note) {
    final String base = note.title.trim().isEmpty
        ? 'note_${note.id}'
        : note.title.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    return base.isEmpty ? 'note' : base;
  }

  Future<void> _showMenu() async {
    final PlayerNote? note = _note;
    if (note == null) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _MenuRow(
              icon: Icons.ios_share_rounded,
              label: 'Export to Device (.txt)',
              onTap: () {
                Navigator.of(sheet).pop();
                _exportText();
              },
            ),
            _MenuRow(
              icon: Icons.image_outlined,
              label: 'Export to Device (.png)',
              onTap: () {
                Navigator.of(sheet).pop();
                _exportPng();
              },
            ),
            _MenuRow(
              icon: Icons.palette_outlined,
              label: 'Change Color',
              onTap: () async {
                Navigator.of(sheet).pop();
                await NotesScreen._showColorPicker(context, ref, note);
                final PlayerNote? fresh = _note;
                if (fresh != null && mounted) setState(() => _tag = fresh.tag);
              },
            ),
            _MenuRow(
              icon: Icons.delete_outline_rounded,
              label: 'Delete Note',
              danger: true,
              onTap: () {
                ref.read(phoneOsProvider.notifier).deleteNote(widget.noteId);
                Navigator.of(sheet).pop();
                Navigator.of(context).pop();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    final List<String> lines = _body.text.split('\n');
    final List<({int lineIndex, NoteCheckItem item})> checks =
        <({int lineIndex, NoteCheckItem item})>[
      for (int i = 0; i < lines.length; i++)
        if (NoteCheckItem.parseLine(lines[i]) != null)
          (lineIndex: i, item: NoteCheckItem.parseLine(lines[i])!),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF0D0F12),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 10, 0),
              child: Row(
                children: <Widget>[
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded,
                        size: 18, color: Colors.white),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  Text(
                    'saved ${NotesScreen.stamp(_updatedAt)}',
                    style: const TextStyle(
                        fontFamily: 'JetBrainsMono', fontSize: 11, color: Color(0xFF636366)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_horiz_rounded,
                        size: 24, color: Colors.white),
                    onPressed: _showMenu,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
                children: <Widget>[
                  TextField(
                    controller: _title,
                    onChanged: (_) => _onTyped(),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                    cursorColor: accent,
                    decoration: const InputDecoration(
                      hintText: 'Title',
                      hintStyle: TextStyle(color: Color(0xFF48484A)),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      for (final NoteTag tag in NoteTag.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: GestureDetector(
                            onTap: () {
                              setState(() => _tag = tag);
                              _save();
                            },
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: NotesScreen.tagColor(tag)
                                    .withValues(alpha: _tag == tag ? 0.9 : 0.3),
                                border: Border.all(
                                  color: NotesScreen.tagColor(tag),
                                  width: _tag == tag ? 2 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _body,
                    onChanged: (_) => _onTyped(),
                    keyboardType: TextInputType.multiline,
                    maxLines: null,
                    minLines: 10,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      height: 1.5,
                      color: Color(0xFFE5E5E5),
                    ),
                    cursorColor: accent,
                    decoration: const InputDecoration(
                      hintText: 'Start writing…',
                      hintStyle: TextStyle(color: Color(0xFF48484A)),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (checks.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    const Divider(color: Color(0xFF2C2C2E), height: 1),
                    const SizedBox(height: 12),
                    for (final ({int lineIndex, NoteCheckItem item}) entry in checks)
                      GestureDetector(
                        onTap: () => _toggleCheck(entry.lineIndex),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                entry.item.done
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 22,
                                color: entry.item.done
                                    ? accent
                                    : const Color(0xFF8E8E93),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  entry.item.text,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 16,
                                    color: entry.item.done
                                        ? const Color(0xFF636366)
                                        : const Color(0xFFE5E5E5),
                                    decoration: entry.item.done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: Color(0xFF1C1C1E),
                border: Border(top: BorderSide(color: Color(0xFF2C2C2E), width: 0.8)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SafeArea(
                top: false,
                child: Row(
                  children: <Widget>[
                    _ToolButton(
                      label: 'B',
                      style: const TextStyle(
                          fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 18),
                      onTap: () => _wrap('**'),
                    ),
                    _ToolButton(
                      label: 'I',
                      style: const TextStyle(
                          fontFamily: 'Inter', fontStyle: FontStyle.italic, fontSize: 18),
                      onTap: () => _wrap('*'),
                    ),
                    _ToolButton(
                      label: 'S',
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 18,
                          decoration: TextDecoration.lineThrough),
                      onTap: () => _wrap('~~'),
                    ),
                    _ToolButton(
                      label: '☑',
                      style: const TextStyle(fontSize: 19),
                      onTap: _insertChecklist,
                    ),
                    const Spacer(),
                    Text(
                      _tag.name.toUpperCase(),
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 10,
                        letterSpacing: 1.6,
                        color: NotesScreen.tagColor(_tag),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.label, required this.style, required this.onTap});

  final String label;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 44,
        height: 40,
        alignment: Alignment.center,
        child: Text(label, style: style.copyWith(color: Colors.white)),
      ),
    );
  }
}

/// The card rendered for a `.png` export: the note as a designed artefact.
class _ExportCard extends StatelessWidget {
  const _ExportCard({required this.note});

  final PlayerNote note;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 340,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(color: NotesScreen.tagColor(note.tag), width: 4),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            note.title.trim().isEmpty ? 'Untitled' : note.title.trim(),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            NotesScreen.stamp(note.updatedAt),
            style: const TextStyle(
                fontFamily: 'JetBrainsMono', fontSize: 11, color: Color(0xFF636366)),
          ),
          const SizedBox(height: 12),
          Text(
            PlayerNote.stripMarkers(note.body),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              height: 1.5,
              color: Color(0xFFE5E5E5),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'NO TIDE BACK · exported from the phone',
            style: TextStyle(
                fontFamily: 'JetBrainsMono', fontSize: 9, letterSpacing: 1.8, color: Color(0xFF48484A)),
          ),
        ],
      ),
    );
  }
}
