package com.eyeswatchinggames.no_tide_back

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The native surface this app needs: which store the APK was installed from, and
 * Google Play Billing.
 *
 * Billing is spoken to directly (see [PlayBilling]) — no third-party billing
 * SDK sits between the app and the Play Console any more.
 */
class MainActivity : FlutterActivity() {

    companion object {
        /// Never change: the Dart side listens on this exact name.
        private const val STORE_CHANNEL = "com.eyeswatchinggames.no_tide_back/store"
    }

    private var billing: PlayBilling? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installerPackage" -> result.success(installerPackage())
                    else -> result.notImplemented()
                }
            }

        val playBilling = PlayBilling(this) { purchases ->
            // Play re-delivered purchases that were never finished (an app killed
            // mid-purchase, a pending payment that cleared later). The Dart side
            // verifies and finishes them on the same channel.
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PlayBilling.CHANNEL)
                .invokeMethod("redelivered", mapOf("purchases" to purchases))
        }
        billing = playBilling

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PlayBilling.CHANNEL)
            .setMethodCallHandler { call, result -> playBilling.handle(call, result) }
    }

    override fun onDestroy() {
        billing?.dispose()
        billing = null
        super.onDestroy()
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
