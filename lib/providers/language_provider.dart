import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n/app_localizations.dart';

/// The player's interface language (Phase 1), persisted across launches.
///
/// Mirrors `VibrationNotifier`: the stored preference is the truth, this
/// notifier mirrors it for the UI and writes through on every change, so
/// the Settings row and the app's `MaterialApp.locale` can never disagree.
/// Changing it rebuilds the whole tree instantly — no restart.
class LanguageNotifier extends Notifier<Locale> {
  static const String prefKey = 'ntb.language';

  @override
  Locale build() {
    unawaited(_load());
    // Until the preference answers, start from the device language when
    // it is one we ship; otherwise English.
    final String device =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return _fromCode(device) ?? const Locale('en');
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final Locale? stored = _fromCode(prefs.getString(prefKey));
      if (stored != null && ref.mounted) state = stored;
    } catch (_) {
      // Unreadable prefs: the device-locale default stands.
    }
  }

  Future<void> setLanguage(Locale locale) async {
    state = locale;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKey, locale.languageCode);
    } catch (_) {
      // The switch already happened in memory; a failed write only
      // costs persistence, not the change itself.
    }
  }

  static Locale? _fromCode(String? code) {
    if (code == null) return null;
    for (final Locale l in AppLocalizations.supportedLocales) {
      if (l.languageCode == code) return l;
    }
    return null;
  }
}

final languageProvider =
    NotifierProvider<LanguageNotifier, Locale>(LanguageNotifier.new);

/// The Settings → Sound → Subtitles toggle (Phase 3). Opt-in: voice
/// recordings keep their original English audio either way; this only
/// decides whether the caption line rides on top of it.
class SubtitlesNotifier extends Notifier<bool> {
  static const String prefKey = 'ntb.subtitles_enabled';

  @override
  bool build() {
    unawaited(_load());
    return false;
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (ref.mounted) state = prefs.getBool(prefKey) ?? false;
    } catch (_) {
      // Default off stands.
    }
  }

  Future<void> setEnabled(bool on) async {
    state = on;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, on);
    } catch (_) {
      // As with language: persistence failure ≠ toggle failure.
    }
  }
}

final subtitlesEnabledProvider =
    NotifierProvider<SubtitlesNotifier, bool>(SubtitlesNotifier.new);

/// What the caption pill is showing right now, if anything. Set by the
/// voice-note bubble when playback starts, cleared on pause/complete.
/// The pill itself is rendered by `NtbOverlayHost`, gated on
/// [subtitlesEnabledProvider], so toggling the setting off mid-play
/// hides it immediately.
class SubtitleCaptionNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String text) => state = text;

  void hide() {
    if (state != null) state = null;
  }
}

final subtitleCaptionProvider =
    NotifierProvider<SubtitleCaptionNotifier, String?>(
        SubtitleCaptionNotifier.new);
