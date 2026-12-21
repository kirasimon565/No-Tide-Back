import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/store_skus.dart';
import 'package:no_tide_back/providers/auth_store_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('included premium actions work for signed-out players without a balance',
      () async {
    expect(StoreSkus.paidEconomyEnabled, isFalse);
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);

    final PlayerEconomyState economy = container.read(economyProvider);
    expect(economy.isSignedIn, isFalse);
    expect(economy.coins, 0);
    expect(economy.multimediaUnlocked, isTrue);

    expect(
      await container.read(economyProvider.notifier).unlockPremiumAction(10),
      isTrue,
      reason: 'safe-mode content must not depend on Firebase Auth or Firestore',
    );
  });
}
