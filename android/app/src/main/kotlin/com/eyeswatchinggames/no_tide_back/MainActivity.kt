package com.eyeswatchinggames.no_tide_back

import android.content.Intent
import androidx.core.content.FileProvider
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

        /// Never change: the Dart side listens on this exact name.
        private const val SHARE_CHANNEL = "com.eyeswatchinggames.no_tide_back/share"
    }

    private var billing: PlayBilling? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installerPackage" -> result.success(installerPackage())
                    // Google sign-in failing on a Play-installed build but not on
                    // a sideloaded one means Firebase does not know the
                    // certificate Play re-signed this install with. The digest
                    // that matters is the one on the device, so report it rather
                    // than making someone guess at fingerprints in a console.
                    "signingFingerprints" -> result.success(signingFingerprints())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Episode 2 "Export to Device" (notes .txt/.png, clues):
                    // the Dart side has already written the file into app
                    // storage; this opens the real OS share sheet for it.
                    "shareFile" -> result.success(
                        shareFile(
                            call.argument<String>("path"),
                            call.argument<String>("mimeType") ?: "*/*",
                            call.argument<String>("title") ?: "Export to device",
                        ),
                    )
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

    /// SHA-1 and SHA-256 of this install's signing certificate.
    ///
    /// Play App Signing re-signs the bundle, so a Play install carries Play's
    /// certificate — not the upload key in the repository secrets. The SHA-1
    /// printed here is exactly the value Firebase has to know.
    ///
    /// `keytool --printcert` would give the same answer but needs a writable
    /// temp dir and a shell; the certificate is already in the app's own
    /// signature bytes, so `java.security` reads it directly.
    private fun signingFingerprints(): Map<String, Any> {
        return try {
            val signatures = if (android.os.Build.VERSION.SDK_INT >= 28) {
                packageManager.getPackageInfo(
                    packageName,
                    android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES,
                ).signingInfo?.apkContentsSigners
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(
                    packageName,
                    android.content.pm.PackageManager.GET_SIGNATURES,
                ).signatures
            }
            val all = signatures?.toList().orEmpty()
            if (all.isEmpty()) {
                return mapOf<String, Any>(
                    "error" to "no signature",
                    "installer" to (installerPackage() ?: "sideload"),
                )
            }
            // Quantum-ready hybrid signing puts more than one certificate on an
            // APK: a classical key, a post-quantum key and, for Play installs, a
            // deployment certificate. Every one of them is a candidate for what
            // Firebase has to know, so report all of them rather than the first
            // one the platform happens to list.
            val factory = java.security.cert.CertificateFactory.getInstance("X.509")
            val certs = all.map { sig ->
                factory.generateCertificate(sig.toByteArray().inputStream())
                    as java.security.cert.X509Certificate
            }
            val primary = certs.first()
            mapOf(
                "sha1" to fingerprint("SHA-1", primary.encoded),
                "sha256" to fingerprint("SHA-256", primary.encoded),
                "subject" to primary.subjectX500Principal.name,
                "sha1All" to certs.map { fingerprint("SHA-1", it.encoded) },
                // The SHA-256 is what Play's Digital Asset Links snippet prints
                // for the app signing key, so it identifies *which* key on the
                // App signing page a device is actually running.
                "sha256All" to certs.map { fingerprint("SHA-256", it.encoded) },
                "installer" to (installerPackage() ?: "sideload"),
            )
        } catch (e: Exception) {
            android.util.Log.w("StoreChannel", "signingFingerprints failed", e)
            mapOf("error" to (e.message ?: "unknown"), "installer" to (installerPackage() ?: "sideload"))
        }
    }

    /// Colon-separated uppercase hex, the form Firebase and Play Console show.
    private fun fingerprint(algorithm: String, der: ByteArray): String {
        val digest = java.security.MessageDigest.getInstance(algorithm).digest(der)
        return digest.joinToString(":") { "%02X".format(it) }
    }

    /// Opens the Android share sheet for one already-written export file.
    /// Returns false (rather than throwing into Dart) when the file is
    /// missing or no activity can take the intent — the Dart side then
    /// falls back to its clipboard/save notice instead of crashing.
    private fun shareFile(path: String?, mimeType: String, title: String): Boolean {
        return try {
            if (path.isNullOrEmpty()) return false
            val file = java.io.File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, title).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            true
        } catch (e: Exception) {
            android.util.Log.w("ShareChannel", "shareFile failed", e)
            false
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
