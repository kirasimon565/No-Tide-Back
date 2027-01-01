import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/util/crash.dart';
import 'core/util/system_chrome.dart';
import 'core/util/report.dart';
import 'services/audio_service.dart';
import 'services/haptics_service.dart';
import 'providers/app_providers.dart';
import 'services/isar_service.dart';

/// Entry point.
///
/// Firebase and the local mirror are opened before the first frame so the
/// studio boot screen can cross-fade straight into authenticated content
/// without a loading flicker.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Swallowing error handlers go in before ANY awaited boot step. Until
  // they exist, an unhandled boot error terminates the process (black
  // launch screen, "keeps stopping") instead of degrading; `Crash.start`
  // below only makes recording live, it must not be the first line of
  // defence. This must stay the first statement after ensureInitialized.
  Crash.installHandlers();
  // Warm the vibration gate's cache before the first frame so
  // every haptic checks a settled flag, never a pending read.
  unawaited(HapticsService.ensureLoaded());

  // Orientation/immersive are cosmetic boot steps: a platform-channel
  // failure here must never be what stops the game opening.
  try {
    await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    // Full screen: no status bar, no navigation bar, no gesture pill. The
    // phone's own clock and battery sitting on top of the game's is not a
    // cosmetic problem — the game draws a phone, and two battery icons
    // read as a bug. Re-applied on resume, because Android puts the bars
    // back.
    await NtbSystemChrome.enterImmersive();
    NtbSystemChrome.watchLifecycle();
  } catch (error) {
    Report.log('SystemChrome boot failed, continuing windowed: $error');
  }

  bool firebaseReady = false;
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
  } catch (error) {
    // The game is fully playable offline; cloud save and purchases light up
    // as soon as Firebase is available.
    Report.log('Firebase.initializeApp failed: $error');
  }

  // Rewarded ads are deliberately NOT initialized here. UMP consent is
  // gathered lazily the first time the player opens the store sheet (see
  // RewardAdService), so the horror intro never starts behind a consent
  // wall or an ads-SDK boot, and no ad is ever requested pre-consent.

  // Crash reporting starts before anything else can throw, and is awaited so a
  // crash in the first frames is still reported. It swallows its own failures:
  // no Firebase means no telemetry, not a game that will not open.
  await Crash.start();

  // The local mirror is opened before the first frame so the boot screen
  // can cross-fade, but a storage failure (corrupted prefs after an
  // upgrade, a platform-store fault — the exact population this guards is
  // returning players the update must not brick) degrades to the
  // null-store defaults instead of a black-screen death loop. Every
  // pre-runApp step is now non-fatal; nothing between here and runApp may
  // throw out of main.
  try {
    await IsarService.open();
  } catch (error) {
    Report.log('IsarService.open failed, continuing without local mirror: $error');
  }

  // Resolve the store from the *install source* before any purchase can happen.
  // Play is the only rail that can charge, so a Galaxy or Amazon install has to
  // recognise itself here — that is what lets the store sheet tell the player
  // purchases are Play-only instead of opening a sheet that fails.
  final ProviderContainer bootstrap = ProviderContainer();
  try {
    await bootstrap.read(gameStoreProvider).resolveStoreType();

    // No verification endpoint is configured in this repository. The client
    // checks purchase metadata and records a local signature diagnostic; that is
    // not trusted purchase verification. Account deletion also runs directly
    // from the client under Firestore rules. See docs/payments.md for the
    // client-trusted economy model and its security boundary.
  } catch (error) {
    Report.log('Store rail resolve failed, keeping build default: $error');
  } finally {
    bootstrap.dispose();
  }

  runApp(
    ProviderScope(
      child: NoTideBackApp(firebaseReady: firebaseReady),
    ),
  );
}

/// Exposed so tests can pump the app without Firebase.
@visibleForTesting
Future<AudioService> warmUpAudio() async {
  final AudioService service = AudioService();
  await service.init();
  return service;
}
