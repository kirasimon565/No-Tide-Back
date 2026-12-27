import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/multimedia_bonus_archive.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/evidence_item.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/chat_threads_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../providers/phone_os_provider.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/store_modal_sheet.dart';

/// Screen 7 — Case File: the secure evidence locker.
///
/// Built to the phone OS like the profile and inbox: flat `#0F0F0F`, clean
/// sans throughout, one monospace breadcrumb, native tabs over an hairline
/// separator. Exhibits read as filed records in a terminal, not pages pasted
/// into a journal.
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
    final Color accent =
        ref.watch(phoneOsProvider.select((PhoneOsState os) => os.accentColor));
    // Numbered from the full board so a filter never renumbers the exhibits,
    // then filtered for whichever tab is open.
    final List<EvidenceItem> all = MultimediaBonusArchive.forVault(
      filed: ref.watch(evidenceProvider(false)),
      multimediaOwned: economy.multimediaUnlocked,
    );
    final List<EvidenceItem> items = _bonusOnly
        ? all.where((EvidenceItem e) => e.isMultimediaBonus).toList()
        : all;

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F0F),
      body: EdgeSwipeBack(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The OS status bar (spec §1): clock, signal, battery —
              // chrome, not commerce; the balance lives on Home.
              NtbStatusBar(game: game),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            context.tr('casefile.eyebrow'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'JetBrainsMono',
                              fontSize: 11,
                              color: Color(0xFF6E6E73),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            context.tr('casefile.title'),
                            style: TextStyle(
                              fontFamily: AppTypography.inter,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.l10n.tf(
                              (all.length == 1 ||
                                      (all.length == 0 &&
                                          context.l10n.locale.languageCode ==
                                              'fr'))
                                  ? 'casefile.active_leads_one'
                                  : 'casefile.active_leads_many',
                              <String, Object?>{
                                'n': context.l10n.formatNumber(all.length),
                              },
                            ),
                            style: const TextStyle(
                              fontFamily: AppTypography.inter,
                              fontSize: 14,
                              color: Color(0xFF8E8E93),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Spec §1: the OS bar has no back arrow, so the case file
                    // carries its own close, top-right of the header.
                    IconButton(
                      onPressed: () {
                        unawaited(ref.read(hapticsServiceProvider).closeThud());
                        Navigator.of(context).maybePop();
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 24,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              // Native tabs: the active tab carries the player's accent as a
              // 2px underline on the hairline separator that runs full width.
              Stack(
                alignment: Alignment.bottomCenter,
                children: <Widget>[
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      height: 1,
                      child: ColoredBox(color: Color(0xFF2C2C2E)),
                    ),
                  ),
                  Row(
                    children: <Widget>[
                      const SizedBox(width: 20),
                      _CaseTab(
                        label: context.tr('casefile.board_tab'),
                        selected: !_bonusOnly,
                        accent: accent,
                        onTap: () => setState(() => _bonusOnly = false),
                      ),
                      const SizedBox(width: 28),
                      _CaseTab(
                        label: context.tr('casefile.media_tab'),
                        selected: _bonusOnly,
                        accent: accent,
                        onTap: () => setState(() => _bonusOnly = true),
                      ),
                    ],
                  ),
                ],
              ),
              if (!economy.multimediaUnlocked && _bonusOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: () => showStoreModalSheet(
                        context,
                        focusMultimedia: true,
                      ),
                      behavior: HitTestBehavior.opaque,
                      child: Text(
                        context.tr('casefile.unlock_pack'),
                        style: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 14,
                          color: AppColors.accentPremium,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.accentPremium,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: items.isEmpty
                    ? _EmptyVault(bonusOnly: _bonusOnly)
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                        children: <Widget>[
                          for (final EvidenceItem item in items)
                            _Exhibit(
                              item: item,
                              accent: accent,
                              onTap: () => showMediaViewer(
                                context,
                                imagePath: item.imagePath,
                                fileName: item.imageAsset,
                                title: item.displayTitle(context.l10n),
                                description: item.displayDescription(context.l10n),
                                tag: item.tagLabelFor(context.l10n),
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

/// One native tab: 15px sans, white when active with the player's accent
/// underlined in 2px, grey (`#8E8E93`) when not. The loose flex plus ellipsis
/// keeps the row from ever overflowing its plate at any font metric.
class _CaseTab extends StatelessWidget {
  const _CaseTab({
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
    return Flexible(
      fit: FlexFit.loose,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.only(top: 2, bottom: 11),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTypography.inter,
              fontSize: 15,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: selected ? Colors.white : const Color(0xFF8E8E93),
            ),
          ),
        ),
      ),
    );
  }
}

/// The centered empty state, vertically centred in the space the header and
/// tabs leave behind — a hollow icon, one line of fact, one line of guidance.
class _EmptyVault extends StatelessWidget {
  const _EmptyVault({required this.bonusOnly});

  final bool bonusOnly;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              bonusOnly ? Icons.image_outlined : Icons.description_outlined,
              size: 48,
              color: const Color(0xFF333333),
            ),
            const SizedBox(height: 20),
            Text(
              context.tr(bonusOnly
                  ? 'casefile.empty_media_title'
                  : 'casefile.empty_clues_title'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppTypography.inter,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(bonusOnly
                  ? 'casefile.empty_media_body'
                  : 'casefile.empty_clues_body'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppTypography.inter,
                fontSize: 14,
                height: 1.4,
                color: Color(0xFF8E8E93),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One filed record: mono exhibit number and tag over a hairline, the artefact
/// itself, then its title and description in clean sans.
class _Exhibit extends StatelessWidget {
  const _Exhibit({
    required this.item,
    required this.accent,
    required this.onTap,
  });

  final EvidenceItem item;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color eyebrow = item.isMultimediaBonus
        ? AppColors.accentPremium
        : const Color(0xFF8E8E93);

    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Flexible(
                  fit: FlexFit.loose,
                  child: Text(
                    context.l10n.tf(
                      'casefile.exhibit',
                      <String, Object?>{
                        'n': item.caseNumber.toString().padLeft(2, '0'),
                      },
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 11,
                      color: eyebrow,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: SizedBox(
                    height: 1,
                    child: ColoredBox(color: Color(0xFF2C2C2E)),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  fit: FlexFit.loose,
                  child: Text(
                    item.tagLabelFor(context.l10n).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 11,
                      color: Color(0xFF6E6E73),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _ExhibitFile(item: item, accent: accent),

            // The title used to repeat the caption, because the interpreter
            // derives an exhibit's title from the file's caption: the case file
            // printed "[ENCRYPTED / SIGNAL INTERFERENCE" twice. Say it once.
            if (!_titleRepeatsDescription(item)) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                item.displayTitle(context.l10n),
                style: const TextStyle(
                  fontFamily: AppTypography.inter,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              item.displayDescription(context.l10n),
              style: const TextStyle(
                fontFamily: AppTypography.inter,
                fontSize: 15,
                height: 1.45,
                color: Color(0xFFC7C7CC),
              ),
            ),
            // How the player came by it, when the script says. On a second
            // playthrough down a different branch this is the line that stops
            // the file reading as though they were told everything.
            if ((item.howItWasLearned ?? '').trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                item.howItWasLearned!,
                style: const TextStyle(
                  fontFamily: AppTypography.inter,
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFF8E8E93),
                ),
              ),
            ],
          ],
        ),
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
/// image is shown, and anything missing says so plainly.
///
/// Every kind used to go through `Image.asset`, so the encrypted video in the
/// case file rendered as a grey plate with a broken-image glyph — the file was
/// right there, it was just not an image.
class _ExhibitFile extends StatelessWidget {
  const _ExhibitFile({required this.item, required this.accent});

  final EvidenceItem item;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final String asset = item.imageAsset ?? '';
    final String lower = asset.toLowerCase();
    if (lower.endsWith('.mp4') || lower.endsWith('.webm') || lower.endsWith('.mov')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: InlineVideoPlayer(assetPath: item.imagePath),
      );
    }
    if (lower.endsWith('.ogg') || lower.endsWith('.mp3') || lower.endsWith('.m4a')) {
      return _AudioExhibit(path: item.imagePath, accent: accent);
    }
    // No photograph came with the find. A filed note is honest about that
    // instead of wearing a picture of interference.
    if (asset.isEmpty) {
      return const _FiledNote();
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF2C2C2E)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Image.asset(
            item.imagePath,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext c, Object error, StackTrace? stack) =>
                const _MissingFile(),
          ),
        ),
      ),
    );
  }
}

/// A lead with no photograph behind it: a flat filed record, nothing
/// pretending to be an image.
class _FiledNote extends StatelessWidget {
  const _FiledNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF161618),
        border: Border.all(color: const Color(0xFF2C2C2E)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        context.tr('casefile.filed_note'),
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 11,
          color: Color(0xFF8E8E93),
        ),
      ),
    );
  }
}

class _MissingFile extends StatelessWidget {
  const _MissingFile();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF161618),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Text(
        context.tr('casefile.no_photo'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: AppTypography.inter,
          fontSize: 13,
          color: Color(0xFF8E8E93),
        ),
      ),
    );
  }
}

/// A playable audio note, so a voice memo is not a grey rectangle either.
class _AudioExhibit extends StatefulWidget {
  const _AudioExhibit({required this.path, required this.accent});

  final String path;
  final Color accent;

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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF161618),
          border: Border.all(color: const Color(0xFF2C2C2E)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              size: 20,
              color: widget.accent,
            ),
            const SizedBox(width: 10),
            _FileName(widget.path.split('/').last),
          ],
        ),
      ),
    );
  }
}

/// The file name, in mono — evidence, not handwriting.
class _FileName extends StatelessWidget {
  const _FileName(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'JetBrainsMono',
            fontSize: 12,
            color: Color(0xFFC7C7CC),
          ),
        ),
      );
}
