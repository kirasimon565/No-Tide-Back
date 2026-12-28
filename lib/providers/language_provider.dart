import 'dart:async';

import 'package:flutter/foundation.dart';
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

  /// Test seam for the device-locale read: production leaves this null
  /// and resolves through the platform dispatcher. Widget tests cannot
  /// fake the platform dispatcher's locale portably across SDKs, so the
  /// picker test installs a German "device" here instead.
  @visibleForTesting
  static Locale Function()? deviceLocaleForTest;

  @override
  Locale build() {
    unawaited(_load());
    // Until the preference answers, start from the device language when
    // it is one we ship; otherwise English.
    final Locale device =
        deviceLocaleForTest?.call() ??
            WidgetsBinding.instance.platformDispatcher.locale;
    return _fromCode(device.languageCode) ?? const Locale('en');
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
    // The choice exists now, written or not: the first-launch picker
    // must never be offered to a player who has already chosen (see
    // [languagePreferenceProvider]). Marked after the write so the
    // picker flow — write, then splash — keeps that order.
    ref.read(languagePreferenceProvider.notifier).markChosen();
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

/// Whether the player has ever chosen a language, told apart from the
/// language itself.
///
/// `null` while the stored preference has not answered yet, `false` on a
/// fresh install (or cleared data), `true` once chosen — by the
/// first-launch picker or in Settings. The root router reads this to
/// decide picker vs. splash; [LanguageNotifier] alone cannot answer it,
/// because its first value is the device default either way.
class LanguagePreferenceNotifier extends Notifier<bool?> {
  @override
  bool? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    bool has = false;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      has = LanguageNotifier._fromCode(
            prefs.getString(LanguageNotifier.prefKey),
          ) !=
          null;
    } catch (_) {
      // Unreadable prefs read as "not chosen yet": the picker showing
      // once more costs a tap; a returning player landing on the splash
      // in the wrong language costs more.
    }
    // A choice made while this read was in flight (the picker confirming
    // on a slow first frame) wins over the stale answer.
    if (ref.mounted && state == null) state = has;
  }

  void markChosen() {
    if (state != true) state = true;
  }
}

final languagePreferenceProvider =
    NotifierProvider<LanguagePreferenceNotifier, bool?>(
        LanguagePreferenceNotifier.new);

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

/// Playback state for the caption pill: the cue list of the clip
/// that is playing and which cue the audio clock is currently
/// inside. Set by the voice-note bubble on play, advanced by the
/// player position, cleared on pause/complete/dispose. The pill
/// itself is rendered by `NtbOverlayHost`, gated on
/// [subtitlesEnabledProvider], so toggling the setting off mid-play
/// hides it immediately.
class SubtitleFrame {
  const SubtitleFrame({
    required this.clipKey,
    required this.cues,
    required this.activeIndex,
    required this.showSpeaker,
    required this.accent,
  });

  /// `subtitle.<basename>` the cues belong to — lets a bubble clear
  /// only its own captions, never another clip's.
  final String clipKey;

  final List<SubtitleCue> cues;

  final int activeIndex;

  /// True when the scene carries more than one voice: cues are
  /// prefixed with their speaker name.
  final bool showSpeaker;

  /// Speaker-tag colour (the bubble's character accent).
  final Color accent;

  SubtitleCue? get active => activeIndex >= 0 && activeIndex < cues.length
      ? cues[activeIndex]
      : null;

  SubtitleFrame copyWithActive(int index) => SubtitleFrame(
        clipKey: clipKey,
        cues: cues,
        activeIndex: index,
        showSpeaker: showSpeaker,
        accent: accent,
      );
}

class SubtitleCaptionNotifier extends Notifier<SubtitleFrame?> {
  /// Set when the owning scope is torn down. Caption cleanup can be
  /// posted past the frame (the voice bubble's dispose does exactly
  /// that), and by then the scope may already be gone — touching
  /// `state` on a disposed notifier throws. Late calls no-op instead.
  bool _disposed = false;

  @override
  SubtitleFrame? build() {
    ref.onDispose(() => _disposed = true);
    return null;
  }

  /// Begin a clip's cues at the first cue.
  void start(String clipKey, List<SubtitleCue> cues, Color accent) {
    if (_disposed) return;
    if (cues.isEmpty) {
      hide();
      return;
    }
    final Set<String?> speakers =
        cues.map((SubtitleCue c) => c.speaker).toSet();
    state = SubtitleFrame(
      clipKey: clipKey,
      cues: cues,
      activeIndex: 0,
      showSpeaker: speakers.length > 1,
      accent: accent,
    );
  }

  /// Advance to the cue covering [seconds] into the clip — the last
  /// cue whose start is at or before it. No-op when already there,
  /// so per-tick position events don't rebuild the pill.
  void advanceTo(double seconds) {
    if (_disposed) return;
    final SubtitleFrame? frame = state;
    if (frame == null) return;
    int index = 0;
    for (int i = 0; i < frame.cues.length; i++) {
      if (frame.cues[i].t <= seconds) index = i;
    }
    if (index != frame.activeIndex) state = frame.copyWithActive(index);
  }

  void hide() {
    if (_disposed) return;
    if (state != null) state = null;
  }

  /// Clear only if the showing captions belong to [clipKey].
  void hideIf(String clipKey) {
    if (_disposed) return;
    if (state?.clipKey == clipKey) state = null;
  }
}

final subtitleCaptionProvider =
    NotifierProvider<SubtitleCaptionNotifier, SubtitleFrame?>(
        SubtitleCaptionNotifier.new);
