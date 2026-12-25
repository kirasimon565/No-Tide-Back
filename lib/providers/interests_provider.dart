import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Prefs keys for the three personal interests. Kept here, beside the
/// notifier that owns them, so writers and readers cannot drift apart.
const String kInterestsMoviesKey = 'interests.movies';
const String kInterestsMusicKey = 'interests.music';
const String kInterestsLoveKey = 'interests.love';

/// The three free-text interests from Customize ("Favorite movies",
/// "Favorite music", "One thing you love").
class InterestsState {
  const InterestsState({
    this.movies = '',
    this.music = '',
    this.love = '',
  });

  final String movies;
  final String music;
  final String love;
}

/// The one owner of the interests, backed by plain SharedPreferences
/// (device-local personalization text — the `accent_hex` precedent).
///
/// Customize writes through [save]; the Profile's About block watches the
/// same provider, so an edit in Customize is on the Profile the moment the
/// player comes back — no reload, no second source of truth.
class InterestsNotifier extends Notifier<InterestsState> {
  bool _loaded = false;

  @override
  InterestsState build() {
    unawaited(_load());
    return const InterestsState();
  }

  Future<void> _load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    // Customize may have seeded (or the player may already have saved)
    // while this read was in flight; a stale snapshot must not clobber it.
    if (_loaded || !ref.mounted) return;
    _loaded = true;
    state = InterestsState(
      movies: prefs.getString(kInterestsMoviesKey) ?? '',
      music: prefs.getString(kInterestsMusicKey) ?? '',
      love: prefs.getString(kInterestsLoveKey) ?? '',
    );
  }

  /// Seeded once by Customize from the controllers it hydrated out of the
  /// same prefs. Whichever of the two loads first wins; both read the same
  /// keys, so the values agree either way.
  void seedInitial(InterestsState initial) {
    if (_loaded) return;
    _loaded = true;
    state = initial;
  }

  /// Persist and publish in one step: state first (watchers rebuild this
  /// frame), then the prefs write the next launch will load from.
  Future<void> save({
    required String movies,
    required String music,
    required String love,
  }) async {
    _loaded = true;
    state = InterestsState(movies: movies, music: music, love: love);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(kInterestsMoviesKey, movies);
    await prefs.setString(kInterestsMusicKey, music);
    await prefs.setString(kInterestsLoveKey, love);
  }
}

/// Shared interests for Customize (writer) and the Profile About block
/// (reader).
final interestsProvider =
    NotifierProvider<InterestsNotifier, InterestsState>(
  InterestsNotifier.new,
);
