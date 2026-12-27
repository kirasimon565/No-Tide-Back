import '../../core/i18n/app_localizations.dart';
import '../../models/cast_member.dart';
import '../../models/evidence_item.dart';

/// One line in a character's "what you know" list.
///
/// Only clues the player has actually received are ever built, so the section
/// is a record of the run rather than a table of contents.
class KnownClue {
  const KnownClue({
    required this.title,
    required this.detail,
    this.evidenceId,
    this.caseNumber,
  });

  final String title;
  final String detail;

  /// Set when the clue is a filed exhibit, so the card can point at it.
  final String? evidenceId;
  final int? caseNumber;
}

/// What a dossier is allowed to say about someone at this point in the story.
///
/// The rule this file exists for: **a profile must not spoil the episode.**
/// Everything here is derived from the player's own save — the flags the script
/// has set, the exhibits they have filed, the trust the run has accumulated — so
/// the deeper lines appear when the story reaches them, never before. That is
/// what keeps the mole twist out of the cast list.
class CharacterDossier {
  const CharacterDossier({
    required this.member,
    required this.relation,
    required this.lastSeen,
    required this.wristband,
    required this.visibleBio,
    required this.moreBio,
    required this.trust,
    required this.trustWord,
    required this.known,
    required this.secretRevealed,
    required this.secretPrompt,
    required this.secretText,
  });

  final CastMember member;

  /// How they are connected to the player. True on page one, so always shown.
  final String relation;

  /// "Wing B, 00:47" — where the story last left them.
  final String lastSeen;

  /// The band colour, with what it gets them into.
  final String wristband;

  /// The two lines that always show.
  final String visibleBio;

  /// The rest, behind "read more". Empty when the bio is only that long.
  final String moreBio;

  /// -3 … +10, or null when the story does not track this person.
  final int? trust;

  /// "wary" / "steady" / "trusted" — the same number, said in a word.
  final String trustWord;

  /// Clues filed that point at this person, in the order they arrived.
  final List<KnownClue> known;

  /// True once the story has reached the locked line.
  final bool secretRevealed;

  /// The locked line's prompt: "Something she hasn't told the group."
  final String secretPrompt;

  /// The line itself once revealed; empty until then.
  final String secretText;

  /// Builds the dossier for [member] from what the run actually knows.
  static CharacterDossier of(
    CastMember member, {
    required Map<String, dynamic> flags,
    required List<EvidenceItem> evidence,
    AppLocalizations? l10n,
  }) {
    final String key = member.id;
    final Object? rawTrust = flags['trust_$key'];
    final int? trust = rawTrust is num ? rawTrust.toInt() : null;

    // The bio's first paragraph is the two lines the card shows; the rest waits
    // behind "read more", so a wall of text never greets a new player.
    final List<String> paragraphs = member.bio
        .split(RegExp(r'\n+'))
        .map((String p) => p.trim())
        .where((String p) => p.isNotEmpty)
        .toList();
    final String visible = paragraphs.isEmpty ? member.bio : paragraphs.first;
    String more = '';
    if (paragraphs.length > 1) {
      more = paragraphs.skip(1).join('\n\n');
    } else if (member.bioMore.isNotEmpty) {
      more = member.bioMore;
    }

    final Set<String> raised = <String>{
      for (final MapEntry<String, dynamic> entry in flags.entries)
        if (entry.value == true) entry.key,
    };

    return CharacterDossier(
      member: member,
      relation: member.relation,
      lastSeen: member.lastSeen,
      wristband: member.wristband,
      visibleBio: visible,
      moreBio: more,
      trust: trust,
      trustWord: trustWordFor(trust),
      known: cluesFor(key, evidence: evidence, l10n: l10n),
      secretRevealed:
          member.secretFlag.isNotEmpty && raised.contains(member.secretFlag),
      secretPrompt: member.secretPrompt,
      secretText: member.secretRevealed,
    );
  }

  /// Where the trust bar sits, 0…1.
  ///
  /// One definition, shared by the card and its test: a bar drawn from a second
  /// mapping would eventually disagree with the word next to it.
  double get trustFraction => trustFractionFor(trust);

  static double trustFractionFor(int? trust) =>
      (((trust ?? 0).clamp(-3, 10)) + 3) / 13;

  /// The one-word reading of a trust number.
  ///
  /// Deliberately qualitative: a bar that fills is a stat sheet, a word is what
  /// a person would actually tell you about someone.
  static String trustWordFor(int? trust) {
    if (trust == null) return '';
    if (trust <= 2) return 'wary';
    if (trust <= 4) return 'careful';
    if (trust <= 6) return 'steady';
    if (trust <= 8) return 'warm';
    return 'trusted';
  }

  /// The filed exhibits that point at [characterId].
  ///
  /// A clue belongs to a character when the exhibit names them in its source or
  /// its text, so the link comes from the exhibit itself rather than from a
  /// second list that could fall out of step with the script.
  static List<KnownClue> cluesFor(
    String characterId, {
    required List<EvidenceItem> evidence,
    AppLocalizations? l10n,
  }) {
    if (characterId.isEmpty) return const <KnownClue>[];
    final String needle = characterId.toLowerCase();
    return <KnownClue>[
      for (final EvidenceItem item in evidence)
        if (pointsAt(item, needle))
          KnownClue(
            title: l10n == null ? item.title : item.displayTitle(l10n),
            detail: l10n == null
                ? item.description
                : item.displayDescription(l10n),
            evidenceId: item.evidenceId,
            caseNumber: item.caseNumber > 0 ? item.caseNumber : null,
          ),
    ];
  }

  static bool pointsAt(EvidenceItem item, String needle) {
    if ((item.sourceCharacter ?? '').toLowerCase() == needle) return true;
    final String haystack =
        '${item.title} ${item.description} ${item.evidenceId}'.toLowerCase();
    return haystack.contains(needle);
  }
}
