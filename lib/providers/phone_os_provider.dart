import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/phone_os.dart';
import '../models/player_note.dart';
import '../services/local_store.dart';

/// Device-local Phone OS preferences (spec §1/§4/§6/§10.3).
///
/// Everything here is a *device* preference, not story state: the accent
/// colour, the wallpaper (and which paid ones were bought), the custom
/// wallpaper file, the battery fiction, the player's notes and the Blue
/// beaker. It therefore lives in the app-wide flags map, which
/// [LocalStore] deliberately does not park per account — swapping Google
/// accounts must not recolour the phone or lose the notes written on it.
///
/// All writes go through one read-modify-write helper because flags are a
/// single JSON map; concurrent writers would otherwise clobber each other
/// (the same reason [LocalStore.setFlags] serialises).
@immutable
class PhoneOsState {
  const PhoneOsState({
    this.accent = HsvAccent.tideDefault,
    this.frameInner,
    this.frameGlow,
    this.frameCorners = 'circle',
    this.wallpaperId = 'cliff',
    this.ownedWallpaperIds = const <String>{},
    this.customWallpaperPath,
    this.batteryLevel = 100,
    this.notes = const <PlayerNote>[],
    this.blueMix = const <String, double>{},
    this.bluePours = 0,
    this.blueReactionNotified = false,
    this.navStack = '',
  });

  final HsvAccent accent;

  /// Portrait frame (round 13): the player's own avatar ring/glow/corner
  /// choices, device-local like the accent. [frameInner]/[frameGlow] are
  /// ARGB ints (null = none); [frameCorners] is 'circle' | 'soft' |
  /// 'squared'. Applied to the profile avatar and the Home disc.
  final int? frameInner;
  final int? frameGlow;
  final String frameCorners;

  /// Corner radius for [frameCorners]: circle is the inherited 999 disc.
  double get frameRadius => switch (frameCorners) {
        'soft' => 22,
        'squared' => 8,
        _ => 999,
      };

  final String wallpaperId;

  /// Paid wallpapers already bought (25 coins each, spec §1).
  final Set<String> ownedWallpaperIds;

  /// A gallery image the player chose. Non-null wins over [wallpaperId].
  final String? customWallpaperPath;

  /// Starts at 100, drains 1% per 4 real minutes (spec §1).
  final int batteryLevel;

  final List<PlayerNote> notes;

  /// Blue beaker contents: bottle id → volume share 0…1 of a full beaker.
  final Map<String, double> blueMix;
  final int bluePours;
  final bool blueReactionNotified;

  /// Serialised OS navigation stack (`home|inbox|chat:dm_kai|…`), written by
  /// the route observer and replayed by Home on entry so a killed app
  /// resumes on the screen it died on (spec §10.3).
  final String navStack;

  Color get accentColor => accent.toColor();

  WallpaperDef get wallpaper => WallpaperDef.byId(wallpaperId);
  bool get hasCustomWallpaper => customWallpaperPath != null && customWallpaperPath!.isNotEmpty;

  bool ownsWallpaper(String id) {
    final WallpaperDef def = WallpaperDef.byId(id);
    return !def.isPaid || ownedWallpaperIds.contains(id);
  }

  PhoneOsState copyWith({
    HsvAccent? accent,
    int? frameInner,
    bool clearFrameInner = false,
    int? frameGlow,
    bool clearFrameGlow = false,
    String? frameCorners,
    String? wallpaperId,
    Set<String>? ownedWallpaperIds,
    String? customWallpaperPath,
    bool clearCustomWallpaper = false,
    int? batteryLevel,
    List<PlayerNote>? notes,
    Map<String, double>? blueMix,
    int? bluePours,
    bool? blueReactionNotified,
    String? navStack,
  }) =>
      PhoneOsState(
        accent: accent ?? this.accent,
        frameInner: clearFrameInner ? null : (frameInner ?? this.frameInner),
        frameGlow: clearFrameGlow ? null : (frameGlow ?? this.frameGlow),
        frameCorners: frameCorners ?? this.frameCorners,
        wallpaperId: wallpaperId ?? this.wallpaperId,
        ownedWallpaperIds: ownedWallpaperIds ?? this.ownedWallpaperIds,
        customWallpaperPath:
            clearCustomWallpaper ? null : (customWallpaperPath ?? this.customWallpaperPath),
        batteryLevel: batteryLevel ?? this.batteryLevel,
        notes: notes ?? this.notes,
        blueMix: blueMix ?? this.blueMix,
        bluePours: bluePours ?? this.bluePours,
        blueReactionNotified: blueReactionNotified ?? this.blueReactionNotified,
        navStack: navStack ?? this.navStack,
      );
}

class PhoneOsNotifier extends Notifier<PhoneOsState> {
  Timer? _batteryTimer;
  Future<void> _writeTail = Future<void>.value();

  static const String _kAccent = 'phoneos.accent';
  static const String _kFrameInner = 'phoneos.frameInner';
  static const String _kFrameGlow = 'phoneos.frameGlow';
  static const String _kFrameCorners = 'phoneos.frameCorners';
  static const String _kWallpaper = 'phoneos.wallpaper';
  static const String _kOwned = 'phoneos.wallpapersOwned';
  static const String _kCustom = 'phoneos.wallpaperCustom';
  static const String _kBattery = 'phoneos.battery';
  static const String _kBatteryAt = 'phoneos.batteryAtMillis';
  static const String _kNotes = 'phoneos.notes';
  static const String _kBlueMix = 'phoneos.blueMix';
  static const String _kBluePours = 'phoneos.bluePours';
  static const String _kBlueNotified = 'phoneos.blueNotified';
  static const String _kNavStack = 'phoneos.navStack';

  @override
  PhoneOsState build() {
    final LocalStore? store = LocalStore.instance;
    PhoneOsState initial = const PhoneOsState();
    if (store != null) {
      final Map<String, dynamic> flags = store.readFlags();
      final Object? custom = flags[_kCustom];
      // Battery resumes where the fiction left it: stored level minus whole
      // 4-minute drains elapsed since it was stamped.
      int battery = (flags[_kBattery] as num?)?.toInt() ?? 100;
      final int? stampedAt = (flags[_kBatteryAt] as num?)?.toInt();
      if (stampedAt != null) {
        battery = HsvAccent.batteryAfter(
          battery,
          DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(stampedAt)),
        );
      }
      final List<PlayerNote> notes = <PlayerNote>[];
      final Object? rawNotes = flags[_kNotes];
      if (rawNotes is List) {
        for (final Object? raw in rawNotes) {
          if (raw is Map) {
            notes.add(PlayerNote.fromJson(
              raw.map((Object? k, Object? v) => MapEntry<String, dynamic>(k.toString(), v)),
            ));
          }
        }
      }
      final Map<String, double> mix = <String, double>{};
      final Object? rawMix = flags[_kBlueMix];
      if (rawMix is Map) {
        rawMix.forEach((Object? k, Object? v) {
          if (v is num) mix[k.toString()] = v.toDouble();
        });
      }
      initial = PhoneOsState(
        accent: HsvAccent.fromJson(
          (flags[_kAccent] as Map?)?.cast<dynamic, dynamic>(),
        ),
        frameInner: (flags[_kFrameInner] as num?)?.toInt(),
        frameGlow: (flags[_kFrameGlow] as num?)?.toInt(),
        frameCorners: (flags[_kFrameCorners] as String?) ?? 'circle',
        wallpaperId: (flags[_kWallpaper] as String?) ?? 'cliff',
        ownedWallpaperIds: <String>{
          for (final Object? id in (flags[_kOwned] as List?) ?? const <Object?>[])
            if (id is String) id,
        },
        customWallpaperPath: custom is String && custom.isNotEmpty ? custom : null,
        batteryLevel: battery.clamp(0, 100).toInt(),
        notes: notes,
        blueMix: mix,
        bluePours: (flags[_kBluePours] as num?)?.toInt() ?? 0,
        blueReactionNotified: (flags[_kBlueNotified] as bool?) ?? false,
        navStack: (flags[_kNavStack] as String?) ?? '',
      );
    }
    // One drain tick for the life of the provider; disposed providers cancel.
    _batteryTimer = Timer.periodic(const Duration(minutes: 4), (_) {
      if (state.batteryLevel <= 0) return;
      state = state.copyWith(batteryLevel: state.batteryLevel - 1);
      _persist(<String, Object?>{
        _kBattery: state.batteryLevel,
        _kBatteryAt: DateTime.now().millisecondsSinceEpoch,
      });
    });
    ref.onDispose(() => _batteryTimer?.cancel());
    return initial;
  }

  /// Serialised flags write (see class doc).
  Future<void> _persist(Map<String, Object?> values) {
    final Future<void> previous = _writeTail;
    final Completer<void> done = Completer<void>();
    _writeTail = done.future;
    return () async {
      try {
        await previous.catchError((Object _) {});
        final LocalStore? store = LocalStore.instance;
        if (store != null) await store.setFlags(values);
      } catch (error) {
        debugPrint('PhoneOsNotifier persist: $error');
      } finally {
        if (!done.isCompleted) done.complete();
      }
    }();
  }

  // ------------------------------------------------------------- accent (§4)
  void setAccent(HsvAccent accent) {
    state = state.copyWith(accent: accent);
    unawaited(_persist(<String, Object?>{_kAccent: accent.toJson()}));
  }

  // ------------------------------------------------------- portrait frame
  void setFrameInner(int? value) {
    state = state.copyWith(
      frameInner: value,
      clearFrameInner: value == null,
    );
    unawaited(_persist(<String, Object?>{_kFrameInner: value}));
  }

  void setFrameGlow(int? value) {
    state = state.copyWith(
      frameGlow: value,
      clearFrameGlow: value == null,
    );
    unawaited(_persist(<String, Object?>{_kFrameGlow: value}));
  }

  void setFrameCorners(String value) {
    state = state.copyWith(frameCorners: value);
    unawaited(_persist(<String, Object?>{_kFrameCorners: value}));
  }

  /// Leave-and-resume (spec §10.3): persist the serialised OS navigation
  /// stack the route observer maintains. Called on every tracked push/pop.
  void saveNavStack(String stack) {
    if (stack == state.navStack) return;
    state = state.copyWith(navStack: stack);
    unawaited(_persist(<String, Object?>{_kNavStack: stack}));
  }

  // ---------------------------------------------------------- wallpaper (§1)
  void selectWallpaper(String id) {
    state = state.copyWith(wallpaperId: id, clearCustomWallpaper: true);
    unawaited(_persist(<String, Object?>{_kWallpaper: id, _kCustom: null}));
  }

  void markWallpaperOwned(String id) {
    final Set<String> owned = <String>{...state.ownedWallpaperIds, id};
    state = state.copyWith(
        ownedWallpaperIds: owned,
        wallpaperId: id,
        clearCustomWallpaper: true,
      );
    unawaited(_persist(<String, Object?>{
      _kOwned: owned.toList(),
      _kWallpaper: id,
      _kCustom: null,
    }));
  }

  void setCustomWallpaper(String path) {
    state = state.copyWith(customWallpaperPath: path);
    unawaited(_persist(<String, Object?>{_kCustom: path}));
  }

  void clearCustomWallpaper() {
    state = state.copyWith(clearCustomWallpaper: true);
    unawaited(_persist(<String, Object?>{_kCustom: null}));
  }

  // ---------------------------------------------------------------- notes (§6)
  PlayerNote createNote() {
    final DateTime now = DateTime.now();
    final PlayerNote note = PlayerNote(
      id: 'note_${now.microsecondsSinceEpoch}',
      createdAt: now,
      updatedAt: now,
    );
    state = state.copyWith(notes: <PlayerNote>[note, ...state.notes]);
    _persistNotes();
    return note;
  }

  void saveNote(PlayerNote note) {
    final List<PlayerNote> next = <PlayerNote>[
      for (final PlayerNote n in state.notes) n.id == note.id ? note : n,
    ];
    state = state.copyWith(notes: next);
    _persistNotes();
  }

  void deleteNote(String id) {
    state = state.copyWith(
      notes: state.notes.where((PlayerNote n) => n.id != id).toList(),
    );
    _persistNotes();
  }

  /// Pinned notes first, then most recently edited (spec §6A).
  List<PlayerNote> get sortedNotes {
    final List<PlayerNote> sorted = List<PlayerNote>.of(state.notes)
      ..sort((PlayerNote a, PlayerNote b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    return sorted;
  }

  void _persistNotes() {
    unawaited(_persist(<String, Object?>{
      _kNotes: state.notes.map((PlayerNote n) => n.toJson()).toList(),
    }));
  }

  // ----------------------------------------------------------------- blue (§8)
  void setBlueMix(Map<String, double> mix, {bool countPour = true}) {
    state = state.copyWith(
      blueMix: mix,
      bluePours: countPour ? state.bluePours + 1 : state.bluePours,
    );
    unawaited(_persist(<String, Object?>{
      _kBlueMix: mix,
      _kBluePours: state.bluePours,
    }));
  }

  void markBlueReactionNotified() {
    if (state.blueReactionNotified) return;
    state = state.copyWith(blueReactionNotified: true);
    unawaited(_persist(<String, Object?>{_kBlueNotified: true}));
  }

  /// Test seam / debug: the notes payload as stored JSON.
  @visibleForTesting
  static String encodeNotes(List<PlayerNote> notes) =>
      jsonEncode(notes.map((PlayerNote n) => n.toJson()).toList());
}

final phoneOsProvider =
    NotifierProvider<PhoneOsNotifier, PhoneOsState>(PhoneOsNotifier.new);
