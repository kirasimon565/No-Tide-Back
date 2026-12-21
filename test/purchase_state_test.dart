import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/play_billing.dart';

/// BillingClient reports purchase-state values, and only PURCHASED may be granted.
///
/// Checkout cancellation is a separate input from BillingClient purchase state.
/// Only PURCHASED is eligible for a grant; PENDING, UNSPECIFIED, and unreadable
/// states must not be presented as a completed order.
void main() {
  PlayPurchase build(Object? state) {
    return PlayPurchase.fromMap(<String, Object?>{
      'orderId': 'GPA.3396-4391-8375-02515',
      'purchaseToken': 'tok_multimedia_pack',
      'productIds': <String>['multimedia_pack'],
      'acknowledged': false,
      'purchaseState': state,
    })!;
  }

  test('PURCHASED is 1 — BillingClient numbering, not the receipt JSON', () {
    // BillingClient and the signed receipt JSON use different numbering: 0
    // means purchased in the receipt JSON, while BillingClient uses 1. This app
    // reads the BillingClient value from the platform channel.
    final PlayPurchase bought = build(1);
    expect(bought.isPurchased, isTrue);
    expect(bought.isPending, isFalse);
  });

  test('PENDING is 2 and is not a sale yet', () {
    final PlayPurchase pending = build(2);
    expect(pending.isPending, isTrue);
    expect(pending.isPurchased, isFalse);
  });

  test('UNSPECIFIED is 0 and grants nothing', () {
    final PlayPurchase unspecified = build(0);
    expect(unspecified.isPurchased, isFalse);
    expect(unspecified.isUnspecified, isTrue);
    expect(unspecified.isUnreadable, isFalse);
  });

  test('a missing state becomes -1, never 0', () {
    // 0 is BillingClient's explicit UNSPECIFIED_STATE. A missing or malformed
    // field uses -1 so it cannot be confused with any defined state.
    expect(build(null).purchaseState, -1);
    expect(build('').purchaseState, -1);
    expect(build('nonsense').purchaseState, -1);
    // And it must never read as purchased: -1 is an unknown state, and an
    // unknown state is not a sale.
    expect(build(null).isPurchased, isFalse);
    expect(build(null).isUnspecified, isFalse);
    expect(build(null).isUnreadable, isTrue);
  });

  test('a state that arrives as a string is still read', () {
    // Deliberately tolerant on the way in: Play's platform channel types are not
    // this app's to define, and a purchase refused because an int arrived as a
    // string is the same class of bug as one refused for a digest.
    expect(build('2').purchaseState, 2);
  });
}
