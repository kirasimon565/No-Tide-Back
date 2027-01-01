import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/crash.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final FlutterExceptionHandler? originalFlutterOnError = FlutterError.onError;
  final ui.ErrorCallback? originalPlatformOnError =
      ui.PlatformDispatcher.instance.onError;

  tearDown(() {
    FlutterError.onError = originalFlutterOnError;
    ui.PlatformDispatcher.instance.onError = originalPlatformOnError;
  });

  test('early handlers swallow boot errors before Firebase is ready', () {
    // `main()` installs these before its first await, i.e. before
    // `Firebase.initializeApp()` and before `Crash.start()` marks the
    // reporter ready. The contract at that point is purely "never
    // terminate the process and never throw out of the handler itself" —
    // the black-launch-screen death loop this guards against.
    Crash.installHandlers();

    expect(FlutterError.onError, isNotNull);
    expect(ui.PlatformDispatcher.instance.onError, isNotNull);
    expect(
      ui.PlatformDispatcher.instance.onError!(
        StateError('simulated boot failure'),
        StackTrace.empty,
      ),
      isTrue,
      reason: 'returning true tells the engine the error was handled',
    );
    expect(
      () => FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('simulated widget fault')),
      ),
      returnsNormally,
      reason:
          'recording must no-op safely while Crashlytics has no Firebase app',
    );
    expect(Crash.isReady, isFalse);
  });
}
