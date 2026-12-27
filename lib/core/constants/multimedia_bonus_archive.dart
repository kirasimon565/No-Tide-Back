import '../../models/evidence_item.dart';

/// Bundled Episode 1 lore included with the Multimedia Package.
///
/// These legacy exhibits are kept out of the main `.ntb` scripts except for the
/// decrypted night-vision frame, which is now also shown after the Part 2 puzzle.
/// Package owners can still browse the records in the Evidence Vault's
/// "multimedia files" view without changing the story's pacing.
abstract final class MultimediaBonusArchive {
  static const Set<String> episodeOneFileIds = <String>{
    'bonus_ep1_contract_page4',
    'bonus_ep1_registry_find',
    'bonus_ep1_escrow_bh9941',
    'bonus_ep1_night_vision_gurney',
  };

  static List<EvidenceItem> episodeOneFiles({DateTime? unlockedAt}) {
    final DateTime timestamp = unlockedAt ?? DateTime.now();
    return <EvidenceItem>[
      EvidenceItem(
        evidenceId: 'bonus_ep1_contract_page4',
        episodeNumber: 1,
        title: 'Island Documentation Contract · Page 4',
        description: 'Page 4 of the Island Documentation Project contract '
            'permits medical testing if a participant shows symptoms and '
            'prohibits photos of restricted areas. Jessica and Kathy signed '
            'on 14 March 2017.',
        unlockedAt: timestamp,
        imageAsset: 'doc_bh_contract_p4.jpg',
        isMultimediaBonus: true,
        titleKey: 'bonus.contract.title',
        descriptionKey: 'bonus.contract.description',
      ),
      EvidenceItem(
        evidenceId: 'bonus_ep1_registry_find',
        episodeNumber: 1,
        title: 'Chloe\'s Corporate Registry Find',
        description: 'B.H. Holdings is active in Delaware, with Defense '
            'Logistics Group listed as its parent. A sealed court filing names '
            'unlicensed human trials.',
        unlockedAt: timestamp,
        imageAsset: 'casefile_chloe_registry_find.jpg',
        sourceCharacter: 'sister',
        isMultimediaBonus: true,
        titleKey: 'bonus.registry.title',
        descriptionKey: 'bonus.registry.description',
      ),
      EvidenceItem(
        evidenceId: 'bonus_ep1_escrow_bh9941',
        episodeNumber: 1,
        title: 'Escrow Record BH-9941',
        description: 'B.H. Holdings released \$85,000 to Jessica on 14 March '
            '2017 as an advance for the Island Documentation Project.',
        unlockedAt: timestamp,
        imageAsset: 'casefile_escrow_bh9941.jpg',
        isMultimediaBonus: true,
        titleKey: 'bonus.escrow.title',
        descriptionKey: 'bonus.escrow.description',
      ),
      EvidenceItem(
        evidenceId: 'bonus_ep1_night_vision_gurney',
        episodeNumber: 1,
        title: 'Corridor B · Night-Vision Frame',
        description: 'Camera 04, Corridor B: at 02:14 on 14 March 2017, two '
            'masked staff move a strapped patient on a gurney while a suited '
            'figure waits at the keypad.',
        unlockedAt: timestamp,
        imageAsset: 'img_hack1_decrypted_frame.jpg',
        sourceCharacter: 'system',
        isMultimediaBonus: true,
        titleKey: 'bonus.nightvision.title',
        descriptionKey: 'bonus.nightvision.description',
      ),
    ];
  }

  /// Adds the packaged archive to the vault only when the entitlement is owned.
  ///
  /// Items already filed with the same archive ID are retained for owners and
  /// never duplicated. If an older save already contains one of these premium
  /// records, it stays gated until the account owns the package. Other filed
  /// evidence (including free-sample notes and personal photos) is untouched.
  static List<EvidenceItem> forVault({
    required Iterable<EvidenceItem> filed,
    required bool multimediaOwned,
    DateTime? unlockedAt,
  }) {
    final List<EvidenceItem> merged = <EvidenceItem>[
      for (final EvidenceItem item in filed)
        if (multimediaOwned ||
            !episodeOneFileIds.contains(item.evidenceId))
          item,
    ];
    if (multimediaOwned) {
      final Set<String> ids = merged
          .map((EvidenceItem item) => item.evidenceId)
          .toSet();
      for (final EvidenceItem item in episodeOneFiles(unlockedAt: unlockedAt)) {
        if (ids.add(item.evidenceId)) merged.add(item);
      }
    }
    return EvidenceItem.numbered(merged);
  }
}
