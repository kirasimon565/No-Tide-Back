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
import 'providers/app_providers.dart';
import 'services/game_store.dart';
import 'services/play_verifier.dart';
import 'services/isar_service.dart';

/// Entry point.
///
/// Firebase and the local mirror are opened before the first frame so the
/// studio boot screen can cross-fade straight into authenticated content
/// without a loading flicker.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // Full screen: no status bar, no navigation bar, no gesture pill. The phone's
  // own clock and battery sitting on top of the game's is not a cosmetic
  // problem — the game draws a phone, and two battery icons read as a bug.
  // Re-applied on resume, because Android puts the bars back.
  await NtbSystemChrome.enterImmersive();
  NtbSystemChrome.watchLifecycle();

  bool firebaseReady = false;
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
  } catch (error) {
    // The game is fully playable offline; cloud save and purchases light up
    // as soon as Firebase is available.
    Report.log('Firebase.initializeApp failed: $error');
  }

  // Crash reporting starts before anything else can throw, and is awaited so a
  // crash in the first frames is still reported. It swallows its own failures:
  // no Firebase means no telemetry, not a game that will not open.
  await Crash.start();

  await IsarService.open();

  // Resolve the billing rail from the *install source* before any purchase can
  // happen. This is what makes an Amazon or Galaxy install pick the matching
  // RevenueCat key instead of the build flag's Google Play one.
  final ProviderContainer bootstrap = ProviderContainer();
  try {
    // A Test Store key pasted in-app wins over every store key, so it has to be
    // loaded before the first purchase configures RevenueCat.
    await GameStore.loadTestStoreKey();
    await bootstrap.read(gameStoreProvider).resolveStoreType();

    // Google Play verification is a server call: point it at this project's
    // callable before anything can buy. Without this the rail refuses to grant
    // in release, which is the safe direction but a broken store.
    if (firebaseReady) {
      try {
        PlayVerifier.configure(
          projectId: Firebase.app().options.projectId,
        );
      } catch (error) {
        Report.log('PlayVerifier.configure failed: $error');
      }
    }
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
