import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';

/// Guards the mapping between what the shop advertises and what a completed
/// purchase actually grants.
///
/// A mismatch here is invisible until someone is charged: the sheet would show
/// "500 COINS" while [StoreSkus.coinsForSku] credited a different number, or
/// nothing at all. The grants themselves are exercised on-device by the store's
/// self-test, which writes to Firestore through the same path.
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

    test('the coin amounts are the ones priced in both stores', () {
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
