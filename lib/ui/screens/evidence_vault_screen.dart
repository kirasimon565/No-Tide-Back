import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/evidence_item.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/store_modal_sheet.dart';

/// Screen 7 — Evidence Vault & Case Board.
///
/// Built as the same object as the dossiers: a written case file. The masthead
/// counts the pages, the filters are underlined words rather than chips, and
/// each exhibit is a pasted photograph with a hand-written caption — nothing on
/// this screen is a card.
class EvidenceVaultScreen extends ConsumerStatefulWidget {
  const EvidenceVaultScreen({super.key});

  @override
  ConsumerState<EvidenceVaultScreen> createState() => _EvidenceVaultScreenState();
}

class _EvidenceVaultScreenState extends ConsumerState<EvidenceVaultScreen> {
  bool _bonusOnly = false;

  @override
  Widget build(BuildContext context) {
    final List<EvidenceItem> items = ref.watch(evidenceProvider(_bonusOnly));
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final List<EvidenceItem> all = ref.watch(evidenceProvider(false));
    final int goal = AppConfig.evidenceGoal;

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: 'Case File',
                  pronouns: all.isEmpty
                      ? 'nothing filed yet'
                      : '${all.length} of $goal exhibits',
                  initials: '${all.length}',
                  avatarSize: 76,
                  bandHeight: 120,
                  accent: all.length >= goal
                      ? AppColors.accentSuccess
                      : AppColors.accentTide,
                  trailing: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 4, 26, 40),
                  children: <Widget>[
                    Text(
                      'B.H. HOLDINGS · CASE FILE · SECTOR FOUR',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    // Filters as underlined words, the way the profiles offer
                    // pronouns — a page does not have chips.
                    Wrap(
                      spacing: 20,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        _VaultFilter(
                          label: 'the board',
                          selected: !_bonusOnly,
                          onTap: () => setState(() => _bonusOnly = false),
                        ),
                        _VaultFilter(
                          label: 'multimedia files',
                          selected: _bonusOnly,
                          accent: AppColors.accentPremium,
                          onTap: () => setState(() => _bonusOnly = true),
                        ),
                        if (!economy.multimediaUnlocked && _bonusOnly)
                          GestureDetector(
                            onTap: () => showStoreModalSheet(
                              context,
                              focusMultimedia: true,
                            ),
                            behavior: HitTestBehavior.opaque,
                            child: Text(
                              'unlock the pack',
                              style: AppTypography.scriptCaption.copyWith(
                                fontSize: 15,
                                color: AppColors.accentPremium,
                                decoration: TextDecoration.underline,
                                decorationColor: AppColors.accentPremium,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 18),
                    if (items.isEmpty)
                      _EmptyVault(bonusOnly: _bonusOnly)
                    else
                      for (final EvidenceItem item in items)
                        _Exhibit(
                          item: item,
                          onTap: () => showMediaViewer(
                            context,
                            imagePath: item.imagePath,
                            title: item.title,
                            description: item.description,
                            tag: item.tagLabel,
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An underlined word that selects a view of the file.
class _VaultFilter extends StatelessWidget {
  const _VaultFilter({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent = AppColors.accentTide,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.only(bottom: 2),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? accent : Colors.transparent,
              width: 1.6,
            ),
          ),
        ),
        child: Text(
          label,
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 19,
            color: selected ? accent : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

/// One pasted exhibit: photograph, exhibit number, hand-written caption.
class _Exhibit extends StatelessWidget {
  const _Exhibit({required this.item, required this.onTap});

  final EvidenceItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = item.isMultimediaBonus
        ? AppColors.accentPremium
        : AppColors.accentTide;

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  'EXHIBIT ${item.caseNumber.toString().padLeft(2, '0')}',
                  style: AppTypography.labelDim.copyWith(
                    fontSize: 8,
                    letterSpacing: 1.8,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 1,
                    color: AppColors.divider.withValues(alpha: 0.5),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  item.tagLabel,
                  style: AppTypography.labelDim.copyWith(
                    fontSize: 8,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: Image.asset(
                  item.imagePath,
                  fit: BoxFit.cover,
                  errorBuilder:
                      (BuildContext c, Object error, StackTrace? stack) =>
                          const ColoredBox(color: AppColors.surfaceElevated),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              style: AppTypography.scriptHeading.copyWith(fontSize: 24),
            ),
            Text(
              item.description,
              style: AppTypography.scriptBody.copyWith(
                fontSize: 17,
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyVault extends StatelessWidget {
  const _EmptyVault({required this.bonusOnly});

  final bool bonusOnly;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            bonusOnly ? 'Nothing in the package yet' : 'The file is empty',
            style: AppTypography.scriptHeading.copyWith(fontSize: 26),
          ),
          const SizedBox(height: 8),
          Text(
            bonusOnly
                ? 'Unlock the multimedia package, then play a part through — '
                    'each one adds five file notes here.'
                : 'Everything you find lands on this page. Nothing has been '
                    'filed yet.',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 17,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
