import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Outcome of a rewarded-ad claim against the Worker.
enum RewardClaim {
  /// The Worker minted the coins; the economy stream will show them.
  granted,

  /// The Worker's daily cap is reached (HTTP 429). The Worker wins over any
  /// local count.
  limitReached,

  /// Network/server failure: nothing was granted as far as anyone knows.
  unavailable,
}

/// Outcome of a purchase verification against the Worker.
enum PurchaseVerification {
  /// The Worker verified the purchase with Google and granted it
  /// server-side — or found the receipt already granted (restore/retry),
  /// which is the same success: a grant is never applied twice.
  verified,

  /// The Worker definitively refused the purchase (unknown product, or the
  /// order's receipt belongs to a different SKU). Retrying the same
  /// token/product pairing cannot succeed.
  rejected,

  /// No verdict: transport failure, a server error, or the Worker could not
  /// get a verdict from Google. The purchase must be left unfinished and
  /// retried later. Deliberately also the mapping for HTTP 401 — see
  /// [BackendApi.verifyPurchase].
  unavailable,
}

/// HTTP client for the Cloudflare Worker backend (see `worker/`).
///
/// The Worker is the authority for everything it touches: purchases are
/// verified against the Play Developer API server-side before any grant,
/// and rewarded-ad coins are minted only by the Worker — the client never
/// writes reward coins to Firestore itself. The local daily-limit mirror
/// ([AdRewardLocal]) exists purely so the store sheet can disable its
/// button instantly; a 429 from the Worker always overrules it.
class BackendApi {
  const BackendApi();

  static const String baseUrl = 'https://api.eyeswatching-games.pp.ua';

  /// Coins granted per rewarded ad. Mirrors `AD_REWARD_COINS` in worker.js.
  static const int adRewardCoins = 10;

  /// Daily rewarded-ad cap. Mirrors `AD_DAILY_LIMIT` in worker.js.
  static const int adDailyLimit = 3;

  static const Duration _timeout = Duration(seconds: 15);

  /// POSTs JSON and returns the HTTP status, or null when the call itself
  /// failed (DNS, TLS, timeout). Never throws: every caller maps failure to
  /// its own safe outcome.
  Future<int?> _postJson(String path, Map<String, Object?> body) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest request =
          await client.postUrl(Uri.parse('$baseUrl$path')).timeout(_timeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.write(jsonEncode(body));
      final HttpClientResponse response =
          await request.close().timeout(_timeout);
      await response.drain<void>();
      return response.statusCode;
    } catch (error) {
      debugPrint('BackendApi POST $path failed: $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Claims one rewarded-ad grant for [userId] against the Worker's daily
  /// cap. The ad must already have been earned client-side; the Worker
  /// re-checks the cap from Firestore before minting anything.
  Future<RewardClaim> claimAdReward(String userId) async {
    final int? status = await _postJson('/reward-ad', <String, Object?>{
      'userId': userId,
    });
    return switch (status) {
      200 => RewardClaim.granted,
      429 => RewardClaim.limitReached,
      _ => RewardClaim.unavailable,
    };
  }

  /// Asks the Worker to verify a Play purchase against the Play Developer
  /// API and grant it server-side. This is the live grant path
  /// (`GameStore._confirmEntryWithWorker`); the client no longer writes
  /// purchase grants to Firestore itself.
  ///
  /// Status mapping mirrors the Worker's contract:
  ///  * 200 → [PurchaseVerification.verified] (granted now, or the receipt
  ///    already existed — restore/retry-safe, never granted twice)
  ///  * 404 (unknown product) / 409 (receipt conflict) →
  ///    [PurchaseVerification.rejected]: definitive for this token+product
  ///  * 401 → [PurchaseVerification.unavailable], deliberately NOT rejected:
  ///    the Worker returns 401 both for a genuinely invalid token and when
  ///    its lookup against Google fails, so the client cannot tell "bad
  ///    purchase" from "Google had a hiccup" — and must never strand a paid
  ///    order on that ambiguity
  ///  * anything else / transport failure →
  ///    [PurchaseVerification.unavailable]: retry later, and never finish
  ///    (consume/acknowledge) the Play purchase on this outcome
  Future<PurchaseVerification> verifyPurchase({
    required String purchaseToken,
    required String productId,
    required String userId,
  }) async {
    final int? status = await _postJson('/verify-purchase', <String, Object?>{
      'purchaseToken': purchaseToken,
      'productId': productId,
      'userId': userId,
    });
    return switch (status) {
      200 => PurchaseVerification.verified,
      404 || 409 => PurchaseVerification.rejected,
      _ => PurchaseVerification.unavailable,
    };
  }
}

/// Local mirror of the Worker's daily rewarded-ad counter.
///
/// UX only: it lets the store sheet grey out its ad button the moment the
/// cap is hit, without a round trip. It can lag or drift (clock changes,
/// reinstall); the Worker recounts from Firestore on every claim and its
/// 429 pins this mirror back to the cap.
abstract final class AdRewardLocal {
  static const String _dateKey = 'ntb.ad_reward_date';
  static const String _countKey = 'ntb.ad_reward_count';

  /// Local calendar day as `yyyy-MM-dd`. The Worker counts by UTC day; the
  /// mirror is allowed to disagree near midnight — the claim decides.
  static String todayKey([DateTime? now]) {
    final DateTime d = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// Ads already rewarded today per the local mirror (0 on a new day or
  /// when storage is unreadable).
  static Future<int> watchedToday() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_dateKey) != todayKey()) return 0;
      return prefs.getInt(_countKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Persists [count] as today's local mirror value.
  static Future<void> record(int count) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dateKey, todayKey());
      await prefs.setInt(_countKey, count);
    } catch (_) {
      // A failed mirror write only costs the instant-disable next open;
      // the Worker still enforces the real cap at claim time.
    }
  }
}
