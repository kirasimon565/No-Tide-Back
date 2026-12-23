import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'phone_wallpaper.dart';

/// The OS dock (spec §1): frosted glass, a Home button in the player's accent
/// colour, and Back. Everything bespoke — no Material navigation bar.
class PhoneDock extends StatelessWidget {
  const PhoneDock({
    required this.accent,
    required this.onHome,
    required this.onBack,
    this.homeIsCurrent = false,
    super.key,
  });

  final Color accent;
  final VoidCallback onHome;
  final VoidCallback onBack;

  /// Home reads as the active state (accent filled) when already home.
  final bool homeIsCurrent;

  @override
  Widget build(BuildContext context) {
    return FrostedBar(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Row(
            children: <Widget>[
              _DockButton(
                icon: Icons.home_rounded,
                label: 'Home',
                color: homeIsCurrent ? accent : AppColors.textSecondary,
                filled: homeIsCurrent,
                onTap: onHome,
              ),
              const Spacer(),
              _DockButton(
                icon: Icons.arrow_back_ios_new_rounded,
                label: 'Back',
                color: AppColors.textSecondary,
                filled: false,
                onTap: onBack,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.filled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: filled ? color.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: filled ? color.withValues(alpha: 0.55) : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 7),
            Text(
              label,
              style: AppTypography.sectionTitle.copyWith(
                fontSize: 14,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
