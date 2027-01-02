import 'package:flutter/foundation.dart';

/// Left-edge colour tags for notes (spec §6A).
///
/// Stored by name so an old save still resolves; grey is the default.
enum NoteTag {
  grey,
  red,
  blue,
  yellow;

  static NoteTag fromId(String? id) {
    for (final NoteTag tag in NoteTag.values) {
      if (tag.name == (id ?? '').toLowerCase()) return tag;
    }
    return NoteTag.grey;
  }

  /// Long-press "Change Color" cycles in this order.
  NoteTag get next => NoteTag.values[(index + 1) % NoteTag.values.length];
}

/// One checklist entry inside a note body: a `- [ ] task` line.
@immutable
class NoteCheckItem {
  const NoteCheckItem({required this.text, required this.done});

  final String text;
  final bool done;

  static final RegExp _pattern = RegExp(r'^\s*-\s*\[([ xX])\]\s*(.*)$');

  static NoteCheckItem? parseLine(String line) {
    final RegExpMatch? match = _pattern.firstMatch(line);
    if (match == null) return null;
    return NoteCheckItem(
      text: match.group(2) ?? '',
      done: (match.group(1) ?? '').toLowerCase() == 'x',
    );
  }

  /// The body lines with this item toggled. [lineIndex] counts *all* lines,
  /// so the editor can rewrite the exact line it rendered.
  static List<String> toggleIn(List<String> lines, int lineIndex) {
    if (lineIndex < 0 || lineIndex >= lines.length) return lines;
    final NoteCheckItem? item = parseLine(lines[lineIndex]);
    if (item == null) return lines;
    final List<String> next = List<String>.of(lines);
    next[lineIndex] = '- [${item.done ? ' ' : 'x'}] ${item.text}';
    return next;
  }
}

/// A player note (spec §6). Body text stays plain text with three conventions
/// the editor writes and the card preview reads:
///
///  * `**bold**`, `*italic*`, `~~strike~~` around a selection (toolbar),
///  * `- [ ] task` / `- [x] task` checklist lines rendered as real boxes,
///  * everything else verbatim.
///
/// Plain-text storage keeps the note exportable as a `.txt` byte-for-byte and
/// keeps old notes readable if the editor ever changes again.
@immutable
class PlayerNote {
  const PlayerNote({
    required this.id,
    this.title = '',
    this.body = '',
    this.tag = NoteTag.grey,
    this.pinned = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String body;
  final NoteTag tag;
  final bool pinned;
  final DateTime createdAt;
  final DateTime updatedAt;

  List<String> get lines => body.split('\n');

  /// Checklist lines with their line indexes, for the editor's boxes.
  List<({int lineIndex, NoteCheckItem item})> get checkItems {
    final List<String> all = lines;
    final List<({int lineIndex, NoteCheckItem item})> out =
        <({int lineIndex, NoteCheckItem item})>[];
    for (int i = 0; i < all.length; i++) {
      final NoteCheckItem? item = NoteCheckItem.parseLine(all[i]);
      if (item != null) out.add((lineIndex: i, item: item));
    }
    return out;
  }

  /// First two non-empty, non-checklist body lines for the card face, with
  /// formatting markers stripped so `**evidence**` reads as evidence.
  String get preview {
    final List<String> picked = <String>[];
    for (final String line in lines) {
      final String clean = stripMarkers(line).trim();
      if (clean.isEmpty) continue;
      picked.add(NoteCheckItem.parseLine(line) == null
          ? clean
          : '${NoteCheckItem.parseLine(line)!.done ? '☑' : '☐'} ${NoteCheckItem.parseLine(line)!.text}');
      if (picked.length >= 2) break;
    }
    return picked.join('\n');
  }

  static String stripMarkers(String text) => text
      .replaceAll('**', '')
      .replaceAll('~~', '')
      .replaceAll('*', '');

  /// Wraps [selection] in [marker] pairs; an empty selection inserts a pair
  /// with the cursor left between them (classic editor behaviour).
  static ({String text, int cursor}) wrapSelection(
    String text,
    int start,
    int end,
    String marker,
  ) {
    final int s = start.clamp(0, text.length).toInt();
    final int e = end.clamp(s, text.length).toInt();
    final String selected = text.substring(s, e);
    final String inserted = '$marker$selected$marker';
    final String next = text.replaceRange(s, e, inserted);
    return (text: next, cursor: selected.isEmpty ? s + marker.length : e + marker.length * 2);
  }

  PlayerNote copyWith({
    String? title,
    String? body,
    NoteTag? tag,
    bool? pinned,
    DateTime? updatedAt,
  }) =>
      PlayerNote(
        id: id,
        title: title ?? this.title,
        body: body ?? this.body,
        tag: tag ?? this.tag,
        pinned: pinned ?? this.pinned,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
        'tag': tag.name,
        'pinned': pinned,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PlayerNote.fromJson(Map<String, dynamic> json) => PlayerNote(
        id: json['id'] as String? ?? '',
        title: (json['title'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        tag: NoteTag.fromId(json['tag'] as String?),
        pinned: (json['pinned'] as bool?) ?? false,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
      );

  /// The `.txt` a note exports as: title, rule, body verbatim.
  String toExportText({String untitledHeading = 'Untitled note'}) {
    final String heading =
        title.trim().isEmpty ? untitledHeading : title.trim();
    return '$heading\n${'-' * heading.length}\n\n$body\n';
  }
}
