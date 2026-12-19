import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One product as Google Play describes it.
///
/// The price is Play's own formatted string, already localised and already
/// including tax — the sheet shows what the player will actually be charged
/// rather than a hard-coded "$2.99".
@immutable
class PlayProduct {
  const PlayProduct({
    required this.productId,
    required this.title,
    required this.description,
    required this.price,
  });

  final String productId;
  final String title;
  final String description;
  final String price;

  static PlayProduct? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final String id = '${raw['productId'] ?? ''}';
    if (id.isEmpty) return null;
    return PlayProduct(
      productId: id,
      title: '${raw['title'] ?? id}',
      description: '${raw['description'] ?? ''}',
      price: '${raw['price'] ?? ''}',
    );
  }
}

/// A purchase Play reported, before anything is granted.
@immutable
class PlayPurchase {
  const PlayPurchase({
    required this.orderId,
    required this.purchaseToken,
    required this.productIds,
    required this.acknowledged,
    required this.purchaseState,
    required this.originalJson,
    required this.signature,
  });

  final String orderId;
  final String purchaseToken;
  final List<String> productIds;
  final bool acknowledged;

  /// Play's own state, in **BillingClient's** numbering.
  ///
  ///   0 — UNSPECIFIED_STATE (Play omitted the field, or the order was cancelled)
  ///   1 — PURCHASED
  ///   2 — PENDING (waiting for payment to clear)
  ///
  /// These are *not* the numbers in the signed receipt. In the JSON, `1` means
  /// cancelled and `0` means purchased — the reverse — and BillingClient's own
  /// `getPurchaseState()` masks the JSON value down to 1 or 2, with 0 never
  /// returned. Trusting the JSON's numbering cost a paying tester two purchases
  /// and a night of guessing: every good purchase arrived here as "state 1",
  /// which this code read as cancelled. Use [isPurchased] and friends rather
  /// than comparing against a literal.
  final int purchaseState;

  /// Play's signed payload. Verification talks to Play about the *token*; the
  /// JSON and signature are kept so a server can check them too.
  final String originalJson;
  final String signature;

  /// Play completed the purchase. The only state anything may be granted on.
  bool get isPurchased => purchaseState == 1;

  /// Waiting for the payment method to clear. Real, not a failure, and Play
  /// re-delivers it once it transitions, so nothing is granted yet.
  bool get isPending => purchaseState == 2;

  /// A state this app could not read at all (Play omitted the field, so the
  /// parse above produced -1). Distinct from 0, which Play does use.
  ///
  /// Treated as "not paid" — the safe direction, because granting on an unknown
  /// state is goods for free.
  bool get isUnspecified =>
      purchaseState != 0 && purchaseState != 1 && purchaseState != 2;

  /// A cancelled or voided order. Play reports it as 0; a cancelled order is not
  /// returned by `queryPurchases` at all.
  bool get isCancelled => purchaseState == 0;

  static PlayPurchase? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final String token = '${raw['purchaseToken'] ?? ''}';
    if (token.isEmpty) return null;
    final List<String> ids = <String>[
      if (raw['productIds'] is List)
        for (final Object? id in raw['productIds'] as List) '$id',
    ];
    return PlayPurchase(
      orderId: '${raw['orderId'] ?? ''}',
      purchaseToken: token,
      productIds: ids,
      acknowledged: raw['acknowledged'] == true,
      // **-1 when Play did not say**, never 0.
      //
      // 0 means PURCHASED, and defaulting an unreadable state to it would grant
      // goods off a field that failed to arrive. The failure mode of the other
      // default is a purchase that is not granted until the next check, which is
      // recoverable; this one is not.
      purchaseState: raw['purchaseState'] is int
          ? raw['purchaseState'] as int
          : int.tryParse('${raw['purchaseState'] ?? ''}') ?? -1,
      originalJson: '${raw['originalJson'] ?? ''}',
      signature: '${raw['signature'] ?? ''}',
    );
  }
}

/// The outcome of one purchase attempt.
@immutable
class PlayOutcome {
  const PlayOutcome({
    required this.status,
    this.purchases = const <PlayPurchase>[],
    this.message,
  });

  /// `purchases`, `cancelled` or `error`.
  final String status;
  final List<PlayPurchase> purchases;
  final String? message;

  bool get isPurchase => status == 'purchases' && purchases.isNotEmpty;
  bool get isCancelled => status == 'cancelled';
}

/// Google Play Billing, direct.
///
/// Everything the store needs is behind this class: query the catalogue, open
/// Play's own purchase sheet, verify what came back, and only then finish the
/// transaction (consume a coin pack, acknowledge the pack's entitlement).
///
/// **Why verification matters here.** Once the purchase is finished — consumed
/// or acknowledged — Play considers it delivered and the player cannot be
/// refunded by replaying it. So the order is always: buy → verify with Play →
/// grant locally and in Firestore → finish. A verification that cannot run
/// leaves the purchase *unfinished*, which means Play re-delivers it later
/// instead of the player losing the money.
class PlayBilling {
  PlayBilling({
    MethodChannel? channel,
    this.verify,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// Never change: `PlayBilling.kt` listens on this exact name.
  static const String channelName = 'com.eyeswatchinggames.no_tide_back/billing';

  final MethodChannel _channel;

  /// Confirms a purchase with the Play Developer API.
  ///
  /// Returns true only when Play itself says the token is a real, paid purchase.
  /// A null verifier means "no verification configured" — which is only
  /// acceptable in debug builds, and is reported as such by [canCharge].
  final Future<bool> Function(PlayPurchase purchase)? verify;

  /// Fired when Play re-delivers a purchase that was never finished.
  void Function(List<PlayPurchase> purchases)? onRedelivered;

  bool _listening = false;

  /// Products Play has actually served for this build, keyed by id.
  final Map<String, PlayProduct> _products = <String, PlayProduct>{};

  PlayProduct? product(String id) => _products[id];

  /// Why the last catalogue query failed, or null when it did not.
  ///
  /// "Google Play found no items" is the single most common report from a
  /// sideloaded build, and it has three completely different causes: no Play
  /// connection (a sideload), a product id Play does not know, or an app that is
  /// not licensed for this account. Only a code distinguishes them.
  String? lastCatalogueError;

  /// True when the platform channel answered: the billing client connected and
  /// the Play project served at least one product.
  ///
  /// Until the Play Console products exist this is false, and the sheet says so
  /// in as many words instead of showing a BUY button that cannot work.
  bool get canCharge => _products.isNotEmpty;

  Future<bool> ready() async {
    _listen();
    try {
      // `ready` used to answer with a bare bool. It answers with the code now so
      // a failed connection can name itself.
      final Object? raw = await _channel.invokeMethod<Object?>('ready');
      if (raw is bool) return raw;
      final Map<Object?, Object?>? map =
          raw is Map ? raw.cast<Object?, Object?>() : null;
      final bool ok = map?['ok'] == true;
      if (!ok) {
        lastCatalogueError = '${map?['name'] ?? map?['code'] ?? '?'} '
                '${map?['message'] ?? ''}'
            .trim();
        debugPrint('PlayBilling.ready: $lastCatalogueError');
      }
      return ok;
    } on PlatformException catch (error) {
      debugPrint('PlayBilling.ready: ${error.code} ${error.message}');
      return false;
    } on MissingPluginException {
      // Not an Android build (tests, desktop). Nothing to charge.
      return false;
    }
  }

  /// Loads the catalogue for [ids]. Ids Play does not know are simply absent.
  Future<List<PlayProduct>> loadProducts(List<String> ids) async {
    if (ids.isEmpty) return const <PlayProduct>[];
    await ready();
    try {
      final Map<String, Object?>? raw = await _channel.invokeMapMethod<String, Object?>(
        'products',
        <String, Object?>{'ids': ids},
      );
      if (raw == null || '${raw['status'] ?? ''}' != 'ok') {
        lastCatalogueError =
            '${raw?['name'] ?? raw?['code'] ?? '?'} ${raw?['message'] ?? ''}'.trim();
        debugPrint('PlayBilling.loadProducts: $lastCatalogueError');
        return const <PlayProduct>[];
      }
      final List<PlayProduct> loaded = <PlayProduct>[
        for (final Object? item in (raw['products'] as List? ?? <Object?>[]))
          if (PlayProduct.fromMap(item) case final PlayProduct p) p,
      ];
      for (final PlayProduct p in loaded) {
        _products[p.productId] = p;
      }
      return loaded;
    } on PlatformException catch (error) {
      debugPrint('PlayBilling.loadProducts: ${error.code} ${error.message}');
      return const <PlayProduct>[];
    } on MissingPluginException {
      return const <PlayProduct>[];
    }
  }

  /// Opens Play's purchase sheet for [productId].
  Future<PlayOutcome> buy(String productId) async {
    try {
      final Map<String, Object?>? raw = await _channel.invokeMapMethod<String, Object?>(
        'buy',
        <String, Object?>{'productId': productId},
      );
      return _outcome(raw);
    } on PlatformException catch (error) {
      return PlayOutcome(status: 'error', message: '${error.code}: ${error.message}');
    } on MissingPluginException {
      return const PlayOutcome(
        status: 'error',
        message: 'This build has no Google Play billing on this device.',
      );
    }
  }

  /// Everything this account still owns, so a reinstall is not a loss.
  Future<List<PlayPurchase>> restore() async {
    try {
      final Map<String, Object?>? raw = await _channel.invokeMapMethod<String, Object?>('restore');
      if ('${raw?['status'] ?? ''}' != 'ok') return const <PlayPurchase>[];
      return _purchases(raw?['purchases']);
    } on PlatformException catch (error) {
      debugPrint('PlayBilling.restore: ${error.code} ${error.message}');
      return const <PlayPurchase>[];
    } on MissingPluginException {
      return const <PlayPurchase>[];
    }
  }

  /// Tells Play the transaction is delivered. Coin packs are consumed (so they
  /// can be bought again); entitlements are acknowledged and kept.
  Future<bool> finish(PlayPurchase purchase,
      {required String productId, required bool consume}) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>('finish', <String, Object?>{
        'purchaseToken': purchase.purchaseToken,
        'productId': productId,
        'consume': consume,
      });
      return ok ?? false;
    } on PlatformException catch (error) {
      debugPrint('PlayBilling.finish: ${error.code} ${error.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Verifies [purchase] with Play. Without a verifier this only succeeds in a
  /// debug build: a release build must never grant on an unverified purchase.
  Future<bool> verifyPurchase(PlayPurchase purchase) async {
    final Future<bool> Function(PlayPurchase)? checker = verify;
    if (checker == null) {
      if (kReleaseMode) {
        debugPrint(
          'PlayBilling: refusing to grant an unverified purchase in release. '
          'Configure Play Developer API verification.',
        );
        return false;
      }
      return true;
    }
    try {
      return await checker(purchase);
    } catch (error) {
      debugPrint('PlayBilling.verifyPurchase: $error');
      return false;
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method != 'redelivered') return;
      final Map<Object?, Object?>? args = call.arguments as Map<Object?, Object?>?;
      final List<PlayPurchase> purchases = _purchases(args?['purchases']);
      if (purchases.isNotEmpty) onRedelivered?.call(purchases);
    });
  }

  PlayOutcome _outcome(Map<String, Object?>? raw) {
    final String status = '${raw?['status'] ?? 'error'}';
    return PlayOutcome(
      status: status,
      purchases: _purchases(raw?['purchases']),
      message: raw?['message'] == null ? null : '${raw?['message']}',
    );
  }

  List<PlayPurchase> _purchases(Object? raw) {
    if (raw is! List) return const <PlayPurchase>[];
    return <PlayPurchase>[
      for (final Object? item in raw)
        if (PlayPurchase.fromMap(item) case final PlayPurchase p) p,
    ];
  }

  /// The Debug-only helper the store sheet uses to show what Play answered.
  String describe(Object? raw) =>
      raw == null ? 'no answer' : const JsonEncoder().convert(raw);
}
