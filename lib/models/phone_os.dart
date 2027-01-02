import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show HSVColor;

import 'package:flutter/foundation.dart';

/// Phone-OS vocabulary shared by the home screen, the inbox rows, the dossier
/// and the chat header.
///
/// Kept as pure values (no widgets, no Riverpod) so the trust banding, the
/// wallpapers and the HSV accent rules can be unit-tested without pumping a
/// screen — the same reason the story clock lives outside the widgets.

/// Trust as the *player* reads it: a colour, never a number.
///
/// Thresholds were chosen against the scale the scripts already write
/// (`trust_*` starts at 3–7 in [GameSaveStateDefaults] and `CharacterDossier`
/// maps −3…10 onto its words): ≤2 is wary enough to read as danger, ≥7 is the
/// "trusted" word, everything between is neutral ground.
enum TrustBand {
  low,
  neutral,
  high;

  static TrustBand forTrust(int? trust) {
    if (trust == null) return TrustBand.neutral;
    if (trust <= 2) return TrustBand.low;
    if (trust >= 7) return TrustBand.high;
    return TrustBand.neutral;
  }

  /// The 2px inbox rule / trust bar colour (spec §2/§4).
  Color get color => switch (this) {
        TrustBand.low => const Color(0xFFE5484D),
        TrustBand.neutral => const Color(0xFFE8B93E),
        TrustBand.high => const Color(0xFF3FB96B),
      };

  String get label => switch (this) {
        TrustBand.low => 'low',
        TrustBand.neutral => 'neutral',
        TrustBand.high => 'high',
      };
}

/// One entry in the wallpaper catalogue (spec §1).
///
/// The three free defaults are still photographs already bundled with the
/// episode; the two paid defaults are *painted* moving fog / a breathing neon
/// sign (see `AnimatedWallpaperPainter`), so an animated wallpaper costs no
/// video asset and stays a GPU canvas effect.
@immutable
class WallpaperDef {
  const WallpaperDef({
    required this.id,
    required this.label,
    this.asset,
    this.animatedKind,
    this.coinCost = 0,
  });

  final String id;
  final String label;

  /// Bundled asset for a still wallpaper; null for a painted one.
  final String? asset;

  /// Which procedural animation to paint: `fog` or `neon`.
  final String? animatedKind;

  /// 0 = free. Paid defaults cost 25 coins each (spec §1).
  final int coinCost;

  bool get isPaid => coinCost > 0;
  bool get isAnimated =>
      animatedKind != null ||
      (asset != null && asset!.endsWith('.gif'));

  static const List<WallpaperDef> catalogue = <WallpaperDef>[
    WallpaperDef(
      id: 'cliff',
      label: 'Cliff',
      asset: 'assets/images/title/bg_title_screen.png',
    ),
    WallpaperDef(
      id: 'boat',
      label: 'Ocean',
      asset: 'assets/images/photo_kai_boat_night.jpg',
    ),
    WallpaperDef(
      id: 'window',
      label: 'Fog',
      asset: 'assets/images/photo_window_abigail_back.jpg',
    ),
    WallpaperDef(
      id: 'far_light',
      label: 'Far Light',
      asset: 'assets/images/wallpaper_far_light.jpg',
    ),
    WallpaperDef(
      id: 'rain_harbor',
      label: 'Rain Harbor',
      asset: 'assets/images/wallpaper_rain_harbor.jpg',
    ),
    WallpaperDef(
      id: 'deep_chart',
      label: 'Deep Chart',
      asset: 'assets/images/wallpaper_deep_chart.jpg',
    ),
    WallpaperDef(
      id: 'fog',
      label: 'Moving fog',
      asset: 'assets/images/wallpaper_moving_fog.gif',
      coinCost: 25,
    ),
    WallpaperDef(
      id: 'neon',
      label: 'Tide neon',
      asset: 'assets/images/wallpaper_tide_neon.gif',
      coinCost: 25,
    ),
  ];

  static WallpaperDef byId(String? id) => catalogue.firstWhere(
        (WallpaperDef w) => w.id == id,
        orElse: () => catalogue.first,
      );
}

/// An HSV colour, stored as three doubles so the accent survives in
/// `SharedPreferences` without platform colour-channel surprises.
@immutable
class HsvAccent {
  const HsvAccent({required this.hue, required this.saturation, required this.value});

  /// Default: the slate-terminal cyan the game already ships with.
  static const HsvAccent tideDefault = HsvAccent(hue: 187, saturation: 0.92, value: 0.76);

  /// Hue 0…360, saturation/value 0…1.
  final double hue;
  final double saturation;
  final double value;

  Color toColor() => HSVColor.fromAHSV(
        1,
        hue.clamp(0.0, 360.0).toDouble(),
        saturation.clamp(0.0, 1.0).toDouble(),
        value.clamp(0.0, 1.0).toDouble(),
      ).toColor();

  HsvAccent copyWith({double? hue, double? saturation, double? value}) => HsvAccent(
        hue: (hue ?? this.hue).clamp(0.0, 360.0).toDouble(),
        saturation: (saturation ?? this.saturation).clamp(0.0, 1.0).toDouble(),
        value: (value ?? this.value).clamp(0.0, 1.0).toDouble(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'h': hue,
        's': saturation,
        'v': value,
      };

  factory HsvAccent.fromJson(Map<dynamic, dynamic>? json) {
    if (json == null) return tideDefault;
    return HsvAccent(
      hue: ((json['h'] as num?)?.toDouble() ?? tideDefault.hue)
          .clamp(0.0, 360.0)
          .toDouble(),
      saturation: ((json['s'] as num?)?.toDouble() ?? tideDefault.saturation)
          .clamp(0.0, 1.0)
          .toDouble(),
      value: ((json['v'] as num?)?.toDouble() ?? tideDefault.value)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
  }

  /// Battery after [elapsedMinutes] whole 4-minute drains (spec §1).
  ///
  /// Pure, so the drain rule is testable without a four-minute widget test.
  static int batteryAfter(int start, Duration elapsed) {
    final int drained = elapsed.inMinutes ~/ 4;
    return (start - drained).clamp(0, 100).toInt();
  }
}

/// Where a character was last placed by the story (`@location`, `@offline`
/// under an `@environment`, …). Drives "Last seen: Sub-Level B, 01:15 AM".
@immutable
class CharacterPresence {
  const CharacterPresence({
    required this.online,
    this.location = '',
    this.time = '',
  });

  final bool online;
  final String location;
  final String time;

  String get lastSeenLabel {
    if (location.isEmpty && time.isEmpty) return '';
    if (location.isEmpty) return time;
    if (time.isEmpty) return location;
    return '$location, $time';
  }

  CharacterPresence copyWith({bool? online, String? location, String? time}) =>
      CharacterPresence(
        online: online ?? this.online,
        location: location ?? this.location,
        time: time ?? this.time,
      );
}

/// A `@thought floating="true"` line (spec §9): rendered over whatever screen
/// is current, never written into a thread.
@immutable
class FloatingThought {
  const FloatingThought({required this.text, required this.seq});

  final String text;

  /// Generation counter: a second thought replaces the first, and the host
  /// keys its animation on this so a repeat of the same sentence replays.
  final int seq;
}
