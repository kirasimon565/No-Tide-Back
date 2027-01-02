import 'dart:async';
import 'dart:ui';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'report.dart';

/// Crash reporting, wired once at boot.
///
/// The point of this file is the *context*, not the upload. A stack trace for a
/// null dereference in a chat widget is nearly useless on its own; the same
/// trace with "scene=ep1_part3_chaos, thread=dm_maya, last fault=…" attached is
/// a fix. So every fault that already goes through [Report] is also recorded as
/// a breadcrumb here, and the player's progress is kept in a crash key that is
/// attached to anything that crashes afterwards.
///
/// What is deliberately NOT collected: message text, player name, photo, email.
/// Crash reports leave the device, and none of that is needed to fix a bug.
abstract final class Crash {
  static bool _ready = false;

  /// True once the crash handler is installed and collecting.
  static bool get isReady => _ready;

  /// Whether reports are actually leaving the device in this build. Debug builds
  /// are tagged, not silently mixed in with player crashes.
  static bool get collectsInThisBuild => !kDebugMode;

  /// Installs the global handlers without needing Firebase. `main()` calls
  /// this as its first act, before any awaited boot step: until a handler
  /// exists, Flutter's default for an unhandled error is to terminate the
  /// process — a boot hiccup (a platform-channel failure, a storage open
  /// failure) would read as "keeps stopping" on a black launch screen
  /// instead of degrading into the game. Recording is a no-op until
  /// [start] marks the reporter ready; swallowing is the point here.
  static void installHandlers() {
    FlutterError.onError = (FlutterErrorDetails details) {
      try {
        FirebaseCrashlytics.instance.recordFlutterError(details);
      } catch (_) {
        // Firebase not initialised (yet) or already gone: the handler
        // itself must never throw.
      }
      if (kDebugMode) {
        FlutterError.presentError(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordError(error, stack, reason: 'uncaught-async');
      return true;
    };
  }

  /// Installs the global handlers. Call after `Firebase.initializeApp()`.
  ///
  /// Failures here must never stop the game: an app that refuses to launch
  /// because its telemetry failed is a worse bug than the one being measured.
  static Future<void> start() async {
    try {
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
        collectsInThisBuild,
      );

      // Debug builds would otherwise bury real player crashes in QA noise.
      if (collectsInThisBuild) {
        await FirebaseCrashlytics.instance.setCustomKey('build', 'release');
      } else {
        await FirebaseCrashlytics.instance.setCustomKey('build', 'debug');
      }

      // Flutter's own errors are *not* fatal to the app, so a widget throwing
      // during build would otherwise be invisible in the field. Anything
      // thrown outside the framework (an unawaited future, a platform
      // channel callback) is marked non-fatal on purpose too: the player
      // is still in the session and what they were doing is the
      // interesting part. `main()` already installed these handlers before
      // its first await; reinstalling here just re-points them now that
      // recording is live.
      installHandlers();

      _ready = true;
      Report.log('crash reporter started (collecting: $collectsInThisBuild)');
    } catch (error) {
      // No Firebase, no crash reporting, game unaffected.
      _ready = false;
      Report.log('crash reporter unavailable: $error');
    }
  }

  /// A caught-but-wrong situation: the player is fine, something underneath is
  /// not. These are the reports that actually get bugs fixed, because they fire
  /// long before a crash does.
  static void recordError(
    Object error,
    StackTrace? stack, {
    String? reason,
    String? scene,
    String? thread,
  }) {
    lastFaultContext = reason ?? lastFaultContext;
    if (!_ready) {
      if (kDebugMode) Report.log('(not reported) $reason: $error');
      return;
    }
    unawaited(
      FirebaseCrashlytics.instance
          .recordError(
            error,
            stack,
            reason: reason,
            fatal: false,
          )
          .catchError((Object _) {}),
    );
    if (scene != null && scene.isNotEmpty) {
      unawaited(_customKey('scene', scene));
    }
    if (thread != null && thread.isNotEmpty) {
      unawaited(_customKey('thread', thread));
    }
  }

  /// A breadcrumb: a line of history attached to the *next* crash. Cheap enough
  /// to call on every scene change, and it is what turns "it froze" into "it
  /// froze entering Wing B".
  static void breadcrumb(String message) {
    if (!_ready) return;
    unawaited(
      FirebaseCrashlytics.instance
          .log(message)
          .catchError((Object _) {}),
    );
  }

  /// Progress snapshots, so a crash report says where the player actually was.
  /// Keys are bounded and contain no personal data.
  static void progress({
    String? scene,
    String? thread,
    int? evidence,
    int? turn,
  }) {
    if (!_ready) return;
    if (scene != null) unawaited(_customKey('scene', scene));
    if (thread != null) unawaited(_customKey('thread', thread));
    if (evidence != null) {
      unawaited(_customKey('evidence', evidence.toString()));
    }
    if (turn != null) unawaited(_customKey('turn', turn.toString()));
  }

  static Future<void> _customKey(String key, String value) async {
    try {
      await FirebaseCrashlytics.instance.setCustomKey(key, value);
    } catch (_) {
      // Never let telemetry raise.
    }
  }

  /// Developer-only: throws on demand so the wiring can be proven to work on a
  /// real device. Reachable only in debug builds.
  static void throwTestCrash() {
    if (!kDebugMode) return;
    FirebaseCrashlytics.instance.crash();
  }
}
