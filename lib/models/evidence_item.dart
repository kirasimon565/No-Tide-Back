import 'package:flutter/foundation.dart';

import '../core/constants/asset_catalog.dart';
import '../core/i18n/app_localizations.dart';

/// A clue from `@add_evidence` (or a Multimedia Package file note).
@immutable
class EvidenceItem {
  const EvidenceItem({
    required this.evidenceId,
    required this.episodeNumber,
    required this.title,
    required this.description,
    required this.unlockedAt,
    this.imageAsset,
    this.sourceCharacter,
    this.isMultimediaBonus = false,
    this.fromSample = false,
    this.caseNumber = 0,
    this.howItWasLearned,
    this.titleKey,
    this.descriptionKey,
    this.descriptionArg,
  });

  final String evidenceId;
  final int episodeNumber;
  final String title;
  final String description;
  final DateTime unlockedAt;

  /// Localization keys for exhibits whose text is generated in Dart
  /// rather than written in a script (the recovered decryption frame,
  /// the bundled bonus archive). Script exhibits already carry their
  /// locale in [title]/[description]; these resolve at display time
  /// through [displayTitle]/[displayDescription] so a language switch
  /// re-renders them, and a save filed under one language still reads
  /// correctly under another. The baked English stays as the fallback
  /// for saves written before the keys existed.
  final String? titleKey;
  final String? descriptionKey;

  /// The one substitution a keyed description can carry today: the
  /// `{file}` placeholder in the recovered-frame caption.
  final String? descriptionArg;

  /// Bare script file name; resolved through [AssetCatalog].
  final String? imageAsset;
  final String? sourceCharacter;
  final bool isMultimediaBonus;

  /// Filed from the free sample of a Multimedia Package part, rather than from a
  /// find the story said out loud. True for every player, buyers included — the
  /// sample is not gated; the rest of the pack is.
  final bool fromSample;

  /// One line on how the player came by this, shown in the notebook.
  ///
  /// Reported from a second playthrough: the player picked the version of a scene
  /// that never mentions B.H., and the exhibits below the phone still read as
  /// though they had. The clue was correct; nothing said *why* they had it, so a
  /// path that learned it second-hand looked identical to the path that was told
  /// outright. This is that missing sentence, and it is set by the script.
  final String? howItWasLearned;

  /// The board's number for this exhibit, counting every filed find in order.
  ///
  /// Bonus finds used to be filed with no number — `caseNumber: 0` — and the
  /// board printed the literal `exhibit 00` for each of them. The count and the
  /// numbering now come from one source, so the header can never disagree with
  /// the exhibits underneath it.
  static List<EvidenceItem> numbered(List<EvidenceItem> items) {
    return <EvidenceItem>[
      for (int i = 0; i < items.length; i++)
        items[i].caseNumber == i + 1
            ? items[i]
            : EvidenceItem(
                evidenceId: items[i].evidenceId,
                episodeNumber: items[i].episodeNumber,
                title: items[i].title,
                description: items[i].description,
                unlockedAt: items[i].unlockedAt,
                imageAsset: items[i].imageAsset,
                sourceCharacter: items[i].sourceCharacter,
                isMultimediaBonus: items[i].isMultimediaBonus,
                fromSample: items[i].fromSample,
                caseNumber: i + 1,
                howItWasLearned: items[i].howItWasLearned,
                titleKey: items[i].titleKey,
                descriptionKey: items[i].descriptionKey,
                descriptionArg: items[i].descriptionArg,
              ),
    ];
  }

  /// The board's own count: everything the player has actually received.
  static int boardGoal(List<EvidenceItem> items) => items.length;

  /// Display tag: `EVIDENCE #01`, `FILE NOTE`.
  final int caseNumber;

  String get imagePath =>
      imageAsset == null ? AssetCatalog.vhsOverlay : AssetCatalog.resolve(imageAsset!);

  String get tagLabel =>
      isMultimediaBonus ? 'FILE NOTE' : 'EVIDENCE #${caseNumber.toString().padLeft(2, '0')}';

  /// The exhibit's title in the reader's language: the localization
  /// key when the exhibit carries one, else the baked [title].
  String displayTitle(AppLocalizations l10n) =>
      titleKey == null ? title : l10n.t(titleKey!);

  /// The exhibit's description in the reader's language (see
  /// [displayTitle]); a keyed description substitutes its `{file}`.
  String displayDescription(AppLocalizations l10n) {
    if (descriptionKey == null) return description;
    return l10n.tf(descriptionKey!, <String, Object?>{
      'file': descriptionArg ?? '',
    });
  }

  /// [tagLabel] in the reader's language.
  String tagLabelFor(AppLocalizations l10n) => isMultimediaBonus
      ? l10n.t('evidence.tag_file_note')
      : l10n.tf('evidence.tag_numbered', <String, Object?>{
          'n': caseNumber.toString().padLeft(2, '0'),
        });

  /// Wording-only rewrite for a language switch: the exhibit keeps its id,
  /// number and provenance, its lines are re-read off the new locale's
  /// `@add_evidence` node. `howItWasLearned` follows the same rule —
  /// passing null keeps the filed value.
  EvidenceItem copyWith({
    String? title,
    String? description,
    String? howItWasLearned,
  }) =>
      EvidenceItem(
        evidenceId: evidenceId,
        episodeNumber: episodeNumber,
        title: title ?? this.title,
        description: description ?? this.description,
        unlockedAt: unlockedAt,
        imageAsset: imageAsset,
        sourceCharacter: sourceCharacter,
        isMultimediaBonus: isMultimediaBonus,
        fromSample: fromSample,
        caseNumber: caseNumber,
        howItWasLearned: howItWasLearned ?? this.howItWasLearned,
        titleKey: titleKey,
        descriptionKey: descriptionKey,
        descriptionArg: descriptionArg,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'evidenceId': evidenceId,
        'episodeNumber': episodeNumber,
        'title': title,
        'description': description,
        'unlockedAt': unlockedAt.toIso8601String(),
        'imageAsset': imageAsset,
        'sourceCharacter': sourceCharacter,
        'isMultimediaBonus': isMultimediaBonus,
        'fromSample': fromSample,
        'caseNumber': caseNumber,
        if (howItWasLearned != null) 'howItWasLearned': howItWasLearned,
        if (titleKey != null) 'titleKey': titleKey,
        if (descriptionKey != null) 'descriptionKey': descriptionKey,
        if (descriptionArg != null) 'descriptionArg': descriptionArg,
      };

  factory EvidenceItem.fromJson(Map<String, dynamic> json) => EvidenceItem(
        evidenceId: json['evidenceId'] as String,
        episodeNumber: (json['episodeNumber'] as num?)?.toInt() ?? 1,
        title: (json['title'] as String?) ?? 'Untitled',
        description: (json['description'] as String?) ?? '',
        unlockedAt: DateTime.tryParse(json['unlockedAt'] as String? ?? '') ?? DateTime.now(),
        imageAsset: json['imageAsset'] as String?,
        sourceCharacter: json['sourceCharacter'] as String?,
        isMultimediaBonus: (json['isMultimediaBonus'] as bool?) ?? false,
        fromSample: (json['fromSample'] as bool?) ?? false,
        caseNumber: (json['caseNumber'] as num?)?.toInt() ?? 0,
        howItWasLearned: json['howItWasLearned'] as String?,
        titleKey: json['titleKey'] as String?,
        descriptionKey: json['descriptionKey'] as String?,
        descriptionArg: json['descriptionArg'] as String?,
      );
}
