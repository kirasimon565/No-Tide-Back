import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'game_store.dart';

/// Which store this APK was installed from.
///
/// The rail used to be decided *only* at compile time (`--dart-define=NTB_STORE`),
/// with [StoreType.installerPackage] describing a package the app never asked
/// about. That meant a build labelled `googleplay` — which is what the release
/// workflow produces — reported itself as Google Play even on a Galaxy or
/// Amazon device.
///
/// With Play as the only rail, what the installer buys is honesty rather than
/// routing: those installs cannot charge, and they say so.
///
/// The install source is authoritative, so it wins. The compile-time value stays
/// as the fallback for sideloaded builds, which have no installer at all.
abstract final class StoreChannel {
  static const MethodChannel _channel =
      MethodChannel('com.eyeswatchinggames.no_tide_back/store');

  /// Map of installer package → rail. Unknown stores fall back to [fallback].
  static StoreType resolve(String? installerPackage, StoreType fallback) {
    if (installerPackage == null || installerPackage.isEmpty) return fallback;
    return switch (installerPackage) {
      'com.android.vending' => StoreType.googlePlay,
      'com.amazon.venezia' => StoreType.amazon,
      'com.sec.android.app.samsungapps' => StoreType.samsung,
      // Sideloads (a file manager, a browser download, an APK from a release
      // page) report no installer; keep whatever the build was compiled for.
      _ => fallback,
    };
  }

  /// Asks Android for `getInstallerPackageName`.
  ///
  /// Returns null when the bridge is missing, so the caller keeps its build
  /// default. This never throws: a purchase should not fail because the
  /// installer name could not be read.
  static Future<String?> installerPackage() async {
    try {
      return await _channel.invokeMethod<String>('installerPackage');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// SHA-1/SHA-256 of the certificate this *install* was signed with, plus the
  /// installer package.
  ///
  /// Play App Signing re-signs the bundle, so a Play install carries a
  /// certificate that appears nowhere in this repository. When sign-in fails on
  /// Play but works on a sideload, this is the value to compare against
  /// Firebase — and until now there was no way to read it from the phone.
  ///
  /// Logs both fingerprints at startup.
  ///
  /// A Play-installed build carries Play's certificate, and the values that have
  /// to be registered in Firebase can only be read from the device. Making that
  /// a launch-time log line means `adb logcat` answers "which SHA-1 is this
  /// install actually using?" without tapping through a failing sign-in first,
  /// and without shipping a special debug build to find out.
  static Future<void> logSigningFingerprints() async {
    final Map<String, Object?>? prints = await signingFingerprints();
    if (prints == null) return;
    final Object? error = prints['error'];
    if (error != null) {
      debugPrint('NTB signing: unavailable ($error)');
      return;
    }
    debugPrint('NTB signing: installer=${prints['installer']} '
        'sha1=${_join(prints['sha1All'], prints['sha1'])} '
        'sha256=${_join(prints['sha256All'], prints['sha256'])}');
  }

  static String _join(Object? list, Object? single) {
    if (list is List<Object?>) {
      final List<String> values = list.whereType<String>().toList();
      if (values.isNotEmpty) return values.join(',');
    }
    return single is String ? single : '-';
  }

  /// Returns null when the native side is absent (tests, a non-Android build).
  /// Never throws: diagnostics must not break a screen.
  static Future<Map<String, Object?>?> signingFingerprints() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('signingFingerprints');
      if (raw == null) return null;
      return raw.map<String, Object?>(
        (Object? key, Object? value) => MapEntry<String, Object?>('$key', value),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
