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
/// Four things only: who they are (role, age), how they describe themselves (the
/// line under the name), what they have told you (the bio), and how they talk.
///
/// The page used to also carry a RECORD table of ROLE / BASED / THEN / NOW rows
/// and a graded panel sweep. Between them the screen read like an HR file: four
/// small print labels stacked over a paragraph nobody had room to read. Those
/// facts are now a sentence — "scientist, 27. Lab lead, contract hire. Based in
/// Wing A, third bench." — because they are the kind of thing one person writes
/// about another, not the kind of thing a database prints. The cast still keeps
/// them in [CastMember.fields]; they are just prose here.
class CharacterProfileScreen extends StatelessWidget {
  const CharacterProfileScreen({required this.characterId, super.key});

  final String characterId;

  @override
  Widget build(BuildContext context) {
    final CastMember? member = CastDirectory.byId(characterId);
    if (member == null) {
      return _NoFile(characterId: characterId);
    }

    final Color accent = AppColors.forCharacter(member.id);
    final String opening = _openingLine(member);
    final List<CastField> extras = _extras(member);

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
                    // The line they would put on their own profile, before any
                    // of the facts.
                    if (member.tagline.isNotEmpty) ...<Widget>[
                      Text(
                        member.tagline,
                        style: AppTypography.scriptBody.copyWith(
                          fontSize: 24,
                          height: 1.28,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],

                    // Role and age, written as a line rather than a row of
                    // small caps labels.
                    Text(
                      opening,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 16,
                        height: 1.4,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 20),

                    Text(member.bio, style: AppTypography.scriptBody),

                    if (extras.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 26),
                      _FieldNotes(fields: extras, accent: accent),
                    ],

                    if (member.voice != null && member.voice!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 30),
                      _SectionHeading(
                        heading: 'How they talk',
                        kicker: 'in their own words',
                      ),
                      const SizedBox(height: 12),
                      // The quote is theirs, so it is set in their colour and
                      // indented like a note in the margin.
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Container(
                          padding: const EdgeInsets.only(left: 14),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: accent.withValues(alpha: 0.55),
                                width: 1.4,
                              ),
                            ),
                          ),
                          child: Text(
                            member.voice!,
                            style: AppTypography.scriptBody.copyWith(
                              fontSize: 21,
                              height: 1.34,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 34),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.35),
                    ),
                    const SizedBox(height: 10),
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

  /// `scientist, 27. Lab lead, contract hire. Based in Wing A, third bench.`
  ///
  /// The role arrives already capitalised (`Scientist`), so it is lowered to sit
  /// inside the sentence. Everything after the role is the pair of facts that
  /// used to be the RECORD table's first two rows.
  String _openingLine(CastMember member) {
    final StringBuffer line = StringBuffer();
    final String role = member.role.trim();
    line.write(role.isEmpty ? 'no role on file' : _lowerFirst(role));
    if (member.age != null) line.write(', ${member.age}');
    line.write('.');
    // Only the two fields folded in here; everything else is set as a margin
    // note below, so nothing is printed twice.
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label != 'ROLE' && label != 'BASED') continue;
      line.write(' ${_endSentence(field.value)}');
    }
    return line.toString();
  }

  /// The fields beyond the two folded into the opening line.
  ///
  /// Kept as a separate list so the sentence and the margin notes cannot drift.
  List<CastField> _extras(CastMember member) {
    final List<CastField> out = <CastField>[];
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label == 'ROLE' || label == 'BASED') continue;
      out.add(field);
    }
    return out;
  }

  String _lowerFirst(String value) =>
      value.isEmpty ? value : value[0].toLowerCase() + value.substring(1);

  String _titleCase(String value) {
    final String lower = value.toLowerCase();
    return lower.isEmpty ? lower : lower[0].toUpperCase() + lower.substring(1);
  }

  String _endSentence(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return trimmed;
    const String ends = '.!?';
    return ends.contains(trimmed[trimmed.length - 1]) ? trimmed : '$trimmed.';
  }
}

/// The page for a character id the cast does not know.
///
/// It still has to look like the rest of the game — a player who taps a broken
/// thread should see a missing file, not a console error.
class _NoFile extends StatelessWidget {
  const _NoFile({required this.characterId});

  final String characterId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: 'No file',
                  pronouns: '',
                  initials: '?',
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
                    Text(
                      'Nobody on the island answers to '
                      '"${characterId.replaceAll('_', ' ')}".',
                      style: AppTypography.scriptBody.copyWith(
                        fontSize: 22,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Whoever this is, they were never in the group chat. '
                      'The thread may be older than the dossier.',
                      style: AppTypography.scriptBody.copyWith(fontSize: 18),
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

/// A short heading with a line of hand-written context above it.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.heading, required this.kicker});

  final String heading;
  final String kicker;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(kicker, style: AppTypography.scriptCaption.copyWith(fontSize: 14)),
        const SizedBox(height: 2),
        Text(
          heading,
          style: AppTypography.scriptHeading.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 6),
        Container(
          height: 1,
          color: AppColors.divider.withValues(alpha: 0.5),
        ),
      ],
    );
  }
}

/// THEN / NOW / anything else the cast file carries, as ruled margin lines.
class _FieldNotes extends StatelessWidget {
  const _FieldNotes({required this.fields, required this.accent});

  final List<CastField> fields;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final CastField field in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // The label sits in the margin, the way a note is annotated.
                SizedBox(
                  width: 62,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      field.label.toLowerCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 14,
                        color: accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    field.value,
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 18,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
