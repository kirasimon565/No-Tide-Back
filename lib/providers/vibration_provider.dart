import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/haptics_service.dart';

/// The Settings → Sound → Vibration toggle's UI state.
///
/// The service owns the truth (a class-wide cache over the
/// `vibration_enabled` pref, default on — every haptic call site in the app
/// checks it); this notifier mirrors it for the switch and writes through
/// [HapticsService.setEnabled], so the row the player taps and the gate the
/// phone obeys can never disagree.
class VibrationNotifier extends Notifier<bool> {
  @override
  bool build() {
    unawaited(_load());
    return HapticsService.isEnabled;
  }

  Future<void> _load() async {
    await HapticsService.ensureLoaded();
    if (!ref.mounted) return;
    state = HapticsService.isEnabled;
  }

  Future<void> setEnabled(bool on) async {
    state = on;
    await HapticsService.setEnabled(on);
  }
}

final vibrationEnabledProvider =
    NotifierProvider<VibrationNotifier, bool>(VibrationNotifier.new);
