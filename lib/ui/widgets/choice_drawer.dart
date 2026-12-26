import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../../core/i18n/app_localizations.dart';

import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../engine/ntb_markup.dart';
import '../../models/ntb_ast_node.dart';
import '../../models/player_profile.dart';
import '../../providers/auth_store_provider.dart';
import '../../services/haptics_service.dart';

/// The choice panel (round 6): a `#121212` terminal whose top edge is
/// scooped into a concave notch at dead centre, the player's avatar
/// (photo or initial) seated in the scoop — the avatar exists only
/// here, only while a choice is pending. Options are plain rounded
/// blocks below it; premium ones carry lock + accent cost at right.
class ChoiceDrawer extends StatelessWidget {
  const ChoiceDrawer({
    required this.options,
    required this.economy,
    required this.onSelected,
    this.busyChoiceId,
    this.profile = const PlayerProfile(),
    this.playerAccent,
    super.key,
  });

  final List<NtbNode> options;
  final PlayerEconomyState economy;
  final ValueChanged<NtbNode> onSelected;
  final String? busyChoiceId;

  /// The player's identity: their portrait (or initial) anchors the seam.
  final PlayerProfile profile;

  /// The player's accent (ThemeNotifier via the OS provider), used for
  /// locked-choice costs. Null keeps the legacy tide fallback.
  final Color? playerAccent;

  @override
  Widget build(BuildContext context) {
    final Color accent = playerAccent ?? AppColors.accentTide;
    return Stack(
      // The avatar rises out of the panel's top notch; let it paint
      // over the feed above without being clipped.
      clipBehavior: Clip.none,
      children: <Widget>[
        ClipPath(
          clipper: const _ChoicePanelClipper(),
          child: Container(
            color: const Color(0xFF121212),
            padding: const EdgeInsets.fromLTRB(16, 44, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < options.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 8),
                  _ChoiceButton(
                    option: options[i],
                    economy: economy,
                    profile: profile,
                    accent: accent,
                    busy: busyChoiceId == options[i].param('id'),
                    onTap: () => onSelected(options[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
        // The speaker anchor: centred in the top notch, half in the
        // panel, half over the feed. It exists only in this panel.
        Positioned(
          top: -28,
          left: 0,
          right: 0,
          child: Center(
            child: _PanelAnchorAvatar(profile: profile, accent: accent),
          ),
        ),
      ],
    );
  }
}

/// The player's anchor avatar (round 6): a 56px disc seated in the
/// choice panel's top notch — `#1E1E1E` fill, 2px accent ring, soft
/// accent glow (8px blur, 30%), initial (or uploaded photo) centred.
/// Purely a visual anchor for whose turn it is; never a tap target,
/// and never shown outside the choice panel.
class _PanelAnchorAvatar extends StatelessWidget {
  const _PanelAnchorAvatar({required this.profile, required this.accent});

  final PlayerProfile profile;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final String? photoPath = profile.photoPath;
    final String? photo = photoPath != null &&
            photoPath.isNotEmpty &&
            File(photoPath).existsSync()
        ? photoPath
        : null;
    final Widget core = photo != null
        ? Image.file(
            File(photo),
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                _initialDisc(),
          )
        : _initialDisc();
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF1E1E1E),
        border: Border.all(color: accent, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.3),
            blurRadius: 8,
          ),
        ],
      ),
      child: ClipOval(child: core),
    );
  }

  Widget _initialDisc() {
    final String name = profile.playerName.trim();
    final String initial =
        name.isEmpty ? 'N' : name.substring(0, 1).toUpperCase();
    return Center(
      child: Text(
        initial,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// The choice panel's top edge (round 6): straight across, then one
/// smooth concave scoop cut DOWN into the panel at dead centre
/// (108px wide, 30px deep) for the anchor avatar to sit in. The scoop
/// reveals the feed behind the panel.
class _ChoicePanelClipper extends CustomClipper<Path> {
  const _ChoicePanelClipper();

  @override
  Path getClip(Size size) {
    final double w = size.width;
    final double h = size.height;
    final double cx = w / 2;
    const double halfWidth = 54;
    const double depth = 30;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(cx - halfWidth, 0)
      ..quadraticBezierTo(cx, 2 * depth, cx + halfWidth, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
  }

  @override
  bool shouldReclip(_ChoicePanelClipper oldClipper) => false;
}

/// One reply block (master prompt §4C): rounded rectangle, `#1C1C1E` on
/// a 1px `#333333` stroke, white 15px left-aligned. Press scales to
/// 0.98x with a light impact. Locked options carry a half-opacity lock
/// and their cost in the player's accent on the far right.
class _ChoiceButton extends StatefulWidget {
  const _ChoiceButton({
    required this.option,
    required this.economy,
    required this.profile,
    required this.accent,
    required this.onTap,
    this.busy = false,
  });

  final NtbNode option;
  final PlayerEconomyState economy;
  final PlayerProfile profile;
  final Color accent;
  final VoidCallback onTap;
  final bool busy;

  @override
  State<_ChoiceButton> createState() => _ChoiceButtonState();
}

class _ChoiceButtonState extends State<_ChoiceButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final NtbNode option = widget.option;
    final bool locked = option.name == 'choice_locked';
    final int cost = option.intParam('cost', 10);
    final bool freeWithPack = locked && widget.economy.multimediaUnlocked;
    final String unlockLabel = !StoreSkus.paidEconomyEnabled
        ? context.tr('choice.unlocked.included')
        : freeWithPack
            ? context.tr('choice.unlocked.free_pack')
            : context.l10n.tf(
                'choice.unlocked.coins',
                <String, Object?>{'cost': cost},
              );
    String resolvedText = option.param('text');
    widget.profile.interpolationTokens.forEach((String token, String value) {
      resolvedText = resolvedText.replaceAll('{$token}', value);
    });
    final String text = NtbMarkup.clean(resolvedText).replaceFirst(
      RegExp(r'^\s*\[[^\]]*\]\s*'),
      '',
    );
    final bool dimmed = locked && !freeWithPack;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.busy
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: widget.busy ? null : (_) => setState(() => _pressed = false),
      onTapCancel: widget.busy
          ? null
          : () => setState(() => _pressed = false),
      onTap: widget.busy
          ? null
          : () {
              unawaited(const HapticsService().openTap());
              widget.onTap();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF333333), width: 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    height: 1.3,
                    color: dimmed
                        ? Colors.white.withValues(alpha: 0.55)
                        : Colors.white,
                  ),
                ),
              ),
              if (widget.busy)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: widget.accent,
                  ),
                )
              else if (locked) ...<Widget>[
                const SizedBox(width: 10),
                Icon(
                  freeWithPack
                      ? Icons.workspace_premium_rounded
                      : Icons.lock_outline_rounded,
                  size: 15,
                  color: Colors.white.withValues(alpha: 0.5),
                ),
                const SizedBox(width: 6),
                Text(
                  unlockLabel,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: widget.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
