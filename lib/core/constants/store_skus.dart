/// Store identifiers. These strings are load-bearing: they are shared between
/// Dart, RevenueCat and all three app stores.
abstract final class StoreSkus {
  // ---------------------------------------------------------------- products
  static const String coins100 = 'coins_100';
  static const String coins500 = 'coins_500';
  static const String coins1500 = 'coins_1500';
  static const String multimediaPack = 'multimedia_pack';

  static const int coins100Amount = 100;
  static const int coins500Amount = 500;
  static const int coins1500Amount = 1500;

  static const List<CoinPack> coinPacks = <CoinPack>[
    CoinPack(
      sku: coins100,
      coins: coins100Amount,
      title: 'Starter Pack',
      tag: 'STARTER',
      blurb: 'Enough for a premium choice and a decryption boost.',
    ),
    CoinPack(
      sku: coins500,
      coins: coins500Amount,
      title: 'Relay Pack',
      tag: 'MOST POPULAR',
      blurb: 'Unlock every premium choice across a full episode.',
    ),
    CoinPack(
      sku: coins1500,
      coins: coins1500Amount,
      title: 'Deep Water Pack',
      tag: 'BEST VALUE',
      blurb: 'Never think about coins again this season.',
    ),
  ];

  static int? coinsForSku(String sku) => switch (sku) {
        coins100 => coins100Amount,
        coins500 => coins500Amount,
        coins1500 => coins1500Amount,
        _ => null,
      };

  // ------------------------------------------------------- RevenueCat config
  static const String revenueCatAndroidKey = String.fromEnvironment(
    'REVENUECAT_ANDROID_KEY',
    defaultValue: '',
  );

  /// RevenueCat's Test Store (`test_…`). When set, every rail uses it and a BUY
  /// opens RevenueCat's own chooser — successful / failed / cancelled — instead
  /// of a store sheet. Debug and internal builds only: it never charges.
  static const String revenueCatTestKey = String.fromEnvironment(
    'REVENUECAT_TEST_KEY',
    defaultValue: '',
  );

  /// Store-specific RevenueCat keys, selected by installer package.
  static const Map<String, String> installerKeys = <String, String>{
    'com.amazon.venezia': 'amzn_XUdUqitSlOeKWirdenGzoprIiQm',
    'com.sec.android.app.samsungapps': 'galx_iMWOSEVoUdbxVRxYTccusGpkLlH',
  };

  /// The Play package name, as the Developer API wants it in the request body.
  static const String androidPackageName =
      'com.eyeswatchinggames.no_tide_back';

  // --------------------------------------------------------------- Firestore
  static const String playersCollection = 'players';
}

class CoinPack {
  const CoinPack({
    required this.sku,
    required this.coins,
    required this.title,
    required this.tag,
    required this.blurb,
  });

  final String sku;
  final int coins;
  final String title;
  final String tag;
  final String blurb;
}
