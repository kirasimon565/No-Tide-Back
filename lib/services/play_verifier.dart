import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/store_skus.dart';
import 'play_billing.dart';

/// Confirms a Google Play purchase against Play itself, so nothing is unlocked
/// on the strength of an answer the app produced for itself.
///
/// A purchase token is only proof of payment when Play says so. The check is
/// `purchases.products.get` on the Play Developer API, which needs a service
/// account with Play Console financial access — credentials that must never ship
/// inside an APK. So the call is made by the callable function
/// `verifyPlayPurchase` (see `functions/src/index.ts`), whose credentials live on
/// the server:
///
///   * the app sends the product id and the token;
///   * the function asks Play whether that token is a real, paid purchase of
///     that product;
///   * it answers `{valid: true}` or says exactly why not.
///
/// If the function is not deployed, this returns false in a release build —
/// which leaves the purchase unfinished so Play re-delivers it, rather than
/// granting a pack on an unverified token.
class PlayVerifier {
  PlayVerifier({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    http.Client? httpClient,
  })  : _firestoreOverride = firestore,
        _authOverride = auth,
        _http = httpClient ?? http.Client();

  // Resolved on first use, not on construction: `GameStore` is built during
  // widget tests before Firebase exists, and reaching for `instance` in the
  // constructor made every test that touched the store throw.
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  FirebaseFirestore? _firestore;
  FirebaseAuth? _auth;
  final http.Client _http;

  FirebaseFirestore get _db => _firestoreOverride ?? (_firestore ??= FirebaseFirestore.instance);
  FirebaseAuth get _authClient => _authOverride ?? (_auth ??= FirebaseAuth.instance);

  /// Name of the callable, deployed from `functions/`.
  static const String functionName = 'verifyPlayPurchase';

  /// The project's callable endpoint. Resolved from the Firebase options at
  /// boot by [configure], because the region is part of the URL.
  static String? _endpoint;

  /// Region the function is deployed to; must match `functions/src/index.ts`.
  static const String region = 'europe-west1';

  static void configure({required String projectId, String? regionOverride}) {
    final String r = regionOverride ?? region;
    _endpoint =
        'https://$r-$projectId.cloudfunctions.net/$functionName';
  }

  Future<bool> verify(PlayPurchase purchase) async {
    if (purchase.purchaseToken.isEmpty || purchase.productIds.isEmpty) {
      return false;
    }
    final String sku = purchase.productIds.first;

    // A grant already recorded for this account is not re-verified: payouts key
    // on the order id, and re-checking every launch would hammer the API for
    // nothing.
    try {
      if (await _alreadyGranted(sku)) return true;
    } catch (error) {
      debugPrint('PlayVerifier: grant check failed: $error');
    }

    final String? endpoint = _endpoint;
    if (endpoint == null) {
      debugPrint('PlayVerifier: no endpoint — call configure() at boot.');
      return false;
    }

    try {
      final User? user = _authClient.currentUser;
      final String? idToken = await user?.getIdToken();
      final http.Response response = await _http.post(
        Uri.parse(endpoint),
        headers: <String, String>{
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode(<String, Object?>{
          'data': <String, Object?>{
            'productId': sku,
            'purchaseToken': purchase.purchaseToken,
            'orderId': purchase.orderId,
            'packageName': StoreSkus.androidPackageName,
          },
        }),
      );
      if (response.statusCode != 200) {
        debugPrint('PlayVerifier: ${response.statusCode} ${response.body}');
        return false;
      }
      final Object? decoded = jsonDecode(response.body);
      final Object? result = decoded is Map ? decoded['result'] : null;
      if (result is Map && result['valid'] == true) return true;
      debugPrint('PlayVerifier: Play rejected the token: ${response.body}');
      return false;
    } catch (error) {
      debugPrint('PlayVerifier: verification unavailable: $error');
      return false;
    }
  }

  /// Whether Firestore already records this account as owning [sku].
  Future<bool> _alreadyGranted(String sku) async {
    final String? uid = _authClient.currentUser?.uid;
    if (uid == null) return false;
    final DocumentSnapshot<Map<String, dynamic>> snapshot =
        await _db.collection(StoreSkus.playersCollection).doc(uid).get();
    final Map<String, dynamic>? data = snapshot.data();
    if (data == null) return false;
    if (data['multimediaUnlocked'] == true) return true;
    if (data['purchasedSkus'] is List &&
        (data['purchasedSkus'] as List).contains(sku)) {
      return true;
    }
    return false;
  }
}
