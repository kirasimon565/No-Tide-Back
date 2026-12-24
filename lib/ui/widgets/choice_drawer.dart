import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../engine/ntb_markup.dart';
import '../../models/ntb_ast_node.dart';
import '../../models/player_profile.dart';
import '../../providers/auth_store_provider.dart';

/// The reply options (round 5 §5): plain rounded blocks floating
/// between the feed-notch avatar and the write-message anchor — no
/// panel, no prompts, nothing game-y. Premium options carry their lock
/// and cost on the right edge, cost in the player's accent. The
/// player's avatar itself lives in the feed's bottom notch (chat
/// screen), not here.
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
    return Padding(
      // Top room clears the feed-notch avatar hanging below the feed;
      // the buttons then sit between the avatar and the input anchor.
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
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
    );
  }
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
        ? 'included'
        : freeWithPack
            ? 'free with the pack'
            : '$cost coins';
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
              unawaited(HapticFeedback.lightImpact());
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
