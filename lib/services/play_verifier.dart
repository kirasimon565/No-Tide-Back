import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/constants/store_skus.dart';
import 'play_billing.dart';
import 'play_signature.dart';

/// Performs client-side sanity checks on a Google Play purchase callback.
///
/// It checks the Play Billing purchase state, app package, and product ID. The
/// licensing-key signature check is diagnostic only: a mismatch is reported but
/// is not treated as a server-authoritative verdict. This class does not call
/// the Play Developer API or a trusted backend, and its checks can be bypassed
/// by a modified client. Restrictive Firestore rules deny client economy writes;
/// the paid-economy switch remains off until a trusted grant/spend backend exists.
/// Presence of the licensing key does not establish trusted verification. See
/// `docs/payments.md` before enabling paid products.
class PlayVerifier {
  PlayVerifier();

  /// Reserved products whose metadata this local checker recognizes. This set
  /// does not authorize paid grants; the current release sells no products.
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

  /// True when the local signature diagnostic has a usable key. A configured
  /// key does not authorize purchase grants or enable the release store.
  static bool get isConfigured => PlaySignature.isConfigured;

  Future<bool> verify(PlayPurchase purchase) async {
    _unsignedProduct = null;
    if (purchase.purchaseToken.isEmpty) return false;
    if (purchase.productIds.isEmpty) return false;
    if (!purchase.isPurchased) {
      // Pending (2), unspecified (0), and unreadable values are all ineligible
      // for a grant. Checkout cancellation is reported separately by PlayBilling
      // and does not arrive here as a purchase object.
      debugPrint('PlayVerifier: state ${purchase.purchaseState} is not a sale');
      return false;
    }

    for (final String sku in purchase.productIds) {
      if (!knownProducts.contains(sku)) {
        debugPrint('PlayVerifier: $sku is not a product of this app');
        return false;
      }
    }

    // The callback JSON carries package/product metadata, checked locally here.
    // This is not a live Play Developer API or trusted-server verdict.
    final Map<String, Object?>? payload = _decodePayload(purchase.originalJson);
    if (payload == null) {
      debugPrint('PlayVerifier: receipt is not JSON; refusing');
      return false;
    }
    if ('${payload[_packageField] ?? ''}' != StoreSkus.androidPackageName) {
      debugPrint('PlayVerifier: receipt belongs to another package');
      return false;
    }
    // In the **receipt JSON** 0 means purchased and 1 means cancelled, which is
    // the reverse of BillingClient's constants. This is the one place the JSON
    // numbering is correct to use, and it is worth the comment.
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
      // This policy treats a local signature mismatch as a diagnostic, not a
      // refusal. That avoids blocking a Play callback when a configured public
      // key or payload encoding is wrong, but it also means the signature is not
      // an enforced security boundary. These client-side checks are not a
      // substitute for verifying the purchase token in a trusted service.
      _unsignedProduct = product;
      debugPrint(
        'PlayVerifier: local signature check failed for $product. Current '
        'client policy is non-fatal; this is not trusted server verification.',
      );
    }
    return true;
  }

  /// The product whose receipt failed the local check during the last [verify].
  ///
  /// Kept so GameStore can record the diagnostic separately from the local
  /// metadata result. It is only the latest result; a stale flag must not
  /// attribute a previous receipt's warning to a later purchase.
  String? _unsignedProduct;

  /// True when the last [verify] found a local signature mismatch for [product].
  bool signatureFailedFor(String product) {
    final bool failed = _unsignedProduct == product;
    if (failed) _unsignedProduct = null;
    return failed;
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
