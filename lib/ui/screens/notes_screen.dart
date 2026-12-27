import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/player_note.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../../services/audio_service.dart';
import '../../services/device_share.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/gesture_bar.dart';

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

  /// Phase 5: formatted in the active locale (`Dec 25 · 5:57 PM` /
  /// `25. Dez · 17:57` / `25 déc. · 17:57`) via
  /// [AppLocalizations.formatDateTimeFor] — never a hardcoded
  /// month table again.
  static String stamp(DateTime at, Locale locale) =>
      AppLocalizations.formatDateTimeFor(locale, at);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PhoneOsState os = ref.watch(phoneOsProvider);
    final List<PlayerNote> notes = ref.watch(phoneOsProvider.notifier).sortedNotes;
    final GameScreenState game = ref.watch(gameStateProvider);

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
                  game: game),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        context.tr('notes.title'),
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
                            : context.l10n.tf(
                                // French counts 0 as singular as well as 1.
                                (notes.length == 1 ||
                                        (notes.length == 0 &&
                                            context.l10n.locale
                                                    .languageCode ==
                                                'fr'))
                                    ? 'notes.count_one'
                                    : 'notes.count_many',
                                <String, Object?>{'count': notes.length},
                              ),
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
          // The native gesture bar's pill (spec §1, revised) replaces
          // the old frosted dock: tap = Home. Notes already answers
          // left-edge back with EdgeSwipeBack, so the strip stays off.
          Positioned.fill(
            child: GestureBar(
              edgeBack: false,
              onHome: () => Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst),
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      )),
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
              label: note.pinned
                  ? context.tr('notes.action.unpin')
                  : context.tr('notes.action.pin'),
              onTap: () {
                ref.read(phoneOsProvider.notifier).saveNote(
                      note.copyWith(pinned: !note.pinned, updatedAt: DateTime.now()),
                    );
                Navigator.of(sheet).pop();
              },
            ),
            _MenuRow(
              icon: Icons.palette_outlined,
              label: context.tr('notes.action.color'),
              onTap: () async {
                Navigator.of(sheet).pop();
                await _showColorPicker(context, ref, note);
              },
            ),
            _MenuRow(
              icon: Icons.delete_outline_rounded,
              label: context.tr('notes.action.delete_short'),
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
              Text(context.tr('notes.tag.label'),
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
                NotesScreen.stamp(note.updatedAt, Localizations.localeOf(context)),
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
            Text(
              context.tr('notes.empty_title'),
              style: const TextStyle(
                  fontFamily: 'Inter', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const SizedBox(height: 6),
            Text(
              context.tr('notes.empty_body'),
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
  final FocusNode _bodyFocus = FocusNode();
  bool _bodyFocused = false;
  int _saveCount = 0;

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
    // Selection-only changes (cursor moves) never reach onChanged, but
    // the toolbar's active-format highlight follows the caret.
    _body.addListener(_refreshToolbar);
    _bodyFocus.addListener(() {
      if (!mounted) return;
      setState(() => _bodyFocused = _bodyFocus.hasFocus);
    });
  }

  void _refreshToolbar() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _body.removeListener(_refreshToolbar);
    _bodyFocus.dispose();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final DateTime now = DateTime.now();
    _updatedAt = now;
    _saveCount++;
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

  /// Whether the current selection (or caret) sits inside [marker]
  /// spans, so the toolbar can light the active format in the tag
  /// colour. Italic is the single-marker case: **bold** must not
  /// light it.
  bool _formatActive(String marker) {
    final TextEditingValue value = _body.value;
    final TextSelection sel = value.selection;
    if (!sel.isValid) return false;
    if (sel.isCollapsed) {
      final String before = value.text.substring(0, sel.start);
      final String after = value.text.substring(sel.start);
      if (marker == '*') return after.startsWith('*') && !after.startsWith('**');
      return before.endsWith(marker) && after.contains(marker);
    }
    final int lo =
        (sel.start < sel.end ? sel.start : sel.end).clamp(0, value.text.length);
    final int hi =
        (sel.start < sel.end ? sel.end : sel.start).clamp(0, value.text.length);
    final String selected = value.text.substring(lo, hi);
    if (marker == '*') {
      return selected.length > 2 &&
          selected.startsWith('*') &&
          !selected.startsWith('**') &&
          selected.endsWith('*') &&
          !selected.endsWith('**');
    }
    return selected.length > marker.length * 2 &&
        selected.startsWith(marker) &&
        selected.endsWith(marker);
  }

  bool _caretOnChecklistLine(List<String> lines) {
    final TextSelection sel = _body.selection;
    if (!sel.isValid || lines.isEmpty) return false;
    int offset = sel.start;
    int lineIndex = lines.length - 1;
    for (int i = 0; i < lines.length; i++) {
      if (offset <= lines[i].length) {
        lineIndex = i;
        break;
      }
      offset -= lines[i].length + 1;
    }
    return NoteCheckItem.parseLine(lines[lineIndex]) != null;
  }

  Future<void> _exportText() async {
    final PlayerNote? note = _note;
    if (note == null) return;
    _save();
    final PlayerNote current = _note ?? note;
    final String exportText = current.toExportText(
      untitledHeading: context.tr('notes.untitled_note'),
    );
    final bool ok = await DeviceShare.shareTextFile(
      '${_safeName(current)} .txt'.replaceAll(' ', ''),
      exportText,
      chooserTitle: context.tr('share.export_device'),
    );
    if (!mounted) return;
    if (!ok) {
      await DeviceShare.copyTextFallback(exportText);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('notes.copied_snackbar'))),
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
          SnackBar(content: Text(context.tr('notes.export.card_error'))),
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
        SnackBar(content: Text(context.tr('notes.export.card_error'))),
      );
      return;
    }
    final bool ok = await DeviceShare.shareBytes(
      '${_safeName(note)}.png',
      bytes,
      chooserTitle: context.tr('share.export_device'),
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('notes.saved_snackbar'))),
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
              label: context.tr('notes.action.export_txt'),
              onTap: () {
                Navigator.of(sheet).pop();
                _exportText();
              },
            ),
            _MenuRow(
              icon: Icons.image_outlined,
              label: context.tr('notes.action.export_png'),
              onTap: () {
                Navigator.of(sheet).pop();
                _exportPng();
              },
            ),
            _MenuRow(
              icon: Icons.palette_outlined,
              label: context.tr('notes.action.color'),
              onTap: () async {
                Navigator.of(sheet).pop();
                await NotesScreen._showColorPicker(context, ref, note);
                final PlayerNote? fresh = _note;
                if (fresh != null && mounted) setState(() => _tag = fresh.tag);
              },
            ),
            _MenuRow(
              icon: Icons.delete_outline_rounded,
              label: context.tr('notes.action.delete'),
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
    final Color accent = ref.watch(
        phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    final List<String> lines = _body.text.split('\n');
    final List<({int lineIndex, NoteCheckItem item})> checks =
        <({int lineIndex, NoteCheckItem item})>[
      for (int i = 0; i < lines.length; i++)
        if (NoteCheckItem.parseLine(lines[i]) != null)
          (lineIndex: i, item: NoteCheckItem.parseLine(lines[i])!),
    ];
    final Color tagTint = NotesScreen.tagColor(_tag);
    // The hairline under the title carries the tag colour; the
    // default grey tag leaves it at the plain separator tone.
    final Color separatorColor =
        _tag == NoteTag.grey ? const Color(0xFF2C2C2E) : tagTint;
    final bool onChecklist = _caretOnChecklistLine(lines);

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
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
                  // Autosave stamp: recomposed on every keystroke's
                  // save, with a brief brighten so the save reads as
                  // happening instead of merely having happened.
                  Flexible(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey<int>(_saveCount),
                      tween: Tween<double>(begin: 1, end: 0),
                      duration: const Duration(milliseconds: 350),
                      builder: (BuildContext context, double pulse,
                          Widget? child) {
                        return Text(
                          '${context.tr('notes.saved')} ${NotesScreen.stamp(_updatedAt, Localizations.localeOf(context))}',
                          // Ellipsise rather than overflow if wide font
                          // metrics (or a long locale stamp) squeeze the
                          // header Row at narrow widths.
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'JetBrainsMono',
                            fontSize: 12,
                            color: Color.lerp(
                                const Color(0xFF8E8E93), Colors.white, pulse),
                          ),
                        );
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_horiz_rounded,
                        size: 24, color: Colors.white),
                    onPressed: _showMenu,
                  ),
                ],
              ),
            ),
            // One continuous text surface: title, hairline, tags and
            // body all sit directly on the page colour. No fills, no
            // boxes — the hairline does the separating.
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: _title,
                      onChanged: (_) => _onTyped(),
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                      cursorColor: accent,
                      decoration: InputDecoration(
                        filled: false,
                        hintText: context.tr('notes.title.hint'),
                        hintStyle:
                            const TextStyle(color: Color(0xFF6E6E73)),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(height: 1, color: separatorColor),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Text(
                          context.tr('notes.tag.heading'),
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.4,
                            color: Color(0xFF8E8E93),
                          ),
                        ),
                        const SizedBox(width: 12),
                        for (int i = 0; i < NoteTag.values.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 2),
                          GestureDetector(
                            key: ValueKey<String>(
                                'note-tag-${NoteTag.values[i].name}'),
                            onTap: () {
                              setState(() => _tag = NoteTag.values[i]);
                              _save();
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: NotesScreen.tagColor(
                                          NoteTag.values[i])
                                      .withValues(
                                          alpha:
                                              _tag == NoteTag.values[i]
                                                  ? 1
                                                  : 0.6),
                                  border: Border.all(
                                    color: _tag == NoteTag.values[i]
                                        ? Colors.white
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: _tag == NoteTag.values[i]
                                    ? Icon(
                                        Icons.check,
                                        size: 11,
                                        color: NoteTag.values[i] ==
                                                NoteTag.yellow
                                            ? const Color(0xFF1C1C1E)
                                            : Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    Expanded(
                      child: TextField(
                        controller: _body,
                        focusNode: _bodyFocus,
                        onChanged: (_) => _onTyped(),
                        keyboardType: TextInputType.multiline,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          height: 1.45,
                          color: Colors.white,
                        ),
                        cursorColor: accent,
                        decoration: InputDecoration(
                          filled: false,
                          hintText:
                              _bodyFocused ? null : context.tr('notes.placeholder'),
                          hintStyle:
                              const TextStyle(color: Color(0xFF6E6E73)),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (checks.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Container(
                          height: 1, color: const Color(0xFF2C2C2E)),
                      for (final ({int lineIndex, NoteCheckItem item}) entry
                          in checks)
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
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: Color(0xFF0F0F0F),
                border: Border(
                    top: BorderSide(color: Color(0xFF2C2C2E), width: 1)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 6, 24, 6),
              child: SafeArea(
                top: false,
                child: Row(
                  children: <Widget>[
                    _ToolButton(
                      label: 'B',
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w800,
                          fontSize: 18),
                      active: _formatActive('**'),
                      activeColor: tagTint,
                      onTap: () => _wrap('**'),
                    ),
                    const Spacer(),
                    _ToolButton(
                      label: 'I',
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontStyle: FontStyle.italic,
                          fontSize: 18),
                      active: _formatActive('*'),
                      activeColor: tagTint,
                      onTap: () => _wrap('*'),
                    ),
                    const Spacer(),
                    _ToolButton(
                      label: 'S',
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 18,
                          decoration: TextDecoration.lineThrough),
                      active: _formatActive('~~'),
                      activeColor: tagTint,
                      onTap: () => _wrap('~~'),
                    ),
                    const Spacer(),
                    _ToolButton(
                      icon: Icons.check_box_outline_blank_rounded,
                      active: onChecklist,
                      activeColor: tagTint,
                      onTap: _insertChecklist,
                    ),
                    const Spacer(),
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tagTint,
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
  const _ToolButton({
    this.label,
    this.style,
    this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor = const Color(0xFF8E8E93),
  }) : assert(label != null || icon != null);

  final String? label;
  final TextStyle? style;
  final IconData? icon;
  final VoidCallback onTap;
  final bool active;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final Color color =
        active ? activeColor : const Color(0xFF8E8E93);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, size: 21, color: color)
            : Text(label!, style: style!.copyWith(color: color)),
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
            note.title.trim().isEmpty ? context.tr('notes.untitled') : note.title.trim(),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            NotesScreen.stamp(note.updatedAt, Localizations.localeOf(context)),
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
          Text(
            context.tr('notes.export.footer'),
            style: TextStyle(
                fontFamily: 'JetBrainsMono', fontSize: 9, letterSpacing: 1.8, color: Color(0xFF48484A)),
          ),
        ],
      ),
    );
  }
}
