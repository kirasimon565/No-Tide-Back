import 'package:flutter/foundation.dart';

/// One line of a character's dossier.
///
/// The profile screen renders these as labelled rows, so a bio reads like a
/// real file rather than a paragraph: ROLE, BASED, THEN, NOW, HANDLE.
@immutable
class CastField {
  const CastField(this.label, this.value);

  final String label;
  final String value;
}

/// A member of the island crew, as the player can see them.
///
/// Everything here is *public* to the player — the things someone would put on
/// a profile, not the secrets the episode reveals. Suspicion stays in the chat.
@immutable
class CastMember {
  const CastMember({
    required this.id,
    required this.name,
    required this.role,
    required this.tagline,
    required this.bio,
    required this.fields,
    this.pronouns = '',
    this.age,
    this.voice,
    this.isHome = false,
    this.relation = '',
    this.lastSeen = '',
    this.wristband = '',
    this.bioMore = '',
    this.secretPrompt = '',
    this.secretFlag = '',
    this.secretRevealed = '',
  });

  /// Matches the `character=` ids in the `.ntb` scripts (`jessica`, `kai`, …).
  final String id;
  final String name;

  /// One-line job, e.g. `Scientist`.
  final String role;

  /// The line under the name on the card — how they'd describe themselves.
  final String tagline;

  /// Three or four sentences, written the way that character writes.
  final String bio;

  final List<CastField> fields;
  final String pronouns;
  final String? age;

  /// How they sound in the group chat. Shown as a quote, in their voice.
  final String? voice;

  /// Mom and Chloe are not on the island; they get their own section.
  final bool isHome;

  // ---------------------------------------------------------------------------
  // What the dossier adds once the story needs it.
  // ---------------------------------------------------------------------------

  /// How this person is connected to *you*: "your cousin", "your oldest
  /// friend". One line under the name.
  ///
  /// The betrayals only land if the player knows the relationship before it
  /// breaks, and until now nothing in the app said Beatrice was family.
  final String relation;

  /// Where and when they were last seen: "Wing B, 00:47".
  ///
  /// Untimed for people off the island. The island setting does the work: a
  /// time and a wing is what a missing-person notice looks like, and Jessica's
  /// disappearance reads as real once you have been reading hers all night.
  final String lastSeen;

  /// The colour of the site wristband. Also a quiet cheat sheet: the group is
  /// split by band colour, and the player can notice who is where.
  final String wristband;

  /// Everything under the first two lines of [bio]. The card shows two lines
  /// and a "read more" that opens this; the character bible's best line has to
  /// be in the first two, which is why the bios are ordered for it.
  final String bioMore;

  /// The first thing this character has not told you yet.
  ///
  /// Shown as a locked line — "Something she hasn't told the group" — and
  /// replaced with the actual text once the episode reaches it. Never purchased:
  /// it is story, not product.
  final String secretPrompt;

  /// The script flag that unlocks [secretPrompt]'s text.
  final String secretFlag;

  /// What that line becomes once [secretFlag] is true.
  final String secretRevealed;

  /// Stable key for the dossier's accent colour.
  String get accentKey => id;
}
