import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/asset_catalog.dart';
import 'package:no_tide_back/core/constants/multimedia_bonus_archive.dart';
import 'package:no_tide_back/models/evidence_item.dart';

void main() {
  final DateTime archiveDate = DateTime.utc(2026, 11, 26);

  test('legacy lore is only added to the vault when the package is owned', () {
    final List<EvidenceItem> locked = MultimediaBonusArchive.forVault(
      filed: const <EvidenceItem>[],
      multimediaOwned: false,
      unlockedAt: archiveDate,
    );
    expect(locked, isEmpty);

    final List<EvidenceItem> unlocked = MultimediaBonusArchive.forVault(
      filed: const <EvidenceItem>[],
      multimediaOwned: true,
      unlockedAt: archiveDate,
    );
    expect(unlocked, hasLength(4));
    expect(
      unlocked.every((EvidenceItem item) => item.isMultimediaBonus),
      isTrue,
    );
    expect(
      unlocked.every((EvidenceItem item) => !item.fromSample),
      isTrue,
    );
    expect(
      unlocked.every((EvidenceItem item) => item.description.isNotEmpty),
      isTrue,
    );
    expect(
      unlocked.map((EvidenceItem item) => item.imageAsset),
      <String>[
        'doc_bh_contract_p4.jpg',
        'casefile_chloe_registry_find.jpg',
        'casefile_escrow_bh9941.jpg',
        'img_hack1_decrypted_frame.jpg',
      ],
    );
    expect(
      unlocked.map((EvidenceItem item) => item.caseNumber),
      <int>[1, 2, 3, 4],
    );
    for (final EvidenceItem item in unlocked) {
      expect(item.imagePath, AssetCatalog.resolve(item.imageAsset!));
    }
  });

  test('a saved archive item stays gated for a non-owner', () {
    final EvidenceItem archivedRecord = MultimediaBonusArchive.episodeOneFiles(
      unlockedAt: archiveDate,
    ).first;
    final EvidenceItem personalPhoto = EvidenceItem(
      evidenceId: 'ep1_personal_photo',
      episodeNumber: 1,
      title: 'A personal photo',
      description: 'A photo already filed during the story.',
      unlockedAt: archiveDate,
    );

    final List<EvidenceItem> locked = MultimediaBonusArchive.forVault(
      filed: <EvidenceItem>[archivedRecord, personalPhoto],
      multimediaOwned: false,
      unlockedAt: archiveDate,
    );
    expect(locked.map((EvidenceItem item) => item.evidenceId), <String>[
      'ep1_personal_photo',
    ]);

    final List<EvidenceItem> unlocked = MultimediaBonusArchive.forVault(
      filed: <EvidenceItem>[archivedRecord, personalPhoto],
      multimediaOwned: true,
      unlockedAt: archiveDate,
    );
    expect(unlocked, hasLength(5));
    expect(
      unlocked.where(
        (EvidenceItem item) => item.evidenceId == archivedRecord.evidenceId,
      ),
      hasLength(1),
    );
    expect(
      unlocked.any(
        (EvidenceItem item) => item.evidenceId == personalPhoto.evidenceId,
      ),
      isTrue,
    );
  });

  test('a previously filed archive entry is not duplicated', () {
    final EvidenceItem contract = MultimediaBonusArchive.episodeOneFiles(
      unlockedAt: archiveDate,
    ).first;
    final List<EvidenceItem> unlocked = MultimediaBonusArchive.forVault(
      filed: <EvidenceItem>[contract],
      multimediaOwned: true,
      unlockedAt: archiveDate,
    );

    expect(unlocked, hasLength(4));
    expect(
      unlocked.where((EvidenceItem item) => item.evidenceId == contract.evidenceId),
      hasLength(1),
    );
  });

  test('archive art is bundled and the decrypted frame is shared', () {
    final String scriptText = Directory('assets/scripts')
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.endsWith('.ntb'))
        .map((File file) => file.readAsStringSync())
        .join('\n');

    const String storySharedFrame = 'img_hack1_decrypted_frame.jpg';
    for (final EvidenceItem item in MultimediaBonusArchive.episodeOneFiles(
      unlockedAt: archiveDate,
    )) {
      final String asset = item.imageAsset!;
      expect(
        File(AssetCatalog.resolve(asset)).existsSync(),
        isTrue,
        reason: '$asset must remain in the bundle',
      );
      expect(
        scriptText.contains(asset),
        asset == storySharedFrame ? isTrue : isFalse,
        reason: asset == storySharedFrame
            ? 'the Part 2 decrypt scene deliberately shares this frame'
            : '$asset is archive-only lore, not a main-script media line',
      );
    }
  });
}
