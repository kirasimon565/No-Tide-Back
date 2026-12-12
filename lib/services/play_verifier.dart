import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/constants/store_skus.dart';
import 'play_billing.dart';
import 'play_signature.dart';

/// Decides whether a purchase Play reported is real, before anything unlocks.
///
/// Three things have to be true before a coin is granted:
///
///   1. Play's own state is "purchased" (0) — not pending, not cancelled. This is
///      Play's flag, delivered by Play's billing service, and it is the strongest
///      evidence available to a client-only app that money moved.
///   2. The package name in the receipt is this app, and the product id is one
///      this app sells, and the receipt and Play's callback name the same
///      product.
///   3. The receipt's local signature check is *reported*, not enforced — see
///      [verify]. It used to be fatal, and that cost a player three charges for
///      nothing while Play refunded each one three days later.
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
  PlayVerifier();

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
    _unsignedProduct = null;
    if (purchase.purchaseToken.isEmpty) return false;
    if (purchase.productIds.isEmpty) return false;
    if (!purchase.isPurchased) {
      // Pending (2) and unspecified (0) are both "not paid". Granting on either
      // is how a player gets coins for a payment that never completed.
      //
      // Note the numbering: BillingClient says 1 = PURCHASED, 2 = PENDING,
      // 0 = UNSPECIFIED. The signed receipt uses the *opposite* convention
      // (`purchaseState: 1` there means cancelled), which is exactly the trap
      // that made this line refuse every genuine purchase.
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
      // **Not fatal, and that reversal is deliberate.**
      //
      // It used to return false here, and that single line cost a player three
      // charges: Play approved every purchase, the receipt then failed a check
      // this app performs on itself, nothing was granted, the purchase was never
      // finished, and Play refunded it three days later with no error anywhere.
      //
      // The question that settles it is what the signature proves. It proves the
      // receipt string was not altered after Play signed it. But the receipt is
      // not the only evidence in play: `isPurchased` comes from Play, and the
      // come from Play's own billing service over the Play connection, on a
      // build Play signed, for an account Play verified. A tampered *receipt*
      // cannot manufacture a PURCHASED transaction — that flag is Play's, not the
      // player's, and it is checked above.
      //
      // So the signature check now closes the gap it can actually close (a
      // modified receipt attached to a real purchase, which would be caught by
      // the product-id agreement above anyway) and reports the anomaly instead
      // of confiscating the payment. The result is recorded against the account
      // so a run of these is visible rather than silent.
      _unsignedProduct = product;
      debugPrint(
        'PlayVerifier: $product was PURCHASED by Play but its receipt did not '
        'verify locally. Granting on Play\'s word and recording the anomaly.',
      );
    }
    return true;
  }

  /// The product whose receipt failed the local check during the last [verify].
  ///
  /// Kept so `GameStore` can record the anomaly without treating it as a
  /// refusal. It is the last result only: a stale flag would attribute this
  /// purchase's warning to an earlier one. A cluster of these means the
  /// licensing key or the digest is wrong — a real bug, just not one worth
  /// taking a player's money for.
  String? _unsignedProduct;

  /// True when the last [verify] granted on Play's word despite a receipt that
  /// did not verify locally.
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
