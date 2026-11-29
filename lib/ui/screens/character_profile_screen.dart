import 'package:flutter/material.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/cast_member.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';

/// One character's dossier — the page the player keeps on someone.
///
/// Three things only: who they are (role, age, one line), what they have told
/// you about themselves (the bio), and how they talk. Everything else the old
/// version carried — a RECORD table of role/based/then/now rows, a graded
/// panel sweep — read like an HR file and made reading anyone a chore. The
/// prose is set in the hand-written face so the page reads like notes, not a
/// database row.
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
              ConsoleHeader(
                title: 'No file',
                onBack: () => Navigator.of(context).maybePop(),
              ),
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
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 4, 26, 44),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            member.role.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(
                              fontSize: 8.5,
                              color: accent,
                            ),
                          ),
                        ),
                        if (member.age != null) ...<Widget>[
                          const SizedBox(width: 12),
                          Text(
                            'AGE ${member.age}',
                            style: AppTypography.labelDim.copyWith(fontSize: 7.5),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (member.tagline.isNotEmpty)
                      Text(
                        member.tagline,
                        style: AppTypography.scriptBody.copyWith(
                          fontSize: 24,
                          height: 1.25,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    const SizedBox(height: 26),
                    Container(height: 1, color: AppColors.divider.withValues(alpha: 0.5)),
                    const SizedBox(height: 18),
                    Text(
                      member.bio,
                      style: AppTypography.scriptBody,
                    ),
                    if (member.voice != null && member.voice!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 30),
                      Text(
                        'How they talk',
                        style: AppTypography.scriptHeading.copyWith(fontSize: 22),
                      ),
                      const SizedBox(height: 4),
                      Container(height: 1, color: AppColors.divider.withValues(alpha: 0.5)),
                      const SizedBox(height: 14),
                      Text(
                        member.voice!,
                        style: AppTypography.scriptBody.copyWith(
                          fontSize: 21,
                          color: accent,
                        ),
                      ),
                    ],
                    const SizedBox(height: 34),
                    Text(
                      'What is written here is what they told you.',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 15),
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
