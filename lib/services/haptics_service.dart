import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `@vibration` and biometric wristband feedback.
///
/// Every impact goes through [_guarded], which honours the Settings →
/// Sound → Vibration toggle (`vibration_enabled`, default on): with it off
/// the phone stays completely still — no hit, miss, tap or thud fires.
/// The flag is cached class-wide (one SharedPreferences read, then memory),
/// so the gate holds no matter which instance a call site holds — the
/// provider hands out a const instance and several widgets construct one
/// directly.
class HapticsService {
  const HapticsService();

  /// The Settings toggle's storage key.
  static const String enabledKey = 'vibration_enabled';

  static bool _enabled = true;
  static bool _loaded = false;
  static Future<void>? _loadFuture;

  /// How many impacts have actually been sent to the platform. Tests read
  /// this to prove the gate: enabled → vibrate() moves it; disabled → it
  /// must not move. Inert in production.
  static int impactCountForTesting = 0;

  /// The cached toggle value (true until the first load lands). Synchronous
  /// so UI can seed from it; the async load reconciles within a frame.
  static bool get isEnabled => _enabled;

  static Future<void> ensureLoaded() => _loadFuture ??= _load();

  static Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      // A setEnabled() during this read wins; never overwrite it stale.
      if (!_loaded) {
        _enabled = prefs.getBool(enabledKey) ?? true;
        _loaded = true;
      }
    } catch (_) {
      _enabled = true;
      _loaded = true;
    }
  }

  /// Persist and publish in one step: cache first (every in-flight and
  /// future call site sees it immediately), then the pref.
  static Future<void> setEnabled(bool on) async {
    _enabled = on;
    _loaded = true;
    _loadFuture ??= Future<void>.value();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, on);
    } catch (_) {
      // The cache already holds the player's choice for this session.
    }
  }

  /// The one doorway every impact passes through. The check is
  /// SYNCHRONOUS on purpose: the cache is warmed at app start (main()
  /// kicks [ensureLoaded], as does the settings provider), so by the
  /// time anything can vibrate the flag is settled — and no call site
  /// ever awaits SharedPreferences on the haptic path.
  Future<void> _guarded(Future<void> Function() action) {
    if (!_enabled) return Future<void>.value();
    return action();
  }

  Future<void> _heavy() async {
    impactCountForTesting++;
    await HapticFeedback.heavyImpact();
  }

  Future<void> _medium() async {
    impactCountForTesting++;
    await HapticFeedback.mediumImpact();
  }

  Future<void> _light() async {
    impactCountForTesting++;
    await HapticFeedback.lightImpact();
  }

  Future<void> _select() async {
    impactCountForTesting++;
    await HapticFeedback.selectionClick();
  }

  Future<void> _vibrate() async {
    impactCountForTesting++;
    await HapticFeedback.vibrate();
  }

  Future<void> vibrate(String pattern) {
    return _guarded(() async {
      switch (pattern.toLowerCase()) {
        case 'long':
          await _heavy();
          await Future<void>.delayed(const Duration(milliseconds: 140));
          await _heavy();
          return;
        case 'double':
          await _medium();
          await Future<void>.delayed(const Duration(milliseconds: 110));
          await _medium();
          return;
        case 'error' || 'alert':
          await _vibrate();
          return;
        case 'light':
          await _select();
          return;
        case 'short':
        default:
          try {
            await _medium();
          } catch (error) {
            debugPrint('HapticsService.vibrate: $error');
          }
      }
    });
  }

  /// App open (spec §1): a short, crisp tap.
  Future<void> openTap() => _guarded(_light);

  /// App close (spec §1): softer and duller than open.
  Future<void> closeThud() => _guarded(_medium);

  /// Notes checklist tick (spec §6B).
  Future<void> checkClick() => _guarded(_select);

  /// Blue bottle pickup (spec §8).
  Future<void> pickup() => _guarded(_select);

  /// Satisfying settle thud (Blue success, spec §8).
  Future<void> settleThud() => _guarded(_heavy);

  /// Wristband red-alert pulse used by the inbox status bar.
  Future<void> wristbandAlert() {
    return _guarded(() async {
      for (int i = 0; i < 3; i++) {
        await _heavy();
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    });
  }
}
