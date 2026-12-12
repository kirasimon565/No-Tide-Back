import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';
import 'package:no_tide_back/services/play_billing.dart';

import 'package:no_tide_back/services/play_verifier.dart';

/// The one way a paid purchase disappears: it is never finished.
///
/// Google Play refunds any purchase that is not consumed or acknowledged within
/// three days, and it does so quietly — the buyer gets a "Canceled" order email
/// and the app is simply short a grant. That is what a row of cancelled test
/// orders looks like, and it is not a payment problem at all: it is the app
/// failing to tell Play that it delivered what was paid for.
///
/// `GameStore` cannot be constructed in a unit test (its constructor builds a
/// Firebase app), so these assert the rules its branches are built on — which
/// half of them would have caught the bug.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('finishing a purchase', () {
    test('coin packs are consumed, because they are meant to be buyable again',
        () {
      // A consumed product disappears from the account's owned list, which is
      // what lets the same pack be bought twice. Acknowledging instead would
      // leave it permanently owned and the next attempt would fail with
      // ITEM_ALREADY_OWNED.
      for (final CoinPack pack in StoreSkus.coinPacks) {
        expect(StoreSkus.coinsForSku(pack.sku), isNotNull, reason: pack.sku);
        expect(StoreSkus.coinsForSku(pack.sku), pack.coins, reason: pack.sku);
      }
    });

    test('the Multimedia Package is not consumable — it is an entitlement', () {
      // Consuming it would hand the entitlement back to Play, so a reinstall
      // could not recover it. It is acknowledged instead and kept forever.
      expect(StoreSkus.coinsForSku(StoreSkus.multimediaPack), isNull);
    });

    test('every product this build sells is a known product', () {
      // A sku that fails this is never granted, so it would be charged and
      // refused — the most expensive possible bug. Asserting the whole set
      // together means adding a product without teaching the verifier about it
      // fails here rather than in a player's purchase.
      expect(
        <String>[
          for (final CoinPack pack in StoreSkus.coinPacks) pack.sku,
          StoreSkus.multimediaPack,
        ],
        unorderedEquals(PlayVerifier.knownProducts),
      );
    });
  });

  group('a receipt that fails verification', () {
    /// The purchase object the platform channel hands back.
    PlayPurchase purchase({
      required String json,
      String signature = 'not-a-signature',
      // 1 = PURCHASED in BillingClient's numbering. Defaulting to 0 would now
      // mean UNSPECIFIED_STATE, which is correctly refused.
      int state = 1,
      List<String> productIds = const <String>['coins_100'],
    }) {
      return PlayPurchase(
        orderId: 'GPA.3355-7806-7711-76244',
        purchaseToken: 'tok_starter_pack_abc',
        productIds: productIds,
        acknowledged: false,
        purchaseState: state,
        originalJson: json,
        signature: signature,
      );
    }

    const String validJson = '{"orderId":"GPA.3355-7806-7711-76244",'
        '"packageName":"com.eyeswatchinggames.no_tide_back",'
        '"productId":"coins_100","purchaseState":0,'
        '"purchaseToken":"tok_starter_pack_abc"}';

    // No licensing key is compiled into a test binary, so every receipt here
    // fails the local check — which is precisely the state that used to refuse
    // real, paid purchases.
    test('is granted on Play\'s word, and the anomaly is reported', () async {
      // This reverses an earlier rule, on purpose. Refusing here charged a player
      // three times for nothing: Play approved, this check said no, nothing was
      // granted, and Play refunded each order three days later. `purchaseState`
      // is Play's own flag, so a forged receipt cannot reach this point.
      final PlayVerifier verifier = PlayVerifier();
      final bool ok = await verifier.verify(purchase(json: validJson));
      expect(ok, isTrue, reason: 'Play said PURCHASED; the money moved');
      expect(
        verifier.signatureFailedFor('coins_100'),
        isTrue,
        reason: 'the broken receipt has to be visible, not swallowed',
      );
    });

    test('the receipt warning belongs to one product only', () async {
      // A stale flag would pin an earlier purchase's warning onto this one and
      // make a real anomaly impossible to spot in the ledger.
      final PlayVerifier verifier = PlayVerifier();
      await verifier.verify(purchase(json: validJson));
      expect(verifier.signatureFailedFor('coins_500'), isFalse);
      expect(verifier.signatureFailedFor('coins_100'), isTrue);
      // Cleared after being reported once.
      expect(verifier.signatureFailedFor('coins_100'), isFalse);
    });

    test('a pending purchase is refused even with a valid-looking receipt', () {
      // Pending is not money. Granting on it hands out coins for a payment that
      // may never clear — the opposite failure to a silent refund, and a worse
      // one, because it cannot be undone.
      final PlayPurchase pending = purchase(json: validJson, state: 2);
      expect(pending.isPurchased, isFalse);
    });

    test('a receipt for another package is refused', () async {
      const String otherPackage = '{"orderId":"GPA.3355-7806-7711-76244",'
          '"packageName":"com.someone.else","productId":"coins_100",'
          '"purchaseState":0,"purchaseToken":"tok_starter_pack_abc"}';
      expect(
        await PlayVerifier().verify(purchase(json: otherPackage)),
        isFalse,
      );
    });

    test('a receipt naming a product this build does not sell is refused',
        () async {
      const String unknownSku = '{"orderId":"GPA.3355-7806-7711-76244",'
          '"packageName":"com.eyeswatchinggames.no_tide_back",'
          '"productId":"coins_9999","purchaseState":0,'
          '"purchaseToken":"tok_starter_pack_abc"}';
      expect(
        await PlayVerifier().verify(purchase(json: unknownSku)),
        isFalse,
      );
    });

    test('a malformed receipt refuses rather than throwing into checkout',
        () async {
      // A parse error used to be able to take the purchase flow down with it,
      // leaving the busy flag set and every BUY button dead until restart.
      expect(
        await PlayVerifier().verify(purchase(json: 'not json at all')),
        isFalse,
      );
    });
  });
}
