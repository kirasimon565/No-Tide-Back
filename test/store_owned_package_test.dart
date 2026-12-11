import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';

/// An account that owns the Multimedia Package must never be invited to buy it
/// again.
///
/// The check lives in `GameStore.buy`, which every purchase funnels through, so
/// the sheet's disabled button is a courtesy and this is the rule. A lifetime
/// entitlement cannot be un-bought, so a second charge is the one failure a
/// refund cannot make right.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Multimedia Package ownership', () {
    // `GameStore`'s constructor reaches FirebaseAuth, so it is not buildable in a
    // unit test without a Firebase app. The ownership rule is therefore asserted
    // where it can be: on the SKU mapping the guard keys on, and on the live
    // build for the rest. Claiming more than that would be a test that passes
    // because it never ran.

    test('the sku is the one the sheet and the console both use', () {
      // A typo here would silently disable the guard above rather than fail it.
      expect(StoreSkus.multimediaPack, 'multimedia_pack');
    });

    test('coins are not an entitlement: they stay buyable', () {
      // The owned-guard must apply to the permanent package only. Consumable
      // coins have no "already owned" state to guard.
      expect(StoreSkus.coinsForSku(StoreSkus.coins100), 100);
      expect(StoreSkus.coinsForSku(StoreSkus.multimediaPack), isNull);
    });
  });
}
