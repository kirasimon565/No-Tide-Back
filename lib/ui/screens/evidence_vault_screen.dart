import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/multimedia_bonus_archive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/evidence_item.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/ntb_status_bar.dart';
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
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final GameScreenState game = ref.watch(gameStateProvider);
    // Numbered from the full board so a filter never renumbers the exhibits,
    // then filtered for whichever tab is open.
    final List<EvidenceItem> all = MultimediaBonusArchive.forVault(
      filed: ref.watch(evidenceProvider(false)),
      multimediaOwned: economy.multimediaUnlocked,
    );
    final List<EvidenceItem> items = _bonusOnly
        ? all.where((EvidenceItem e) => e.isMultimediaBonus).toList()
        : all;
    // The denominator is what the player was actually given. It used to be a
    // hardcoded 5, which read as "12 of 5 exhibits" the moment the file notes
    // were filed alongside the five finds.
    final int goal = all.length;

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: EdgeSwipeBack(child: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The OS status bar (spec §1): clock, signal, battery —
              // chrome, not commerce; the balance lives on Home.
              NtbStatusBar(
                game: game),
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
                  compact: true,
                  // Nothing is ever "incomplete" against the player's own
                  // board, so the accent marks the finds, not a deficit.
                  accent: all.isEmpty
                      ? AppColors.accentTide
                      : AppColors.accentSuccess,
                  // Spec §1: the OS bar has no back arrow, so the case file
                  // carries its own close, top-right of the masthead.
                  trailing: IconButton(
                    onPressed: () {
                      unawaited(ref.read(hapticsServiceProvider).closeThud());
                      Navigator.of(context).maybePop();
                    },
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
                            fileName: item.imageAsset,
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
      )),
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
                  'exhibit ${item.caseNumber.toString().padLeft(2, '0')}',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 14,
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
                  item.tagLabel.toLowerCase(),
                  style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _ExhibitFile(item: item),

            // The title used to repeat the caption, because the interpreter
            // derives an exhibit's title from the file's caption: the case file
            // printed "[ENCRYPTED / SIGNAL INTERFERENCE" twice, in two type
            // faces. Say it once.
            if (!_titleRepeatsDescription(item)) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                item.title,
                style: AppTypography.scriptHeading.copyWith(fontSize: 24),
              ),
            ],
            Text(
              item.description,
              style: AppTypography.scriptBody.copyWith(
                fontSize: 17,
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
            // How the player came by it, when the script says. On a second
            // playthrough down a different branch this is the line that stops
            // the notebook reading as though they were told everything.
            if ((item.howItWasLearned ?? '').trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                item.howItWasLearned!,
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 14,
                  height: 1.4,
                  fontStyle: FontStyle.italic,
                  color: AppColors.textMuted,
                ),
              ),
            ],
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
                ? 'Unlock the Multimedia Package to open the recovered case '
                    'records and file notes here.'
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

/// Whether an exhibit's title is just its description again.
///
/// `@image` / `@video` entries are filed with `title = caption.split(' - ').first`
/// and `description = caption`, so a caption with a leading bracket arrives as
/// "[ENCRYPTED / SIGNAL INTERFERENCE" over "[ENCRYPTED / SIGNAL INTERFERENCE -
/// 00:04]". Printing the heading is then noise, not a title.
bool _titleRepeatsDescription(EvidenceItem item) {
  String squash(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final String title = squash(item.title);
  final String description = squash(item.description);
  if (title.isEmpty || description.isEmpty) return false;
  return description.startsWith(title);
}

/// The exhibit's artefact: a video plays, an audio file plays, a document or an
/// image is shown, and anything missing says so in prose.
///
/// Every kind used to go through `Image.asset`, so the encrypted video in the
/// case file rendered as a grey plate reading "this file is not on the phone"
/// with a broken-image glyph — the file was right there, it was just not an
/// image.
class _ExhibitFile extends StatelessWidget {
  const _ExhibitFile({required this.item});

  final EvidenceItem item;

  @override
  Widget build(BuildContext context) {
    final String asset = item.imageAsset ?? '';
    final String lower = asset.toLowerCase();
    if (lower.endsWith('.mp4') || lower.endsWith('.webm') || lower.endsWith('.mov')) {
      return ClipRect(
        child: InlineVideoPlayer(assetPath: item.imagePath),
      );
    }
    if (lower.endsWith('.ogg') || lower.endsWith('.mp3') || lower.endsWith('.m4a')) {
      return _AudioExhibit(path: item.imagePath);
    }
    // No photograph came with the find. The vault used to fill that hole with
    // the VHS static overlay, so a written lead wore a picture of interference
    // — a still from the story that does not exist. A filed note is honest.
    if (asset.isEmpty) {
      return const _FiledNote();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: Image.asset(
          item.imagePath,
          fit: BoxFit.cover,
          errorBuilder: (BuildContext c, Object error, StackTrace? stack) =>
              const _MissingFile(),
        ),
      ),
    );
  }
}

/// A lead with no photograph behind it: ruled paper, nothing pretending to be
/// an image.
class _FiledNote extends StatelessWidget {
  const _FiledNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        border: Border.all(color: AppColors.divider, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < 4; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Container(
                height: 1,
                color: AppColors.divider.withValues(alpha: 0.45),
              ),
            ),
          const SizedBox(height: 2),
          Text(
            'written note · no photograph',
            style: AppTypography.scriptCaption.copyWith(fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _MissingFile extends StatelessWidget {
  const _MissingFile();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surfaceElevated,
      alignment: Alignment.center,
      child: Text(
        'this file was not bundled with the episode',
        textAlign: TextAlign.center,
        style: AppTypography.scriptCaption.copyWith(fontSize: 14),
      ),
    );
  }
}

/// A playable audio note, so a voice memo is not a grey rectangle either.
class _AudioExhibit extends StatefulWidget {
  const _AudioExhibit({required this.path});

  final String path;

  @override
  State<_AudioExhibit> createState() => _AudioExhibitState();
}

class _AudioExhibitState extends State<_AudioExhibit> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    try {
      // `AssetSource` strips the `assets/` prefix itself, so handing it the
      // resolved path would look for `assets/assets/...`.
      await _player.play(
        AssetSource(widget.path.replaceFirst('assets/', '')),
      );
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _toggle,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.divider, width: 0.8),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              size: 20,
              color: AppColors.accentTide,
            ),
            const SizedBox(width: 10),
            _FileName(widget.path.split('/').last),
          ],
        ),
      ),
    );
  }
}

/// The file name, in the game's hand.
class _FileName extends StatelessWidget {
  const _FileName(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.scriptCaption.copyWith(fontSize: 14),
        ),
      );
}
