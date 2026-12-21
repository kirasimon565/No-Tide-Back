import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';
import 'package:no_tide_back/providers/auth_store_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paid economy is enabled and premium unlocks are not granted for free',
      () async {
    expect(StoreSkus.paidEconomyEnabled, isTrue);
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    final PlayerEconomyState economy = container.read(economyProvider);
    expect(economy.isSignedIn, isFalse);
    expect(economy.coins, 0);
    expect(economy.multimediaUnlocked, isFalse);

    expect(
      await container.read(economyProvider.notifier).unlockPremiumAction(10),
      isNull,
      reason: 'a paid unlock needs an account and confirmed balance',
    );
    expect(
      await container.read(economyProvider.notifier).restore(),
      isFalse,
      reason: 'a Play grant needs a signed-in account to receive it',
    );
  });
}
