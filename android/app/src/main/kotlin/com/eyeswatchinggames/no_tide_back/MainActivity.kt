package com.eyeswatchinggames.no_tide_back

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The only native surface this app needs: which store the APK was installed
 * from.
 *
 * The billing rails are RevenueCat, configured per store — Amazon Appstore,
 * Samsung Galaxy Store and Google Play — so the compiled APK cannot know which
 * project key to use until the installer is queried. Everything the stores need
 * is resolved on the Dart side.
 */
class MainActivity : FlutterActivity() {

    companion object {
        /// Never change: the Dart side listens on this exact name.
        private const val STORE_CHANNEL = "com.eyeswatchinggames.no_tide_back/store"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installerPackage" -> result.success(installerPackage())
                    else -> result.notImplemented()
                }
            }
    }

    /// `com.android.vending`, `com.amazon.venezia`, `com.sec.android.app.samsungapps`,
    /// or null for a sideload (a null name here is normal, not an error).
    private fun installerPackage(): String? = try {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
            packageManager.getInstallSourceInfo(packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            packageManager.getInstallerPackageName(packageName)
        }
    } catch (e: Exception) {
        android.util.Log.w("StoreChannel", "installerPackage unavailable", e)
        null
    }
}
