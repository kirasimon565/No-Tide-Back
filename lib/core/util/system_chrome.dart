import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Full-screen for real, on the devices that fight back.
///
/// `SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky)` is one
/// line and it is not enough on its own: Android restores the status bar on
/// resume (the game is backgrounded by a notification, a call, the in-app
/// store sheet opening a Play window), and every restore draws the phone's
/// clock and battery over the top of the game's own. So the mode is set at
/// launch and again on every resume.
///
/// Edge-to-edge matters for the second half of the same problem: with the
/// system bars hidden, `SafeArea` needs real inset values to keep the game's
/// own header clear of the camera cutout. On Android 15+ a target-SDK app is
/// drawn edge to edge whether it asked or not; saying so explicitly makes
/// older devices agree.
abstract final class NtbSystemChrome {
  /// Whether immersive mode has been requested. Tests assert on this rather
  /// than reaching into the platform channel.
  static bool immersive = false;

  /// Number of times the mode has been applied — launch plus each resume.
  /// Exposed because "it works on the first frame and breaks after a resume"
  /// is the failure this class exists to prevent, and it cannot be reproduced
  /// in a widget test.
  static int applied = 0;

  static Future<void> enterImmersive() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Nothing behind the bars: if Android does briefly show them, they should
    // be light icons on the game's dark chrome, not black on black.
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );
    immersive = true;
    applied += 1;
  }

  /// Re-applies the mode every time the app comes back to the foreground.
  ///
  /// Owns its observer for the life of the app: the caller is `main()`, which
  /// outlives every screen, so there is nothing to dispose.
  static void watchLifecycle() {
    _LifecycleWatcher.install();
  }
}

class _LifecycleWatcher with WidgetsBindingObserver {
  _LifecycleWatcher._();

  static _LifecycleWatcher? _instance;

  static void install() {
    if (_instance != null) return;
    _instance = _LifecycleWatcher._();
    WidgetsBinding.instance.addObserver(_instance!);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Deliberately not awaited: this runs on the platform's lifecycle
    // callback and nothing downstream depends on the round trip.
    unawaited(NtbSystemChrome.enterImmersive());
  }
}
