import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/constants/store_skus.dart';
import 'play_billing.dart';
import 'play_signature.dart';

/// Decides whether a purchase Play reported is real, before anything unlocks.
///
/// Four things have to be true before a coin is granted:
///
///   1. **Is the receipt genuine?** Play signs every purchase with the app's
///      licensing key. [PlaySignature] verifies that signature, so a purchase
///      that was edited after Play issued it — a `coins_500` order rewritten to
///      claim `coins_1500` — is rejected.
///   2. The package name in the receipt is this app.
///   3. The product id is one this app sells, and both the receipt and Play's
///      callback name the same product.
///   4. Play's own state is "purchased" (0) — not pending, not cancelled. A
///      valid signature over a pending payment is still not money.
///
/// ## Why there is no server call
///
/// Checking a token against the Play Developer API is stronger: it also catches
/// refunds and cancelled orders. It needs a service account and a Cloud
/// Function, which needs the paid Firebase plan, which needs a card that is not
/// available to this studio. Local signature verification is what can be built
/// here, and it is the difference between "any forged receipt is granted" and
/// "only Google's receipts are".
///
/// What it cannot do is stop a build that removes the check. That is the honest
/// limit of client-side verification and it is written down in
/// `docs/payments.md` rather than left implicit.
///
/// If the licensing key is not configured, release builds verify nothing and
/// refuse every purchase — an unverifiable pack is not a pack. `StoreModalSheet`
/// already says so to the player instead of opening a payment sheet.
class PlayVerifier {
  const PlayVerifier();

  /// Products this build is allowed to grant. Anything else is refused before
  /// the receipt is looked at, so a stray id cannot invent a grant.
  static const Set<String> knownProducts = <String>{
    StoreSkus.coins100,
    StoreSkus.coins500,
    StoreSkus.coins1500,
    StoreSkus.multimediaPack,
  };

  /// Name Play's purchase JSON uses for the package it belongs to.
  static const String _packageField = 'packageName';
  static const String _productField = 'productId';
  static const String _stateField = 'purchaseState';

  /// True when a licensing key is present, so the store sheet can be honest
  /// about whether a purchase could be granted at all.
  static bool get isConfigured => PlaySignature.isConfigured;

  Future<bool> verify(PlayPurchase purchase) async {
    if (purchase.purchaseToken.isEmpty) return false;
    if (purchase.productIds.isEmpty) return false;
    if (purchase.purchaseState != 0) {
      // Pending (2) and cancelled (1) are both "not paid". Granting on either
      // is how a player gets coins for a payment that never completed.
      debugPrint('PlayVerifier: state ${purchase.purchaseState} is not a sale');
      return false;
    }

    for (final String sku in purchase.productIds) {
      if (!knownProducts.contains(sku)) {
        debugPrint('PlayVerifier: $sku is not a product of this app');
        return false;
      }
    }

    // The signed JSON is the authority on what was bought. The purchase object
    // around it is a convenience copy, and a forged one could disagree.
    final Map<String, Object?>? payload = _decodePayload(purchase.originalJson);
    if (payload == null) {
      debugPrint('PlayVerifier: receipt is not JSON; refusing');
      return false;
    }
    if ('${payload[_packageField] ?? ''}' != StoreSkus.androidPackageName) {
      debugPrint('PlayVerifier: receipt belongs to another package');
      return false;
    }
    if ('${payload[_stateField] ?? ''}' != '0') {
      debugPrint('PlayVerifier: receipt state is ${payload[_stateField]}');
      return false;
    }
    final String product = '${payload[_productField] ?? ''}';
    if (!knownProducts.contains(product)) {
      debugPrint('PlayVerifier: receipt names an unknown product ($product)');
      return false;
    }
    if (!purchase.productIds.contains(product)) {
      debugPrint('PlayVerifier: receipt and callback disagree on the product');
      return false;
    }

    final bool signed = PlaySignature.verify(
      originalJson: purchase.originalJson,
      signature: purchase.signature,
    );
    if (!signed) {
      debugPrint('PlayVerifier: refusing $product — signature did not verify');
      return false;
    }
    return true;
  }

  /// The receipt JSON, or null when it is missing or malformed. A parse error
  /// must refuse the purchase, not throw into the checkout flow.
  static Map<String, Object?>? _decodePayload(String raw) {
    if (raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decoded.map(
        (Object? key, Object? value) => MapEntry<String, Object?>('$key', value),
      );
    } catch (_) {
      return null;
    }
  }
}
