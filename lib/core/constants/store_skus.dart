/// Store identifiers. These strings are load-bearing: they are the product ids
/// in Play Console, the strings `PlayBilling.kt` asks Play for, and the keys the
/// purchase ledger is written under. Change one and it must change in all three
/// places at once.
abstract final class StoreSkus {
  // ---------------------------------------------------------------- products
  static const String coins100 = 'coins_100';
  static const String coins500 = 'coins_500';
  static const String coins1500 = 'coins_1500';
  static const String multimediaPack = 'multimedia_pack';

  /// Fail-closed release policy until a trusted Play grant/spend backend is
  /// deployed and Firestore rules have a server-owned authorization path.
  /// Changing this requires the backend, not just a client build.
  static const bool paidEconomyEnabled = false;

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

  /// What to call a product in a sentence the player reads.
  ///
  /// Used by the store's pending-payment notice, which has to name what is still
  /// clearing — an order id means nothing to a player who just paid.
  static String displayName(String sku) => switch (sku) {
        coins100 => 'The 100-coin Starter Pack',
        coins500 => 'The 500-coin Relay Pack',
        coins1500 => 'The 1,500-coin Deep Water Pack',
        multimediaPack => 'The Multimedia Package',
        _ => 'A purchase',
      };

  static int? coinsForSku(String sku) => switch (sku) {
        coins100 => coins100Amount,
        coins500 => coins500Amount,
        coins1500 => coins1500Amount,
        _ => null,
      };

  // ------------------------------------------------------------ Play billing
  // Purchases go directly through Google Play Billing in `PlayBilling.kt`.
  // `PlayVerifier` performs client-side metadata checks only; there is no
  // trusted Developer API verification endpoint in this repository. See
  // `docs/payments.md` before enabling paid products.

  /// The Android package name embedded in Play purchase data and used by the
  /// local checks (and by any future trusted Play Developer API verifier).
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
