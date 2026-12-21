import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../engine/ntb_markup.dart';
import '../../models/ntb_ast_node.dart';
import '../../models/player_profile.dart';
import '../../providers/auth_store_provider.dart';

/// Bottom drawer that renders `@choice`, `@reply`, `@choice_if` and
/// `@choice_locked` options.
///
/// The drawer is the one place in the game where the player speaks as
/// themselves, so it is built around *their* face: the page has a concave notch
/// cut into its top edge and the player's portrait floats in it, half on the
/// conversation and half on the sheet. The options are then written in the same
/// hand as the dossiers, in the player's own voice.
///
/// Premium options are marked in prose. Safe release mode labels them
/// "included"; future backend-backed sales can distinguish pack-owned and
/// coin-priced choices.
class ChoiceDrawer extends StatelessWidget {
  const ChoiceDrawer({
    required this.options,
    required this.economy,
    required this.onSelected,
    this.busyChoiceId,
    this.profile = const PlayerProfile(),
    this.avatarCacheKey,
    super.key,
  });

  final List<NtbNode> options;
  final PlayerEconomyState economy;
  final ValueChanged<NtbNode> onSelected;
  final String? busyChoiceId;

  /// The player's identity: their portrait fills the notch, their name sits
  /// under it.
  final PlayerProfile profile;

  /// Changes when the photo file changes, so the portrait is not served from a
  /// stale image-cache entry.
  final Object? avatarCacheKey;

  static const double notchRadius = 34;

  @override
  Widget build(BuildContext context) {
    const double portrait = notchRadius * 1.55;

    // Two layers: the sheet (with its notch cut out) and the portrait that
    // floats *in* the notch, straddling the sheet's top edge so it sits half on
    // the conversation and half on the page.
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: <Widget>[
        ClipPath(
          clipper: const _NotchedSheetClipper(notchRadius: notchRadius),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surfacePhone,
              border: Border(
                top: BorderSide(
                  color: AppColors.accentTide.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _DrawerHead(economy: economy),
                    const SizedBox(height: 10),
                    ...options.map(
                      (NtbNode option) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ChoiceButton(
                          option: option,
                          economy: economy,
                          profile: profile,
                          busy: busyChoiceId == option.param('id'),
                          onTap: () => onSelected(option),
                        ),
                      ),
                    ),
                    // Room for the lower half of the portrait, and the line
                    // that says whose answers these are.
                    SizedBox(height: portrait / 2, child: const SizedBox.expand()),
                    _SignatureCaption(profile: profile),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: -portrait / 2,
          child: _NotchPortrait(
            size: portrait,
            photoFile: _photoFile(profile),
            initial: _initial(profile),
            pronouns: profile.gender.shortPronouns,
            cacheKey: avatarCacheKey,
          ),
        ),
      ],
    );
  }

  String _initial(PlayerProfile profile) {
    final String name = profile.playerName.trim();
    return name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();
  }

  String? _photoFile(PlayerProfile profile) {
    final String? path = profile.photoPath;
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }
}

/// `what do you say` with the pack and the purse on the right.
class _DrawerHead extends StatelessWidget {
  const _DrawerHead({required this.economy});

  final PlayerEconomyState economy;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(width: 12, height: 1, color: AppColors.accentTide),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'what do you say',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 15,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        // The pack and the purse, in the same hand as the rest of the page —
        // the console readout this replaced was the last all-caps row on it.
        if (economy.multimediaUnlocked)
          Text(
            'pack active',
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 14,
              color: AppColors.accentPremium,
            ),
          )
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.monetization_on_outlined,
                size: 12,
                color: AppColors.accentPremium,
              ),
              const SizedBox(width: 4),
              Text(
                '${economy.coins}',
                style: AppTypography.scriptCaption.copyWith(
                  fontSize: 14,
                  color: AppColors.accentPremium,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Whether an option leads somewhere different, or just says its piece.
///
/// Both are legitimate: a story fork carries `@goto` (or a `choice_locked` /
/// gated branch), an acknowledgement does not. The drawer shows them
/// differently so the player can tell a decision from a turn of phrase.
bool _forks(NtbNode option) {
  if (option.name == 'choice_locked') return true;
  if (option.param('goto').isNotEmpty) return true;
  return option.children.any(
    (NtbNode c) => c.name == 'goto' || c.name == 'choice_if',
  );
}

/// The line under the portrait that says whose answers these are.
class _SignatureCaption extends StatelessWidget {
  const _SignatureCaption({required this.profile});

  final PlayerProfile profile;

  @override
  Widget build(BuildContext context) {
    final String name =
        profile.playerName.trim().isEmpty ? 'you' : profile.playerName;
    return Center(
      child: Text(
        'answer as $name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.scriptCaption.copyWith(
          fontSize: 15,
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}

class _NotchPortrait extends StatelessWidget {
  const _NotchPortrait({
    required this.size,
    required this.photoFile,
    required this.initial,
    required this.pronouns,
    this.cacheKey,
  });

  final double size;
  final String? photoFile;
  final String initial;
  final String pronouns;
  final Object? cacheKey;

  @override
  Widget build(BuildContext context) {
    final Widget core = photoFile != null
        ? Image.file(
            File(photoFile!),
            key: ValueKey<Object?>(cacheKey ?? photoFile),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                _initialDisc(),
          )
        : _initialDisc();

    return Semantics(
      image: true,
      label: 'Your portrait, $pronouns',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.surfaceInset,
          border: Border.all(
            color: AppColors.accentTide.withValues(alpha: 0.85),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppColors.accentTide.withValues(alpha: 0.28),
              blurRadius: 14,
              spreadRadius: 1,
            ),
            const BoxShadow(
              color: Color(0x99000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: ClipOval(child: Center(child: core)),
      ),
    );
  }

  Widget _initialDisc() => Text(
        initial,
        style: AppTypography.scriptName.copyWith(
          fontSize: size * 0.52,
          color: AppColors.accentTide,
          height: 1.0,
        ),
      );
}

/// A sheet whose top edge dips into a half-circle under the portrait.
///
/// The notch is cut *out* of the page (a concave arc), so the portrait reads as
/// floating in front of the conversation rather than sitting in a hole.
class _NotchedSheetClipper extends CustomClipper<Path> {
  const _NotchedSheetClipper({required this.notchRadius});

  final double notchRadius;

  @override
  Path getClip(Size size) {
    final double r = notchRadius;
    final double cx = size.width / 2;
    // The notch's mouth is on the top edge; the arc bulges *down* into the page.
    final double left = cx - r;
    final double right = cx + r;

    final Path path = Path()
      ..moveTo(0, 0)
      ..lineTo(left, 0)
      // Clockwise sweep around the notch centre: this carves the page away.
      ..arcToPoint(
        Offset(right, 0),
        radius: Radius.circular(r),
        clockwise: true,
      )
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_NotchedSheetClipper oldClipper) =>
      oldClipper.notchRadius != notchRadius;
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.option,
    required this.economy,
    required this.profile,
    required this.onTap,
    this.busy = false,
  });

  final NtbNode option;
  final PlayerEconomyState economy;
  final PlayerProfile profile;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bool locked = option.name == 'choice_locked';
    final int cost = option.intParam('cost', 10);
    final bool freeWithPack = locked && economy.multimediaUnlocked;
    final bool affordable =
        locked && !economy.multimediaUnlocked && economy.coins >= cost;
    final String unlockLabel = !StoreSkus.paidEconomyEnabled
        ? 'included'
        : freeWithPack
            ? 'free with the pack'
            : '$cost coins';
    String resolvedText = option.param('text');
    profile.interpolationTokens.forEach((String token, String value) {
      resolvedText = resolvedText.replaceAll('{$token}', value);
    });
    final String text = NtbMarkup.clean(resolvedText).replaceFirst(
      RegExp(r'^\s*\[[^\]]*\]\s*'),
      '',
    );

    final Color accent = locked ? AppColors.accentPremium : AppColors.accentTide;

    // A reply whose only job is to be said — no `@goto`, nothing behind it but
    // the conversation carrying on — is a beat, not a decision. Drawing both
    // the same way made every question feel like a plot fork, which is the
    // opposite of how a messaging story reads.
    final bool forks = _forks(option);

    // The reply is written in the player's hand: this is their line, not the
    // game's chrome. A ruled line, not a card.
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: accent.withValues(alpha: locked ? 0.55 : 0.35),
                width: 1.4,
              ),
              bottom: BorderSide(
                color: AppColors.divider.withValues(alpha: 0.45),
                width: 0.7,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(
                  locked
                      ? (freeWithPack
                          ? Icons.workspace_premium_rounded
                          : Icons.lock_outline_rounded)
                      : forks
                          ? Icons.chevron_right_rounded
                          : Icons.subdirectory_arrow_right_rounded,
                  size: 15,
                  color: accent.withValues(alpha: forks ? 1 : 0.6),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (locked)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          children: <Widget>[
                            Text(
                              unlockLabel,
                              style: AppTypography.scriptCaption.copyWith(
                                fontSize: 14,
                                color: AppColors.accentPremium,
                              ),
                            ),
                            if (!freeWithPack && !affordable) ...<Widget>[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'not enough for this',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.scriptCaption.copyWith(
                                    fontSize: 14,
                                    color: AppColors.accentCrimson,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    Text(
                      text,
                      style: AppTypography.scriptBody.copyWith(
                        fontSize: 19,
                        height: 1.25,
                        color: locked && !freeWithPack
                            ? AppColors.textMuted
                            : AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(top: 4, left: 6),
                  child: SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
