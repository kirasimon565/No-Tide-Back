import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/play_billing.dart';

/// Play reports four states on a purchase, and only one of them may be granted.
///
/// Getting this wrong is expensive in both directions. Granting on `PENDING` hands
/// out goods for money that may never arrive. Reading `CANCELLED` as `PENDING`
/// tells a player their order is "still processing ... nothing more will be
/// charged", which is false: the order is dead. That exact muddle was on screen —
/// a header reading CANCELLED above a body describing a pending payment — and it
/// is what made a refund cycle look like a broken purchase.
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
    // This is the assertion that was wrong, and it cost two real purchases. In
    // the signed receipt JSON, 0 means purchased; in BillingClient's constants,
    // 1 does. The app reads BillingClient.
    final PlayPurchase bought = build(1);
    expect(bought.isPurchased, isTrue);
    expect(bought.isCancelled, isFalse);
    expect(bought.isPending, isFalse);
  });

  test('PENDING is 2 and is not a sale yet', () {
    final PlayPurchase pending = build(2);
    expect(pending.isPending, isTrue);
    expect(pending.isPurchased, isFalse);
  });

  test('UNSPECIFIED is 0 and grants nothing', () {
    // Play returns this when it has no usable state, and for a cancelled order.
    final PlayPurchase unspecified = build(0);
    expect(unspecified.isPurchased, isFalse);
    // 0 is a known state — a cancelled or voided order — so it grants nothing and
    // is not treated as an unknown one.
    expect(unspecified.isCancelled, isTrue);
    expect(unspecified.isUnspecified, isFalse);
  });

  test('a missing state becomes -1, never 0', () {
    // 0 means "Play says you paid". Defaulting a state that failed to arrive to 0
    // would grant goods off a missing field; defaulting to -1 means at worst the
    // purchase is granted on the next check, which is recoverable.
    expect(build(null).purchaseState, -1);
    expect(build('').purchaseState, -1);
    expect(build('nonsense').purchaseState, -1);
    // And it must never read as purchased: -1 is an unknown state, and an
    // unknown state is not a sale.
    expect(build(null).isPurchased, isFalse);
    expect(build(null).isUnspecified, isTrue);
  });

  test('a state that arrives as a string is still read', () {
    // Deliberately tolerant on the way in: Play's platform channel types are not
    // this app's to define, and a purchase refused because an int arrived as a
    // string is the same class of bug as one refused for a digest.
    expect(build('2').purchaseState, 2);
  });
}
