import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/constants/character_dossier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/cast_member.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';

/// One character's dossier — the page the player keeps on someone.
///
/// What it holds, and why each thing is here:
///
///  * **how they are connected to you.** Nothing said Beatrice was your cousin
///    or Maya your oldest friend, and those are the relationships the later
///    betrayals are built on.
///  * **two lines of them, then "read more".** The bio used to arrive as a wall
///    of text; the best line in it ("jokes first, understands second") is now
///    the first thing on the card, and the rest is one tap away.
///  * **a trust word.** The game already tracks `trust_*` for every choice; a
///    profile that never mentions it makes those choices feel cosmetic.
///  * **what you know.** The clues already filed that point at this person, so
///    the suspect funnel can be followed without a notebook.
///  * **last seen and the wristband colour.** A time, a wing and a band colour
///    are what a missing-person notice looks like, and Jessica's disappearance
///    lands harder once you have been reading hers all night.
///  * **one locked line.** "Something she hasn't told the group." It opens when
///    the story reaches it — never bought with coins.
///
/// And the rule over all of it: nothing here spoils the episode. Every revealed
/// line is gated on the script's own flags (see [CharacterDossier]).
class CharacterProfileScreen extends ConsumerStatefulWidget {
  const CharacterProfileScreen({required this.characterId, super.key});

  final String characterId;

  @override
  ConsumerState<CharacterProfileScreen> createState() =>
      _CharacterProfileScreenState();
}

class _CharacterProfileScreenState
    extends ConsumerState<CharacterProfileScreen> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final CastMember? member = CastDirectory.byId(widget.characterId);
    if (member == null) {
      return _NoFile(characterId: widget.characterId);
    }

    final GameScreenState game = ref.watch(gameStateProvider);
    final CharacterDossier dossier = CharacterDossier.of(
      member,
      // The save's variable map is the run: `trust_*` and every script flag
      // the story has raised so far. Nothing is guessed from the profile.
      flags: game.save?.variables ?? const <String, dynamic>{},
      evidence: game.evidence,
    );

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
                      const SizedBox(height: 10),
                    ],

                    // Who they are to *you*, under the name — the thing the
                    // betrayals depend on a new player already knowing.
                    if (dossier.relation.isNotEmpty)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(
                            Icons.link_rounded,
                            size: 14,
                            color: AppColors.accentTide,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              dossier.relation,
                              style: AppTypography.scriptCaption.copyWith(
                                fontSize: 16,
                                height: 1.35,
                                color: AppColors.accentTide,
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 18),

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

                    // Last seen / wristband: the two facts that make a dossier
                    // a dossier rather than a bio.
                    if (dossier.lastSeen.isNotEmpty || dossier.wristband.isNotEmpty)
                      ...<Widget>[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 18,
                          runSpacing: 6,
                          children: <Widget>[
                            if (dossier.lastSeen.isNotEmpty)
                              _Margin(
                                icon: Icons.place_outlined,
                                text: 'last seen ${dossier.lastSeen}',
                              ),
                            if (dossier.wristband.isNotEmpty)
                              _Margin(
                                icon: Icons.circle_outlined,
                                text: 'wristband ${dossier.wristband}',
                              ),
                          ],
                        ),
                      ],

                    // The trust the story has been keeping all along, said as a
                    // word rather than a stat.
                    if (dossier.trustWord.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      _TrustLine(
                        word: dossier.trustWord,
                        value: dossier.trust ?? 0,
                        accent: accent,
                      ),
                    ],

                    const SizedBox(height: 18),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 20),

                    // Two lines, then the rest on request.
                    Text(dossier.visibleBio, style: AppTypography.scriptBody),
                    if (dossier.moreBio.isNotEmpty) ...<Widget>[
                      if (_expanded) ...<Widget>[
                        const SizedBox(height: 14),
                        Text(dossier.moreBio, style: AppTypography.scriptBody),
                      ],
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: () => setState(() => _expanded = !_expanded),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            _expanded ? 'read less' : 'read more',
                            style: AppTypography.scriptCaption.copyWith(
                              fontSize: 16,
                              color: AppColors.accentTide,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (extras.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 26),
                      _FieldNotes(fields: extras, accent: accent),
                    ],

                    // What the player has actually learned about this person.
                    if (dossier.known.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 30),
                      _SectionHeading(
                        heading: 'What you know',
                        kicker: 'from the case file',
                      ),
                      const SizedBox(height: 12),
                      for (final KnownClue clue in dossier.known)
                        _ClueLine(clue: clue, accent: accent),
                    ],

                    // The one line the story has not given up yet.
                    if (dossier.secretPrompt.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 26),
                      _LockedLine(dossier: dossier, accent: accent),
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
    // note below, so nothing is printed twice. Abigail's job used to appear
    // twice — hers is the role itself, so it is skipped here by value as well
    // as by label.
    final String roleText = member.role.trim().toLowerCase();
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label != 'ROLE' && label != 'BASED') continue;
      if (field.value.trim().toLowerCase() == roleText) continue;
      line.write(' ${_endSentence(field.value)}');
    }
    return line.toString();
  }

  /// The fields beyond the two folded into the opening line.
  ///
  /// Kept as a separate list so the sentence and the margin notes cannot drift.
  List<CastField> _extras(CastMember member) {
    final String roleText = member.role.trim().toLowerCase();
    final List<CastField> out = <CastField>[];
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label == 'ROLE' || label == 'BASED') continue;
      if (field.value.trim().toLowerCase() == roleText) continue;
      out.add(field);
    }
    return out;
  }

  String _lowerFirst(String value) =>
      value.isEmpty ? value : value[0].toLowerCase() + value.substring(1);

  String _endSentence(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return trimmed;
    const String ends = '.!?';
    return ends.contains(trimmed[trimmed.length - 1]) ? trimmed : '$trimmed.';
  }
}

/// A small fact in the margin: "last seen …", "wristband …".
class _Margin extends StatelessWidget {
  const _Margin({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 12, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        // A Wrap child can still be wider than the narrowest phones; letting
        // the text shrink is what keeps a long "last seen" from overflowing.
        Flexible(
          child: Text(
            text,
            style: AppTypography.scriptCaption.copyWith(fontSize: 14),
          ),
        ),
      ],
    );
  }
}

/// The trust the story has been tracking, said as a word.
class _TrustLine extends StatelessWidget {
  const _TrustLine({
    required this.word,
    required this.value,
    required this.accent,
  });

  final String word;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    // -3 … +10 across the width. Subtle on purpose: a bar that screams is a
    // stat sheet, one that whispers is a hunch. The geometry lives on the
    // dossier so the word and the bar cannot drift apart.
    final double fill =
        CharacterDossier.trustFractionFor(value).clamp(0.0, 1.0);
    return Row(
      children: <Widget>[
        Text(
          'trust',
          style: AppTypography.scriptCaption.copyWith(fontSize: 13),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Container(
              height: 3,
              color: AppColors.divider.withValues(alpha: 0.5),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fill,
                child: ColoredBox(color: accent.withValues(alpha: 0.8)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          word,
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 15,
            color: accent,
          ),
        ),
      ],
    );
  }
}

/// One clue, as the case file holds it.
class _ClueLine extends StatelessWidget {
  const _ClueLine({required this.clue, required this.accent});

  final KnownClue clue;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Icon(Icons.adjust_rounded, size: 11, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  clue.caseNumber == null
                      ? clue.title
                      : '${clue.title}  ·  evidence #${clue.caseNumber!.toString().padLeft(2, '0')}',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  clue.detail,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one thing this person has not told you yet.
///
/// It opens when the script raises its flag. It is never sold: a line the player
/// needs in order to follow the story cannot be a product.
class _LockedLine extends StatelessWidget {
  const _LockedLine({required this.dossier, required this.accent});

  final CharacterDossier dossier;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final bool open = dossier.secretRevealed && dossier.secretText.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard.withValues(alpha: 0.55),
        border: Border(
          left: BorderSide(
            color: (open ? accent : AppColors.divider).withValues(alpha: 0.8),
            width: 1.6,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                open ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                size: 13,
                color: open ? accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  open ? dossier.secretPrompt : dossier.secretPrompt,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    color: open ? accent : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            open
                ? dossier.secretText
                : 'still locked — the story has not reached this yet.',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 17,
              height: 1.38,
              color: open ? AppColors.textPrimary : AppColors.textSecondary,
              fontStyle: open ? FontStyle.normal : FontStyle.italic,
            ),
          ),
        ],
      ),
    );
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
