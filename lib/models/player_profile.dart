import 'package:flutter/foundation.dart';

/// Pronouns resolved from the player's chosen gender.
enum PlayerGender {
  male,
  female,
  neutral;

  static PlayerGender fromId(String? id) => switch ((id ?? '').toLowerCase()) {
        'male' || 'm' || 'he' => PlayerGender.male,
        'female' || 'f' || 'she' => PlayerGender.female,
        _ => PlayerGender.neutral,
      };

  String get pronounThey => switch (this) {
        PlayerGender.male => 'he',
        PlayerGender.female => 'she',
        PlayerGender.neutral => 'they',
      };

  String get pronounThem => switch (this) {
        PlayerGender.male => 'him',
        PlayerGender.female => 'her',
        PlayerGender.neutral => 'them',
      };

  String get pronounTheir => switch (this) {
        PlayerGender.male => 'his',
        PlayerGender.female => 'hers',
        PlayerGender.neutral => 'their',
      };

  /// {bro_sis} — the affectionate tag the island crew uses.
  String get broSis => switch (this) {
        PlayerGender.male => 'bro',
        PlayerGender.female => 'sis',
        PlayerGender.neutral => 'sib',
      };

  String get label => switch (this) {
        PlayerGender.male => 'Male',
        PlayerGender.female => 'Female',
        PlayerGender.neutral => 'Neutral',
      };

  String get pronounSummary => '$pronounThey / $pronounThem / $pronounTheir';

  /// The short form shown under a name on a dossier (`she / her`), which is
  /// what a person would actually write about themselves.
  String get shortPronouns => '$pronounThey / $pronounThem';
}

@immutable
class PlayerProfile {
  const PlayerProfile({
    this.playerName = 'Player',
    this.gender = PlayerGender.neutral,
    this.avatarIndex = 0,
    this.photoPath,
    this.bio = '',
    this.notes = '',
    this.frameInnerColor,
    this.frameGlowColor,
    this.frameRadius = 999,
  });

  final String playerName;

  /// The name is chosen once, on device registration, and is then fixed.
  ///
  /// Every line of dialogue interpolates `{player_name}`, so a rename rewrites
  /// history: the player's own replies would contradict the name the characters
  /// have been using. `'Player'` is the unset sentinel, which is why the name
  /// field is only open while the profile still carries it.
  bool get hasChosenName =>
      playerName.trim().isNotEmpty && playerName.trim() != 'Player';

  final PlayerGender gender;
  final int avatarIndex;

  /// Absolute path to the player's own photo, copied into app storage when
  /// picked. Null means "show the initial disc instead".
  final String? photoPath;

  /// A short self-written line for the profile screen.
  final String bio;

  /// The player's own case notes: where they keep the thread they are pulling
  /// on. Free text, local to the device, never shown in a chat bubble.
  ///
  /// Deprecated as a *screen*: Episode 2 moves notes into their own app
  /// (spec §4/§6), so the profile no longer edits this. The field stays so
  /// existing saves keep their text and the `updateProfileText` path remains
  /// source-compatible.
  final String notes;

  /// Avatar framing (spec §4): inner border colour (ARGB), outer glow colour
  /// (ARGB) and corner radius of the player's portrait frame. Local-only,
  /// like [photoPath]. Null colours mean "no frame ring / no glow";
  /// [frameRadius] 999 is the inherited circle.
  final int? frameInnerColor;
  final int? frameGlowColor;
  final double frameRadius;

  /// Map injected into the .ntb interpreter for `{token}` interpolation.
  Map<String, String> get interpolationTokens => <String, String>{
        'player_name': playerName,
        'player_gender': gender.name,
        'they': gender.pronounThey,
        'them': gender.pronounThem,
        'their': gender.pronounTheir,
        'bro_sis': gender.broSis,
      };

  PlayerProfile copyWith({
    String? playerName,
    PlayerGender? gender,
    int? avatarIndex,
    String? photoPath,
    bool clearPhoto = false,
    String? bio,
    String? notes,
    int? frameInnerColor,
    bool clearFrameInner = false,
    int? frameGlowColor,
    bool clearFrameGlow = false,
    double? frameRadius,
  }) =>
      PlayerProfile(
        playerName: playerName ?? this.playerName,
        gender: gender ?? this.gender,
        avatarIndex: avatarIndex ?? this.avatarIndex,
        photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
        bio: bio ?? this.bio,
        notes: notes ?? this.notes,
        frameInnerColor:
            clearFrameInner ? null : (frameInnerColor ?? this.frameInnerColor),
        frameGlowColor:
            clearFrameGlow ? null : (frameGlowColor ?? this.frameGlowColor),
        frameRadius: frameRadius ?? this.frameRadius,
      );

  /// Firestore shape: players/{uid}/profile (also mirrored on the parent doc).
  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerName': playerName,
        'playerGender': gender.name,
        'they': gender.pronounThey,
        'them': gender.pronounThem,
        'their': gender.pronounTheir,
        'broSis': gender.broSis,
        'avatarIndex': avatarIndex,
        // Local only: a file path is meaningless on another device, so it is
        // kept out of the Firestore document and re-picked per device.
        if (bio.isNotEmpty) 'bio': bio,
        if (notes.isNotEmpty) 'notes': notes,
      };

  /// Fields that are only meaningful on this device (see [toJson]).
  Map<String, dynamic> toLocalJson() => <String, dynamic>{
        ...toJson(),
        if (photoPath != null) 'photoPath': photoPath,
        if (frameInnerColor != null) 'frameInnerColor': frameInnerColor,
        if (frameGlowColor != null) 'frameGlowColor': frameGlowColor,
        'frameRadius': frameRadius,
      };

  factory PlayerProfile.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PlayerProfile();
    return PlayerProfile(
      playerName: (json['playerName'] as String?) ?? 'Player',
      gender: PlayerGender.fromId(json['playerGender'] as String?),
      avatarIndex: (json['avatarIndex'] as num?)?.toInt() ?? 0,
      photoPath: json['photoPath'] as String?,
      bio: (json['bio'] as String?) ?? '',
      notes: (json['notes'] as String?) ?? '',
      frameInnerColor: (json['frameInnerColor'] as num?)?.toInt(),
      frameGlowColor: (json['frameGlowColor'] as num?)?.toInt(),
      frameRadius: (json['frameRadius'] as num?)?.toDouble() ?? 999,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerProfile &&
      other.playerName == playerName &&
      other.gender == gender &&
      other.avatarIndex == avatarIndex &&
      other.photoPath == photoPath &&
      other.bio == bio &&
      other.notes == notes &&
      other.frameInnerColor == frameInnerColor &&
      other.frameGlowColor == frameGlowColor &&
      other.frameRadius == frameRadius;

  @override
  int get hashCode => Object.hash(playerName, gender, avatarIndex, photoPath, bio,
      notes, frameInnerColor, frameGlowColor, frameRadius);
}
