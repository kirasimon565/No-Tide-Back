package com.eyeswatchinggames.no_tide_back

import android.app.Activity
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap

/**
 * Google Play Billing, spoken directly.
 *
 * The store used to be reached through RevenueCat. With a Play Console account
 * of our own there is no reason to put a third party between the app and the
 * thing that charges the card: this class is the whole rail.
 *
 * What it does, and what it deliberately does not:
 *
 *  * products: the caller passes the ids it wants; nothing about the catalogue
 *    is hard-coded here, so a new pack is a Dart-side change.
 *  * purchases: one-time products only. Coin packs are consumed so they can be
 *    bought again; the Multimedia Pack is acknowledged and kept, because it is
 *    an entitlement rather than a currency.
 *  * verification: a purchase is only finished after Dart confirms it with the
 *    Play Developer API. If Dart cannot verify, the purchase is left
 *    unacknowledged, so Play re-delivers it later instead of the player's money
 *    disappearing into a hole.
 *
 * Every callback carries the purchase's JSON so Dart has the signature, the
 * order id and the token it needs. This class never decides on its own that a
 * purchase is valid.
 */
class PlayBilling(
    private val activity: Activity,
    private val onRedeliveredPurchases: (List<Map<String, Any?>>) -> Unit,
) : PurchasesUpdatedListener {

    companion object {
        const val CHANNEL = "com.eyeswatchinggames.no_tide_back/billing"

        /** Product ids that are currency: bought, consumed, repeatable. */
        private val CONSUMABLE_PREFIXES = listOf("coins_")
    }

    private var client: BillingClient? = null

    /** The last connection complaint from Play, for the diagnostic trace. */
    @Volatile
    private var lastDisconnect: String? = null

    /** Human-readable Play response code, for the same reason. */
    private fun Int.toName(): String = when (this) {
        BillingClient.BillingResponseCode.OK -> "OK"
        BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE -> "SERVICE_UNAVAILABLE"
        BillingClient.BillingResponseCode.BILLING_UNAVAILABLE -> "BILLING_UNAVAILABLE"
        BillingClient.BillingResponseCode.ITEM_UNAVAILABLE -> "ITEM_UNAVAILABLE"
        BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> "ITEM_ALREADY_OWNED"
        BillingClient.BillingResponseCode.DEVELOPER_ERROR -> "DEVELOPER_ERROR"
        BillingClient.BillingResponseCode.ERROR -> "ERROR"
        BillingClient.BillingResponseCode.FEATURE_NOT_SUPPORTED -> "FEATURE_NOT_SUPPORTED"
        BillingClient.BillingResponseCode.USER_CANCELED -> "USER_CANCELED"
        BillingClient.BillingResponseCode.SERVICE_DISCONNECTED -> "SERVICE_DISCONNECTED"
        BillingClient.BillingResponseCode.NETWORK_ERROR -> "NETWORK_ERROR"
        else -> "CODE_$this"
    }

    private var pendingConnect: MethodChannel.Result? = null
    private var pendingBuy: MethodChannel.Result? = null

    /** Details cached per product id, so a purchase does not re-query. */
    private val details = ConcurrentHashMap<String, ProductDetails>()

    private fun isConsumable(productId: String): Boolean =
        CONSUMABLE_PREFIXES.any { productId.startsWith(it) }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ready" -> ensureConnected(result)
            "products" -> queryProducts(call.argument<List<String>>("ids") ?: emptyList(), result)
            "buy" -> {
                val productId = call.argument<String>("productId")
                if (productId.isNullOrEmpty()) {
                    result.success(mapOf("status" to "error", "message" to "missing productId"))
                } else {
                    launchPurchase(productId, result)
                }
            }
            "restore" -> restore(result)
            "finish" -> finish(
                call.argument<String>("purchaseToken"),
                call.argument<Boolean>("consume")
                    ?: isConsumable(call.argument<String>("productId") ?: ""),
                result,
            )
            else -> result.notImplemented()
        }
    }

    private fun ensureConnected(result: MethodChannel.Result) {
        val existing = client
        if (existing != null && existing.isReady) {
            result.success(true)
            return
        }
        val billing = BillingClient.newBuilder(activity)
            .setListener(this)
            // Play Billing 8 removed the no-argument form. One-time products are
            // all this game sells, so this is the equivalent declaration.
            .enablePendingPurchases(
                PendingPurchasesParams.newBuilder().enableOneTimeProducts().build(),
            )
            .build()
        client = billing
        pendingConnect = result
        billing.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(billingResult: BillingResult) {
                // A store that is not set up (no products yet, account still in
                // review) answers with an error here rather than throwing. The
                // caller needs to see it, so it is reported, not swallowed.
                val pending = pendingConnect
                pendingConnect = null
                // A bare boolean here hid the difference between "Play is not
                // available on this account" and "this install was not bought
                // through Play" - the same sentence to a player, entirely
                // different problems to fix.
                pending?.success(
                    mapOf(
                        "ok" to (billingResult.responseCode == BillingClient.BillingResponseCode.OK),
                        "code" to billingResult.responseCode,
                        "name" to billingResult.responseCode.toName(),
                        "message" to billingResult.debugMessage,
                    ),
                )
            }

            override fun onBillingServiceDisconnected() {
                // The next call reconnects; a dead service is not a failed buy.
                // Recorded anyway, so a blank diagnostic is never the answer.
                lastDisconnect = "billing service disconnected"
            }
        })
    }

    private fun queryProducts(ids: List<String>, result: MethodChannel.Result) {
        val billing = client
        if (billing == null || !billing.isReady) {
            result.success(mapOf("status" to "error", "message" to "billing not connected"))
            return
        }
        if (ids.isEmpty()) {
            result.success(mapOf("status" to "ok", "products" to emptyList<Map<String, Any?>>()))
            return
        }
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(
                ids.map {
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(it)
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build()
                },
            )
            .build()

        billing.queryProductDetailsAsync(params) { billingResult, productDetailsResult ->
            if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                result.success(
                    mapOf(
                        "status" to "error",
                        "code" to billingResult.responseCode,
                        "message" to billingResult.debugMessage,
                    ),
                )
                return@queryProductDetailsAsync
            }
            val list = productDetailsResult.productDetailsList.orEmpty()
            val out = list.mapNotNull { item ->
                details[item.productId] = item
                // Billing 8 can return several offers per product; the game sells
                // exactly one price for each, so the first is the one to show.
                val offer = item.oneTimePurchaseOfferDetailsList?.firstOrNull()
                    ?: item.oneTimePurchaseOfferDetails
                    ?: return@mapNotNull null
                mapOf(
                    "productId" to item.productId,
                    "title" to item.title,
                    "description" to item.description,
                    // Play returns the already-formatted, localised price.
                    "price" to offer.formattedPrice,
                    "priceAmountMicros" to offer.priceAmountMicros,
                    "currency" to offer.priceCurrencyCode,
                )
            }
            result.success(
                mapOf(
                    "status" to "ok",
                    "products" to out,
                    // Ids the Play project does not know yet: the player sees an
                    // honest "not for sale yet" instead of a dead button.
                    "missing" to ids.filter { id -> list.none { it.productId == id } },
                ),
            )
        }
    }

    private fun launchPurchase(productId: String, result: MethodChannel.Result) {
        val billing = client
        val item = details[productId]
        if (billing == null || !billing.isReady || item == null) {
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to "product $productId is not available in this build",
                ),
            )
            return
        }
        pendingBuy = result
        val params = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(
                listOf(
                    BillingFlowParams.ProductDetailsParams.newBuilder()
                        .setProductDetails(item)
                        .build(),
                ),
            )
            .build()
        val launched = billing.launchBillingFlow(activity, params)
        if (launched.responseCode != BillingClient.BillingResponseCode.OK) {
            pendingBuy = null
            result.success(
                mapOf(
                    "status" to "error",
                    "code" to launched.responseCode,
                    "message" to launched.debugMessage,
                ),
            )
        }
        // Otherwise the answer arrives in onPurchasesUpdated.
    }

    override fun onPurchasesUpdated(
        billingResult: BillingResult,
        purchases: MutableList<Purchase>?,
    ) {
        val pending = pendingBuy
        pendingBuy = null

        if (billingResult.responseCode == BillingClient.BillingResponseCode.USER_CANCELED) {
            pending?.success(mapOf("status" to "cancelled"))
            return
        }
        if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
            pending?.success(
                mapOf(
                    "status" to "error",
                    "code" to billingResult.responseCode,
                    "message" to billingResult.debugMessage,
                ),
            )
            return
        }
        val list = purchases.orEmpty().map { it.toMap() }
        if (pending != null) {
            pending.success(mapOf("status" to "purchases", "purchases" to list))
        } else {
            // A purchase Play re-delivered (app killed mid-purchase, a pending
            // payment that cleared later). Dart still has to verify it.
            onRedeliveredPurchases(list)
        }
    }

    private fun restore(result: MethodChannel.Result) {
        val billing = client
        if (billing == null || !billing.isReady) {
            result.success(mapOf("status" to "error", "message" to "billing not connected"))
            return
        }
        val params = QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP)
            .build()
        billing.queryPurchasesAsync(params) { billingResult, purchases ->
            if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                result.success(
                    mapOf(
                        "status" to "error",
                        "code" to billingResult.responseCode,
                        "message" to billingResult.debugMessage,
                    ),
                )
                return@queryPurchasesAsync
            }
            result.success(
                mapOf(
                    "status" to "ok",
                    "purchases" to purchases.map { it.toMap() },
                ),
            )
        }
    }

    private fun finish(token: String?, consume: Boolean, result: MethodChannel.Result) {
        val billing = client
        if (billing == null || !billing.isReady || token.isNullOrEmpty()) {
            result.success(false)
            return
        }
        if (consume) {
            val params = ConsumeParams.newBuilder().setPurchaseToken(token).build()
            billing.consumeAsync(params) { billingResult, _ ->
                result.success(billingResult.responseCode == BillingClient.BillingResponseCode.OK)
            }
            return
        }
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        billing.acknowledgePurchase(params) { billingResult ->
            result.success(billingResult.responseCode == BillingClient.BillingResponseCode.OK)
        }
    }

    fun dispose() {
        client?.endConnection()
        client = null
    }

    private fun Purchase.toMap(): Map<String, Any?> = mapOf(
        "orderId" to orderId,
        "purchaseToken" to purchaseToken,
        "purchaseState" to purchaseState,
        "acknowledged" to isAcknowledged,
        // The raw signed JSON: Dart verifies it against Play, never trusts it.
        "originalJson" to originalJson,
        "signature" to signature,
        "productIds" to products,
        "quantity" to quantity,
    )
}
