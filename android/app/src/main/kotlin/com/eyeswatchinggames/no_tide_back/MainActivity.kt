package com.eyeswatchinggames.no_tide_back

import android.app.Activity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity for No Tide Back.
 *
 * Package, MethodChannel name and Xsolla credentials must never change:
 *   package      : com.eyeswatchinggames.no_tide_back
 *   channel      : com.eyeswatchinggames.no_tide_back/xsolla
 *   Xsolla login : e67ef8b3-e55e-4cdd-91d6-f877ae2122c9
 *   Xsolla proj  : 322198
 *
 * ---------------------------------------------------------------------------
 * Which Xsolla SDK this targets
 * ---------------------------------------------------------------------------
 * Xsolla retired the old `login` / `payments` / `store` 3.1.0 artifacts (the
 * Gradle error "Could not find com.xsolla.android:store:3.1.0" is that
 * retirement, not a repo misconfiguration). The current SDK is a single
 * artifact that mirrors the Google Play Billing API:
 *
 *   com.xsolla.android:mobile:<version>
 *   maven { url "https://raw.githubusercontent.com/xsolla/xsolla-sdk-android/main" }
 *
 * It talks to Xsolla Pay Station, which also fronts Google Play purchases, so
 * this one rail covers the store without a second billing integration.
 *
 * The SDK is an *optional* dependency (build flag `-PwithXsolla`). Play /
 * Amazon / Samsung builds do not bundle it, so every call below is reflective:
 * this file compiles and runs against a classpath that does not contain it.
 */
class MainActivity : FlutterActivity() {

    private companion object {
        const val CHANNEL = "com.eyeswatchinggames.no_tide_back/xsolla"

        /// Matches StoreChannel._channel in lib/services/store_channel.dart.
        const val STORE_CHANNEL = "com.eyeswatchinggames.no_tide_back/store"

        // ------------------------------------------------------------------
        // Xsolla credentials — do not alter.
        // ------------------------------------------------------------------
        const val XSOLLA_PROJECT_ID = 322198
        // 49611eb4-… never created users for device sign-in (the server answered
        // 003-002 where its own test project created a user). This project does.
        const val XSOLLA_LOGIN_ID = "e67ef8b3-e55e-4cdd-91d6-f877ae2122c9"

        const val SDK_PACKAGE = "com.xsolla.android.mobile"
        const val DESCRIPTOR = "com.xsolla.android.mobile."

        /// Shown verbatim by the store sheet when the AAR is not on the
        /// classpath (Play / Amazon / Samsung builds). Never a silent failure.
        const val NOT_BUNDLED =
            "This build has no Xsolla SDK bundled. Rebuild with -PwithXsolla " +
                "(the release workflows do this for the xsolla flavor)."
    }

    private var pendingSku: String? = null
    private var pendingResult: MethodChannel.Result? = null
    private var billingClient: Any? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "initXsolla" -> connect { ok, error ->
                        if (ok) result.success(true) else result.error("XSOLLA_INIT", error, null)
                    }
                    // A Pay Station flow can finish without the purchase
                    // callback reaching us (the process was reclaimed while the
                    // player was paying, or the order was still settling). Asking
                    // the SDK what was actually bought turns that into a grant
                    // instead of a second charge.
                    "recentPurchases" -> recoverPurchases(call.argument<String>("sku"), result)
                    // Xsolla's own record of what the player owns. A completed
                    // order that never reached the app is visible here even when
                    // the client's purchase list is empty, because this reads
                    // the server, not the SDK's local state.
                    "inventory" -> queryInventory(result)
                    // Whether there is ANY session at all, and which Xsolla user
                    // it belongs to. An empty inventory is a different problem
                    // depending on the answer.
                    "sessionInfo" -> sessionInfo(result)
                    // Which Xsolla account the purchases will belong to. The
                    // store's ledger is keyed on the Firebase uid, so knowing the
                    // Xsolla user id makes a mismatch between the two visible
                    // instead of showing up as a purchase that vanished.
                    "xsollaUserId" -> xollaHandle { handle ->
                        if (handle == null) result.success(null) else result.success(handle)
                    }
                    "buySku" -> {
                        val sku = call.argument<String>("sku")
                        if (sku.isNullOrBlank()) {
                            result.error("BAD_ARGS", "buySku requires a non-empty sku", null)
                        } else {
                            purchase(sku, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Install source: which store this APK came from. RevenueCat needs the
        // matching project key, and the compiled rail cannot know whether the
        // user installed from Play, Galaxy, or Amazon.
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

    // ------------------------------------------------------------------------
    // Bridge helpers
    // ------------------------------------------------------------------------
    private fun sdkClass(simpleName: String): Class<*> = Class.forName(DESCRIPTOR + simpleName)

    /// `ProjectId.parse()` / `LoginUuid.parse()` return an Either; unwrap the
    /// right side (a malformed credential throws, which surfaces as XSOLLA_INIT).
    private fun unwrap(either: Any?): Any {
        requireNotNull(either) { "Xsolla SDK returned no value for a credential" }
        return either.javaClass.getMethod("getRightOrThrow").invoke(either)
    }

    private fun isSdkBundled(): Boolean = try {
        Class.forName(DESCRIPTOR + "BillingClient")
        true
    } catch (_: ClassNotFoundException) {
        false
    }

    /**
     * Creates the BillingClient with auto-JWT authentication for
     * Project 322198 / Login e67ef8b3-…, then starts the connection.
     *
     * Mirrors the SDK's documented Kotlin usage:
     *   Config(Config.Common.getDefault(), Config.Integration.forXsolla(
     *     Config.Integration.Xsolla.Authentication.forAutoJWT(projectId, loginId)),
     *     Config.Payments.getDefault(), Config.Analytics.getDefault())
     */
    /// Drops a session obtained under a different Login project.
    ///
    /// The SDK persists its OAuth session, so switching Login IDs would
    /// otherwise keep presenting a token minted by the old project, and the
    /// store would keep refusing it.
    private fun resetSessionIfLoginChanged() {
        val prefs = getSharedPreferences("xsolla_bridge", MODE_PRIVATE)
        if (prefs.getString("login_id", null) == XSOLLA_LOGIN_ID) return
        runCatching {
            getSharedPreferences("com.xsolla.android.mobile.oauth2_token", MODE_PRIVATE)
                .edit().clear().commit()
        }
        prefs.edit().putString("login_id", XSOLLA_LOGIN_ID).commit()
    }

    /// Pay Station as an in-app surface instead of handing the player to the
    /// system browser.
    ///
    /// Pay Station is a hosted checkout, so it cannot be reimplemented as native
    /// UI without reimplementing payments; what *can* be chosen is where it is
    /// shown. `Payments.Activity.WebView` renders it in a dismissible screen
    /// owned by the app — the closest equivalent to Google Play's billing sheet.
    /// The call is reflective and falls back to the default presentation, so an
    /// SDK without that variant still works.
    private fun buildPayments(paymentsClass: Class<*>): Any {
        return try {
            val activityClass =
                sdkClass("ConfigWithoutIntegration\$Payments\$Activity")
            val webViewClass = sdkClass("ConfigWithoutIntegration\$Payments\$Activity\$WebView")
            val holder = webViewClass.getField("INSTANCE").get(null)
            val activity = activityClass.getMethod("WebView")
                .let { method ->
                    if (java.lang.reflect.Modifier.isStatic(method.modifiers)) {
                        method.invoke(null)
                    } else {
                        method.invoke(holder)
                    }
                }
            var base = paymentsClass.getMethod("getDefault").invoke(null)
            base = base.javaClass.getMethod("withActivity", activityClass).invoke(base, activity)
            // A visible close control, so the player can back out of checkout
            // the way they can out of a Play billing sheet.
            try {
                val closeButtonClass =
                    sdkClass("ConfigWithoutIntegration\$Payments\$CloseButton")
                val show = sdkClass("ConfigWithoutIntegration\$Payments\$CloseButton\$Show")
                    .getField("INSTANCE").get(null)
                base = base.javaClass
                    .getMethod("withCloseButton", closeButtonClass)
                    .invoke(base, show)
            } catch (_: Throwable) {
                // Not every SDK version exposes the close-button variant.
            }
            base
        } catch (e: Throwable) {
            android.util.Log.w("XsollaBridge", "in-app Pay Station unavailable, using default", e)
            paymentsClass.getMethod("getDefault").invoke(null)
        }
    }

    private fun connect(callback: (Boolean, String?) -> Unit) {
        resetSessionIfLoginChanged()
        if (!isSdkBundled()) {
            callback(false, NOT_BUNDLED)
            return
        }
        try {
            val commonClass = sdkClass("ConfigWithoutIntegration\$Common")
            val paymentsClass = sdkClass("ConfigWithoutIntegration\$Payments")
            val analyticsClass = sdkClass("ConfigWithoutIntegration\$Analytics")
            val integrationClass = sdkClass("Config\$Integration")
            val authClass = sdkClass("Config\$Integration\$Xsolla\$Authentication")
            val configClass = sdkClass("Config")
            val projectIdClass = sdkClass("ProjectId")
            val loginUuidClass = sdkClass("LoginUuid")
            val billingClientClass = sdkClass("BillingClient")
            val stateListenerClass = sdkClass("BillingClientStateListener")
            val updatedListenerClass = sdkClass("PurchasesUpdatedListener")

            // The store front sells coin packs as *virtual currency packages*
            // (a bundle) and the pack as a *virtual item*. Requested as plain
            // "inapp", the SDK rejects that type mismatch and
            // queryProductDetailsAsync answers OK with an EMPTY list — which
            // looks exactly like a missing catalogue entry. These two flags
            // (both default false) make those SKUs resolve as inapp.
            val common = commonClass.getMethod("getDefault").invoke(null)
                .let { base ->
                    try {
                        commonClass.getMethod(
                            "withAllowVirtualCurrencyAsInApp",
                            Boolean::class.javaPrimitiveType,
                        ).invoke(base, true)
                    } catch (_: NoSuchMethodException) {
                        base // older SDK
                    }
                }
                .let { base ->
                    try {
                        commonClass.getMethod(
                            "withAllowBundlesAsInApp",
                            Boolean::class.javaPrimitiveType,
                        ).invoke(base, true)
                    } catch (_: NoSuchMethodException) {
                        base
                    }
                }
            val payments = buildPayments(paymentsClass)
            val analytics = analyticsClass.getMethod("getDefault").invoke(null)

            // ProjectId.parse(int) / LoginUuid.parse(String) return Either;
            // getRightOrThrow() unwraps them (an invalid credential throws here,
            // which surfaces to Dart as XSOLLA_INIT instead of a silent hang).
            val projectId = unwrap(
                projectIdClass.getMethod("parse", Int::class.javaPrimitiveType)
                    .invoke(null, XSOLLA_PROJECT_ID),
            )
            val loginUuid = unwrap(
                loginUuidClass.getMethod("parse", String::class.java)
                    .invoke(null, XSOLLA_LOGIN_ID),
            )

            // `Config.Integration.forXsolla(...)` exists in 3.1.4 but is a
            // Kotlin inline/companion helper, so it is not reliably reachable
            // by reflection. The value it builds is
            // `Config.Integration.Xsolla(authentication, events)`, and its
            // constructor is public — build that directly.
            val auth = authClass
                .getMethod("forAutoJWT", projectIdClass, loginUuidClass)
                .invoke(null, projectId, loginUuid)
            val xsollaClass = sdkClass("Config\$Integration\$Xsolla")
            val integration = try {
                // Preferred: the documented factory, when reflection can see it.
                integrationClass
                    .getMethod("forXsolla", authClass)
                    .invoke(null, auth)
            } catch (_: NoSuchMethodException) {
                // No `Events.getDefault()` in this build: go through its Builder.
                val eventsClass = sdkClass("Config\$Integration\$Xsolla\$Events")
                val eventsBuilderClass = sdkClass("Config\$Integration\$Xsolla\$Events\$Builder")
                val events = eventsBuilderClass.getConstructor().newInstance().let { b ->
                    eventsBuilderClass.getMethod("build").invoke(b)
                }
                xsollaClass
                    .getDeclaredConstructors()
                    .firstOrNull { it.parameterTypes.size == 2 }
                    ?.also { it.isAccessible = true }
                    ?.newInstance(auth, events)
                    ?: throw IllegalStateException(
                        "Xsolla integration could not be constructed for this SDK build",
                    )
            }

            val config = configClass
                .getConstructor(commonClass, integrationClass, paymentsClass, analyticsClass)
                .newInstance(common, integration, payments, analytics)

            val updatesListener = java.lang.reflect.Proxy.newProxyInstance(
                classLoader,
                arrayOf(updatedListenerClass),
            ) { _, method, args ->
                if (method.name == "onPurchasesUpdated") handlePurchasesUpdated(args)
                null
            }

            val builder = billingClientClass.getMethod("newBuilder", android.content.Context::class.java)
                .invoke(null, applicationContext)
            builder.javaClass.getMethod("setListener", updatedListenerClass)
                .invoke(builder, updatesListener)
            builder.javaClass.getMethod("setConfig", configClass).invoke(builder, config)
            val client = builder.javaClass.getMethod("build").invoke(builder)
            billingClient = client

            val stateListener = java.lang.reflect.Proxy.newProxyInstance(
                classLoader,
                arrayOf(stateListenerClass),
            ) { _, method, args ->
                if (method.name == "onBillingSetupFinished") {
                    // `startConnection` reports its own failure here; treating
                    // every callback as success used to hide a bad project id or
                    // missing network behind a confusing "no product" error.
                    val result = args?.getOrNull(0)
                    val code = result?.javaClass?.getMethod("getResponseCode")
                        ?.invoke(result) as? Int ?: -1
                    if (code == 0) {
                        callback(true, null)
                    } else {
                        val detail = result?.javaClass?.getMethod("getDebugMessage")
                            ?.invoke(result) as? String
                        callback(
                            false,
                            detail ?: "Xsolla could not connect (code $code). " +
                                "Check the project id, the login id and the network.",
                        )
                    }
                }
                null
            }
            billingClientClass.getMethod("startConnection", stateListenerClass)
                .invoke(client, stateListener)
        } catch (e: ClassNotFoundException) {
            callback(false, NOT_BUNDLED)
        } catch (e: Throwable) {
            // Reflection against a moved SDK throws NoSuchMethod/IllegalAccess;
            // name the class so a version bump is obvious in logcat.
            android.util.Log.e("XsollaBridge", "connect failed", e)
            callback(
                false,
                e.cause?.message ?: e.message
                    ?: "${e.javaClass.simpleName} while starting the Xsolla client",
            )
        }
    }

    /**
     * Two-step purchase: resolve the ProductDetails for the SKU, then launch the
     * Pay Station flow. Entitlement is granted by Firestore only after the
     * purchase listener fires, never here.
     */
    private fun purchase(sku: String, result: MethodChannel.Result) {
        val client = billingClient
        if (client == null) {
            connect { ok, error ->
                if (!ok) {
                    result.error("XSOLLA_INIT", error, null)
                } else {
                    purchase(sku, result)
                }
            }
            return
        }
        if (pendingResult != null) {
            result.error("XSOLLA_BUSY", "A purchase is already in progress", null)
            return
        }
        pendingSku = sku
        pendingResult = result
        try {
            val billingClientClass = sdkClass("BillingClient")

            // Watchdog: a dead network used to leave the Dart side awaiting a
            // result forever, which disabled every BUY button in the sheet.
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(
                {
                    if (pendingSku == sku) {
                        failPending(
                            "XSOLLA_TIMEOUT",
                            "Pay Station did not answer within 25 s. Check the connection and retry.",
                        )
                    }
                },
                25_000,
            )

            // Ask for the SKU as an ordinary one-time product first, then fall
            // back to the other catalogue types. A coin pack is sold as a
            // *virtual currency package* (a bundle) and the pack as a *virtual
            // item*; requested as "inapp" without the matching Common flag the
            // SDK rejects the type mismatch with an EMPTY list, which is
            // indistinguishable from "no such product".
            // A coin pack is a *virtual currency package*, which the catalogue
            // reports as `bundle`; the multimedia pack is a `virtual_good`,
            // reported as `inapp`. "bundle" is asked first because that is the
            // type only the coin items have.
            //
            // "virtual_currency" is deliberately NOT requested: the SDK refuses
            // that type on purpose ("use virtual currency package (a currency
            // bundle) instead"), and a direct currency is not what we sell.
            val attempts = mutableListOf<String>()
            fun tryType(index: Int) {
                val types = listOf("bundle", "inapp")
                if (index >= types.size) {
                    failSkuUnavailable(sku, attempts)
                    return
                }
                queryByType(client, sku, types[index]) { product, note ->
                    if (note != null) attempts.add("${types[index]}: $note")
                    if (product != null) launchFlow(product) else tryType(index + 1)
                }
            }
            tryType(0)
        } catch (e: Throwable) {
            android.util.Log.e("XsollaBridge", "queryProductDetails failed", e)
            // A NoSuchMethodException's message is just the class name, which is
            // useless to a player. Name the bridge as the culprit and keep the
            // SDK detail in logcat.
            val detail = e.message ?: e.javaClass.simpleName
            failPending(
                "XSOLLA_QUERY",
                if (e is NoSuchMethodException) {
                    "The Xsolla bridge does not match the bundled SDK version " +
                        "($detail). This is an app build issue, not your account — " +
                        "report it with this line."
                } else {
                    "Could not load the Xsolla catalog: $detail"
                },
            )
        }
    }

    /// One `queryProductDetailsAsync` call for [sku] as [productType].
    private fun queryByType(
        client: Any,
        sku: String,
        productType: String,
        onResult: (product: Any?, note: String?) -> Unit,
    ) {
        val productClass = sdkClass("QueryProductDetailsParams\$Product")
        val paramsClass = sdkClass("QueryProductDetailsParams")
        val listenerClass = sdkClass("ProductDetailsResponseListener")
        val billingClientClass = sdkClass("BillingClient")

        // Builders are separate classes from the types that create them, so
        // every setter must be looked up on the builder instance's own class.
        // Looking them up on the outer class throws NoSuchMethodException
        // naming the outer type — which the sheet then showed as a payment
        // error.
        val productBuilder = productClass.getMethod("newBuilder").invoke(null)
        productBuilder.javaClass.getMethod("setProductId", String::class.java)
            .invoke(productBuilder, sku)
        productBuilder.javaClass.getMethod("setProductType", String::class.java)
            .invoke(productBuilder, productType)
        val product = productBuilder.javaClass.getMethod("build").invoke(productBuilder)

        val paramsBuilder = paramsClass.getMethod("newBuilder").invoke(null)
        paramsBuilder.javaClass.getMethod("setProductList", List::class.java)
            .invoke(paramsBuilder, listOf(product))
        val params = paramsBuilder.javaClass.getMethod("build").invoke(paramsBuilder)

        val listener = java.lang.reflect.Proxy.newProxyInstance(
            classLoader,
            arrayOf(listenerClass),
        ) { _, method, args ->
            if (method.name == "onProductDetailsResponse" && args != null && args.size == 2) {
                @Suppress("UNCHECKED_CAST")
                val products = args[1] as? List<Any?>
                val product = products?.firstOrNull()
                // An empty list is not the same as "no such item": a type
                // mismatch, an auth failure and an empty catalogue all arrive
                // this way. The response code and debug message are the only
                // place the difference is stated.
                var note: String? = null
                if (product == null) {
                    val result = args[0]
                    val code = try {
                        result?.javaClass?.getMethod("getResponseCode")?.invoke(result) as? Int
                    } catch (_: Throwable) { null }
                    val detail = try {
                        result?.javaClass?.getMethod("getDebugMessage")?.invoke(result) as? String
                    } catch (_: Throwable) { null }
                    note = "code=$code ${detail ?: "(no message)"}"
                    android.util.Log.w("XsollaBridge", "no product for $sku as $productType: $note")
                }
                onResult(product, note)
            }
            null
        }

        billingClientClass
            .getMethod("queryProductDetailsAsync", paramsClass, listenerClass)
            .invoke(client, params, listener)
    }

    /// Pay Station answered with nothing for every catalogue type we tried.
    ///
    /// The note list carries the server's own code and message per type; it is
    /// the difference between "wrong item type", "not signed in" and "empty
    /// catalogue", which all look identical in an empty product list.
    /// Every product type answering the same way means the item is not in the
    /// catalogue the client can see at all. The commonest cause, and the one
    /// that actually happened here, is an item that is not **Available** in the
    /// dashboard: it is filtered out of every query, so no type can find it and
    /// the failure looks identical to a bad SKU.
    private fun failSkuUnavailable(sku: String, attempts: List<String>) {
        val detail = if (attempts.isEmpty()) "" else " Server said: " + attempts.joinToString("; ")
        failPending(
            "SKU_UNAVAILABLE",
            "Xsolla has no purchasable item for \"$sku\" in project " +
                "$XSOLLA_PROJECT_ID.$detail Check, in Publisher Account → Store: " +
                "the item is Available (not Unavailable), the SKU matches " +
                "exactly, and its type is one the client can sell — a Virtual Item, " +
                "or a bundle of virtual items. A Virtual Currency package is not " +
                "sold directly.",
        )
    }

    private fun launchFlow(productDetails: Any) {
        val client = billingClient ?: run {
            failPending("XSOLLA_INIT", "Billing client is gone")
            return
        }
        try {
            val detailsParamsClass = sdkClass("BillingFlowParams\$ProductDetailsParams")
            val flowParamsClass = sdkClass("BillingFlowParams")
            val billingClientClass = sdkClass("BillingClient")

            val detailsBuilder = detailsParamsClass.getMethod("newBuilder").invoke(null)
            detailsBuilder.javaClass.getMethod(
                "setProductDetails",
                sdkClass("ProductDetails"),
            ).invoke(detailsBuilder, productDetails)
            val detailsParams = detailsBuilder.javaClass.getMethod("build").invoke(detailsBuilder)

            val flowBuilder = flowParamsClass.getMethod("newBuilder").invoke(null)
            flowBuilder.javaClass.getMethod("setProductDetailsParamsList", List::class.java)
                .invoke(flowBuilder, listOf(detailsParams))
            val flowParams = flowBuilder.javaClass.getMethod("build").invoke(flowBuilder)

            // launchBillingFlow returns a BillingResult; a non-OK code means the
            // sheet never opened (the listener will not fire in that case).
            val billingResult = billingClientClass
                .getMethod("launchBillingFlow", Activity::class.java, flowParamsClass)
                .invoke(client, this, flowParams)
            val code = billingResult.javaClass.getMethod("getResponseCode").invoke(billingResult) as Int
            if (code != 0) { // BillingResponseCode.OK
                val message = billingResult.javaClass.getMethod("getDebugMessage")
                    .invoke(billingResult) as? String
                failPending("XSOLLA_FLOW", message ?: "Billing flow refused (code $code)")
            }
        } catch (e: Throwable) {
            failPending("XSOLLA_FLOW", e.message ?: "Could not open the Pay Station sheet")
        }
    }

    /** PurchasesUpdatedListener → Dart. Success is reported per purchase. */
    private fun handlePurchasesUpdated(args: Array<out Any?>?) {
        val billingResult = args?.getOrNull(0) ?: return
        val purchases = args.getOrNull(1) as? List<*>
        val code = billingResult.javaClass.getMethod("getResponseCode").invoke(billingResult) as Int

        if (code != 0 || purchases.isNullOrEmpty()) { // not OK / nothing bought
            val message = billingResult.javaClass.getMethod("getDebugMessage")
                .invoke(billingResult) as? String
            failPending(
                if (code == 1) "XSOLLA_CANCELLED" else "XSOLLA_PURCHASE",
                message ?: "Purchase not completed (code $code)",
            )
            return
        }

        val purchase = purchases.firstOrNull()
        if (purchase == null) {
            failPending("XSOLLA_PURCHASE", "Purchase list was empty")
            return
        }
        val token = purchase.javaClass.getMethod("getPurchaseToken").invoke(purchase) as? String
        failOrSucceed(token)
    }

    /// Coin packs are consumable: without consuming, the store considers the
    /// product owned and the next purchase of the same pack is refused. The
    /// grant itself is idempotent in Firestore on the purchase token, so
    /// consuming cannot double-credit.
    private fun consume(purchaseToken: String, onDone: () -> Unit) {
        val client = billingClient
        if (client == null) {
            onDone()
            return
        }
        try {
            val paramsClass = sdkClass("ConsumeParams")
            val listenerClass = sdkClass("ConsumeResponseListener")
            val builder = paramsClass.getMethod("newBuilder").invoke(null)
            builder.javaClass.getMethod("setPurchaseToken", String::class.java)
                .invoke(builder, purchaseToken)
            val params = builder.javaClass.getMethod("build").invoke(builder)

            val listener = java.lang.reflect.Proxy.newProxyInstance(
                classLoader,
                arrayOf(listenerClass),
            ) { _, method, args ->
                if (method.name == "onConsumeResponse") {
                    val code = args?.getOrNull(0)?.javaClass
                        ?.getMethod("getResponseCode")?.invoke(args[0]) as? Int
                    if (code != 0) {
                        android.util.Log.w("XsollaBridge", "consume returned code $code")
                    }
                    onDone()
                }
                null
            }
            sdkClass("BillingClient")
                .getMethod("consumeAsync", paramsClass, listenerClass)
                .invoke(client, params, listener)
        } catch (e: Throwable) {
            // A failed consume must not fail the purchase: the grant is already
            // earned. It only means the pack may need support to re-buy.
            android.util.Log.w("XsollaBridge", "consume failed", e)
            onDone()
        }
    }

    private fun failOrSucceed(purchaseToken: String?) {
        val result = pendingResult
        val sku = pendingSku
        pendingResult = null
        pendingSku = null
        if (result == null) return
        if (purchaseToken.isNullOrBlank()) {
            result.error("XSOLLA_PURCHASE", "Purchase returned without a token", null)
            return
        }
        // Firestore (lib/services/game_store.dart) records the entitlement; this
        // layer never grants coins itself. Consume first for the coin packs so
        // the same pack can be bought again.
        val consumeFirst = sku == null || !sku.startsWith("multimedia")
        if (consumeFirst) {
            consume(purchaseToken) {
                result.success(
                    mapOf("sku" to sku, "purchaseToken" to purchaseToken),
                )
            }
        } else {
            result.success(
                mapOf("sku" to sku, "purchaseToken" to purchaseToken),
            )
        }
    }

    /// Whether the bridge holds an authenticated Xsolla session, and for whom.
    ///
    /// Distinguishes "the query is broken" from "this device is signed in as an
    /// account that owns nothing", which are opposite conclusions.
    private fun sessionInfo(result: MethodChannel.Result) {
        val client = billingClient
        if (client == null) {
            connect { ok, error ->
                if (!ok) result.error("XSOLLA_INIT", error, null) else sessionInfo(result)
            }
            return
        }
        xollaHandle { handle ->
            val authenticated = try {
                client.javaClass.getMethod("getConnectionState")?.invoke(client)?.toString()
            } catch (_: Throwable) {
                null
            }
            result.success(
                mapOf(
                    "userId" to handle,
                    "hasSession" to (handle != null),
                    "connectionState" to authenticated,
                    "loginId" to XSOLLA_LOGIN_ID,
                    "projectId" to XSOLLA_PROJECT_ID.toString(),
                ),
            )
        }
    }

    /// The `sub` (Xsolla user id) from the current session's JWT.
    ///
    /// Kept deliberately simple and non-fatal: if the token cannot be read the
    /// store still works, it just cannot name the account.
    private fun xollaHandle(onDone: (String?) -> Unit) {
        val client = billingClient
        if (client == null) {
            connect { ok, _ -> if (!ok) onDone(null) else xollaHandle(onDone) }
            return
        }
        try {
            val callbackClass = sdkClass("IAuthenticationTokenCallback")
            val latch = java.util.concurrent.CountDownLatch(1)
            val held = arrayOfNulls<Any>(1)
            val callback = java.lang.reflect.Proxy.newProxyInstance(
                callbackClass.classLoader,
                arrayOf(callbackClass),
            ) { _, method, args ->
                if (method.name == "onAuthenticationTokenReceived" && args != null && args.size == 2) {
                    held[0] = args[1]
                    latch.countDown()
                }
                null
            }
            client.javaClass.getMethod("getAuthenticationToken", callbackClass)
                .invoke(client, callback)
            if (!latch.await(15, java.util.concurrent.TimeUnit.SECONDS)) {
                onDone(null)
                return
            }
            val token = held[0] ?: run { onDone(null); return }
            val raw = token.javaClass.getMethod("getValue").invoke(token)
            val jwt = raw?.javaClass?.getMethod("getToken")?.invoke(raw) as? String
                ?: raw?.toString()
                ?: run { onDone(null); return }
            onDone(subOf(jwt))
        } catch (e: Throwable) {
            android.util.Log.d("XsollaBridge", "xsollaUserId unavailable: ${e.message}")
            onDone(null)
        }
    }

    /// Reads the `sub` claim out of a JWT without verifying it — the signature
    /// is the server's business, this is only to show the player which account
    /// their purchases are attached to.
    private fun subOf(jwt: String): String? = try {
        val payload = jwt.split('.')[1]
        val json = String(
            android.util.Base64.decode(payload, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP),
        )
        org.json.JSONObject(json).optString("sub").ifBlank { null }
    } catch (_: Throwable) {
        null
    }

    /// The player's Xsolla-side inventory: SKU and amount actually owned.
    ///
    /// This is the only source that survives a lost purchase callback, an app
    /// reinstall, or a second device — it is the server's view, not the SDK's.
    private fun queryInventory(result: MethodChannel.Result) {
        val client = billingClient
        if (client == null) {
            connect { ok, error ->
                if (!ok) result.error("XSOLLA_INIT", error, null) else queryInventory(result)
            }
            return
        }
        try {
            val tokenCallbackClass = sdkClass("IAuthenticationTokenCallback")
            val latch = java.util.concurrent.CountDownLatch(1)
            val held = arrayOfNulls<Any>(1)
            val callback = java.lang.reflect.Proxy.newProxyInstance(
                tokenCallbackClass.classLoader,
                arrayOf(tokenCallbackClass),
            ) { _, method, args ->
                if (method.name == "onAuthenticationTokenReceived" && args != null && args.size == 2) {
                    held[0] = args[1]
                    latch.countDown()
                }
                null
            }
            client.javaClass
                .getMethod("getAuthenticationToken", tokenCallbackClass)
                .invoke(client, callback)
            if (!latch.await(20, java.util.concurrent.TimeUnit.SECONDS)) {
                throw IllegalStateException("Xsolla did not authenticate in time")
            }
            val token = held[0]
                ?: throw IllegalStateException("Xsolla has no session to read the inventory with")
            // There is no getDefault for the inventory manager; it is built from
            // an analytics instance and a logger, both exposed as factory
            // methods on their own types.
            val manager = sdkClass("XsollaInventoryManager")
                .getConstructor(
                    sdkClass("XsollaApiAnalytics"),
                    sdkClass("Logger"),
                )
                .let { ctor ->
                    ctor.newInstance(
                        // If either instance cannot be built the constructor
                        // throws and the caller reports XSOLLA_INVENTORY, which
                        // is far better than a silent empty inventory.
                        sdkClass("XsollaApiAnalytics").getMethod("of").invoke(null),
                        sdkClass("Logger").getMethod("of").invoke(null),
                    )
                }
            val future = manager.javaClass.methods
                .firstOrNull { it.name == "queryVirtualBalanceAsync" }
                ?.invoke(manager, buildProjectId(), token, executor)
                ?: throw NoSuchMethodException("queryVirtualBalanceAsync")

            val parsed = (future as java.util.concurrent.CompletableFuture<*>).get(20, java.util.concurrent.TimeUnit.SECONDS)
            val either = parsed
                ?: throw IllegalStateException("Xsolla returned no inventory")
            val balance = either.javaClass.getMethod("getRightOrThrow").invoke(either)
            val items = balance.javaClass.getMethod("getItems").invoke(balance) as? List<*> ?: emptyList<Any>()
            val out = items.mapNotNull { item ->
                if (item == null) return@mapNotNull null
                val itemSku = item.javaClass.getMethod("getSku").invoke(item) as? String
                val amount = item.javaClass.getMethod("getAmount").invoke(item) as? Long
                if (itemSku == null) null else mapOf("sku" to itemSku, "amount" to (amount ?: 0L))
            }
            result.success(out)
        } catch (e: Throwable) {
            val cause = (e as? java.util.concurrent.ExecutionException)?.cause ?: e
            android.util.Log.w("XsollaBridge", "queryInventory failed", cause)
            result.error(
                "XSOLLA_INVENTORY",
                cause.message ?: cause.javaClass.simpleName,
                null,
            )
        }
    }

    /// The project id, built the same way `connect()` builds it.
    private fun buildProjectId(): Any = unwrap(
        sdkClass("ProjectId")
            .getMethod("parse", Int::class.javaPrimitiveType)
            .invoke(null, XSOLLA_PROJECT_ID),
    )

    private val executor: java.util.concurrent.ExecutorService =
        java.util.concurrent.Executors.newSingleThreadExecutor()

    /// Reports purchases the SDK knows about that were never delivered to Dart.
    ///
    /// Covers the case a player has actually been charged for: the payment
    /// completed, but the callback was lost. Returns the SKUs and tokens so the
    /// grant can be applied instead of asking for money again.
    private fun recoverPurchases(sku: String?, result: MethodChannel.Result) {
        val client = billingClient
        if (client == null) {
            connect { ok, error ->
                if (!ok) result.error("XSOLLA_INIT", error, null) else recoverPurchases(sku, result)
            }
            return
        }
        try {
            val found = mutableListOf<Map<String, String>>()
            fun collect(list: Any?) {
                val items = list as? List<*> ?: return
                for (item in items) {
                    if (item == null) continue
                    val itemSku = runCatching {
                        item.javaClass.getMethod("getProducts").invoke(item).let { products ->
                            (products as? List<*>)?.firstOrNull()
                        }
                    }.getOrNull() as? String ?: runCatching {
                        item.javaClass.getMethod("getSku").invoke(item) as? String
                    }.getOrNull()
                    val token = runCatching {
                        item.javaClass.getMethod("getPurchaseToken").invoke(item) as? String
                    }.getOrNull()
                    if (itemSku != null && token != null && (sku == null || itemSku == sku)) {
                        found.add(mapOf("sku" to itemSku, "purchaseToken" to token))
                    }
                }
            }

            // Active purchases first, then history: an Xsolla order can be
            // settled without ever appearing as active.
            queryAll(client, "queryPurchasesAsync") { active ->
                queryAll(client, "queryPurchaseHistoryAsync") { history ->
                    collect(active)
                    collect(history)
                    result.success(found)
                }
            }
        } catch (e: Throwable) {
            android.util.Log.w("XsollaBridge", "recoverPurchases failed", e)
            result.error("XSOLLA_RECOVER", e.message ?: e.javaClass.simpleName, null)
        }
    }

    /// Runs a purchase query and hands back the purchase list, whichever shape
    /// the SDK's callback uses.
    private fun queryAll(client: Any, method: String, onDone: (Any?) -> Unit) {
        try {
            val listenerClass = sdkClass("PurchasesResponseListener")
            val listener = java.lang.reflect.Proxy.newProxyInstance(
                listenerClass.classLoader,
                arrayOf(listenerClass),
            ) { _, m, args ->
                if (m.name == "onQueryPurchasesResponse" && args != null && args.size == 2) {
                    onDone(args[1])
                }
                null
            }
            val queryMethod = client.javaClass.methods.firstOrNull { it.name == method }
                ?: throw NoSuchMethodException(method)
            val params = queryMethod.parameterTypes
            if (params.size == 2) {
                queryMethod.invoke(client, params[0].let { null }, listener)
            } else {
                queryMethod.invoke(client, listener)
            }
        } catch (e: Throwable) {
            android.util.Log.d("XsollaBridge", "$method unavailable: ${e.message}")
            onDone(null)
        }
    }

    override fun onDestroy() {
        // Nothing here may outlive the activity: a pending MethodChannel.Result
        // whose engine is gone can never be answered, which is how a BUY button
        // stays disabled after the player leaves the app to pay.
        pendingResult = null
        pendingSku = null
        runCatching { executor.shutdownNow() }
        super.onDestroy()
    }

    private fun failPending(code: String, message: String) {
        val result = pendingResult
        pendingResult = null
        pendingSku = null
        result?.error(code, message, null)
    }

}
