import 'package:flutter/material.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/cast_member.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';

/// One character's dossier.
///
/// This is the *in-world* profile the player can read: how they introduce
/// themselves, what they are here for, and one line in their own voice. It
/// deliberately contains nothing the player has not been told in a thread —
/// secrets belong to the episode, not to this screen.
class CharacterProfileScreen extends StatelessWidget {
  const CharacterProfileScreen({required this.characterId, super.key});

  final String characterId;

  @override
  Widget build(BuildContext context) {
    final CastMember? member = CastDirectory.byId(characterId);
    if (member == null) {
      return Scaffold(
        backgroundColor: AppColors.bgVoid,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              ConsoleHeader(title: 'No file', onBack: () => Navigator.of(context).maybePop()),
              Expanded(
                child: Center(
                  child: Text(
                    'NO DOSSIER FOR "${characterId.toUpperCase()}"',
                    style: AppTypography.labelDim.copyWith(fontSize: 9),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final Color accent = AppColors.forCharacter(member.id);
    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // Same masthead as the player dossier: dotted band, avatar
              // straddling its edge, name and pronouns in the hand-written
              // voice. Role and age follow underneath in the console voice so
              // the file still reads as an in-world document.
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: member.name,
                  pronouns: member.pronouns,
                  avatarAsset: AssetCatalog.avatar(member.id),
                  accent: accent,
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
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 2, 20, 0),
                child: Row(
                  children: <Widget>[
                    Text(
                      member.role.toUpperCase(),
                      style: AppTypography.label.copyWith(
                        fontSize: 8.5,
                        color: accent,
                      ),
                    ),
                    if (member.age != null) ...<Widget>[
                      const SizedBox(width: 10),
                      Text(
                        'AGE ${member.age}',
                        style: AppTypography.labelDim.copyWith(fontSize: 7.5),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 40),
                  children: <Widget>[
                    if (member.tagline.isNotEmpty) ...<Widget>[
                      Text(
                        member.tagline,
                        style: AppTypography.body.copyWith(
                          fontSize: 14,
                          height: 1.55,
                          fontStyle: FontStyle.italic,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                    const SizedBox(height: 18),
                    RuleLabel('DOSSIER'),
                    const SizedBox(height: 8),
                    SlatePanel(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        member.bio,
                        style: AppTypography.body.copyWith(
                          fontSize: 13.5,
                          height: 1.62,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    if (member.voice != null) ...<Widget>[
                      const SizedBox(height: 18),
                      RuleLabel('HOW THEY TALK'),
                      const SizedBox(height: 8),
                      SlatePanel(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        color: accent.withValues(alpha: 0.07),
                        borderColor: accent.withValues(alpha: 0.35),
                        child: Text(
                          member.voice!,
                          style: AppTypography.body.copyWith(
                            fontSize: 13,
                            height: 1.55,
                            fontStyle: FontStyle.italic,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                    if (member.fields.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 18),
                      RuleLabel('RECORD'),
                      const SizedBox(height: 8),
                      SlatePanel(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: Column(
                          children: <Widget>[
                            for (int i = 0; i < member.fields.length; i++) ...<Widget>[
                              _RecordRow(field: member.fields[i], accent: accent),
                              if (i != member.fields.length - 1)
                                Container(
                                  height: 0.7,
                                  color: AppColors.divider.withValues(alpha: 0.55),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Center(
                      child: Text(
                        'WHAT IS WRITTEN HERE IS WHAT THEY TOLD YOU',
                        style: AppTypography.labelDim.copyWith(fontSize: 7, letterSpacing: 1.8),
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

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.field, required this.accent});

  final CastField field;
  final Color accent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 66,
              child: Text(
                field.label,
                style: AppTypography.labelDim.copyWith(fontSize: 7.5, color: accent),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                field.value,
                style: AppTypography.bodySmall.copyWith(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
}
