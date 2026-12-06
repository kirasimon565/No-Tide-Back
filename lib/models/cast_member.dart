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

  /// Stable key for the dossier's accent colour.
  String get accentKey => id;
}
