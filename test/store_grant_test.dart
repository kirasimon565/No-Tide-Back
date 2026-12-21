import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';

/// Guards the mapping retained for future trusted billing integration.
///
/// This release sells no paid products. These pure mapping assertions do not
/// exercise Play, a purchase grant, Firestore, or trusted payment verification.
void main() {
  group('store sku grants', () {
    test('every coin pack grants its advertised amount', () {
      for (final CoinPack pack in StoreSkus.coinPacks) {
        expect(
          StoreSkus.coinsForSku(pack.sku),
          pack.coins,
          reason: '${pack.sku} advertises ${pack.coins} but grants '
              '${StoreSkus.coinsForSku(pack.sku)}',
        );
      }
      expect(StoreSkus.coinPacks, isNotEmpty);
    });

    test('the reserved coin SKU amounts remain stable', () {
      expect(StoreSkus.coinsForSku(StoreSkus.coins100), 100);
      expect(StoreSkus.coinsForSku(StoreSkus.coins500), 500);
      expect(StoreSkus.coinsForSku(StoreSkus.coins1500), 1500);
    });

    test('the multimedia pack is not sellable as coins', () {
      // It is an entitlement, not a balance: if this ever returns a number the
      // purchase would credit coins instead of unlocking the package.
      expect(StoreSkus.coinsForSku(StoreSkus.multimediaPack), isNull);
    });

    test('unknown skus grant nothing', () {
      expect(StoreSkus.coinsForSku('not_a_sku'), isNull);
      expect(StoreSkus.coinsForSku(''), isNull);
    });

    test('pack skus are unique and stable', () {
      final Set<String> skus =
          StoreSkus.coinPacks.map((CoinPack p) => p.sku).toSet();
      expect(skus.length, StoreSkus.coinPacks.length);
      expect(
        skus,
        containsAll(<String>[
          StoreSkus.coins100,
          StoreSkus.coins500,
          StoreSkus.coins1500,
        ]),
      );
    });
  });
}
