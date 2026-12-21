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

  /// Play's own state, in **BillingClient's** numbering: 0 is
  /// `UNSPECIFIED_STATE`, 1 is `PURCHASED`, and 2 is `PENDING`.
  ///
  /// Checkout cancellation is reported separately as a [PlayOutcome] status; it
  /// is not a purchase state. The signed JSON uses a different numbering, so
  /// trust this field only as the value supplied by BillingClient and use
  /// [isPurchased], [isPending], and [isUnspecified] rather than literals.
  final int purchaseState;

  /// Payload and signature returned by BillingClient. This client inspects the
  /// metadata locally; it does not call Play's Developer API with the token.
  /// The fields are retained for diagnostics and possible trusted-server checks.
  final String originalJson;
  final String signature;

  /// Play completed the purchase. The only state anything may be granted on.
  bool get isPurchased => purchaseState == 1;

  /// Waiting for the payment method to clear. Real, not a failure, and Play
  /// re-delivers it once it transitions, so nothing is granted yet.
  bool get isPending => purchaseState == 2;

  /// BillingClient explicitly reported `UNSPECIFIED_STATE`.
  bool get isUnspecified => purchaseState == 0;

  /// The state value was missing or is outside the states this client handles.
  bool get isUnreadable => !isPurchased && !isPending && !isUnspecified;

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
      // **-1 when Play did not say**, distinct from BillingClient's 0 value for
      // UNSPECIFIED_STATE. Neither state is eligible for a grant.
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
/// Play's own sheet, pass the returned purchase to the configured client-side
/// verifier, and finish the transaction (consume a coin pack, acknowledge the
/// package entitlement).
///
/// Finishing tells Play the order was delivered. The app records a UID-scoped
/// local receipt before finishing, then attempts a Firestore mirror. That mirror
/// can fail, and the client verifier is not server-authoritative; see
/// `docs/payments.md` for the active flow's verification and sync boundaries.
class PlayBilling {
  PlayBilling({
    MethodChannel? channel,
    this.verify,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// Never change: `PlayBilling.kt` listens on this exact name.
  static const String channelName = 'com.eyeswatchinggames.no_tide_back/billing';

  final MethodChannel _channel;

  /// Client-side predicate applied to a Play Billing purchase callback.
  ///
  /// The current GameStore supplies local metadata/signature checks here; no
  /// Play Developer API or trusted backend is called. A null verifier means
  /// "no predicate configured" — release builds fail closed in
  /// [verifyPurchase].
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

  /// Runs the configured local predicate on [purchase]. A missing verifier is
  /// accepted only in debug builds; release builds refuse without any checks.
  Future<bool> verifyPurchase(PlayPurchase purchase) async {
    final Future<bool> Function(PlayPurchase)? checker = verify;
    if (checker == null) {
      if (kReleaseMode) {
        debugPrint(
          'PlayBilling: no local purchase predicate is configured. Release '
          'checkout is refused until the Play verifier is configured; this '
          'client-side check is not server-authoritative.',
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
