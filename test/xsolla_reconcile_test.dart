import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the server-side reconciler against the mistakes that cost real money
/// here: granting an order that was not completed, and granting the same order
/// twice.
///
/// The function itself runs on Firebase, so CI checks it by reading it. The
/// assertions are deliberately about invariants, not formatting.
void main() {
  final File source = File('functions/index.js');

  test('the reconciler exists and is deployed by firebase.json', () {
    expect(source.existsSync(), isTrue, reason: 'functions/index.js missing');
    final String config = File('firebase.json').readAsStringSync();
    expect(config, contains('"functions"'));
  });

  test('only completed transactions are granted', () {
    final String code = source.readAsStringSync();
    // A pending or cancelled order must never credit anything.
    expect(code, contains("['done', 'completed', 'transferred']"));
    expect(code, contains('if (!completed) return'));
  });

  test('grants are idempotent through a transaction-scoped ledger row', () {
    final String code = source.readAsStringSync();
    expect(code, contains(".collection('purchases')"));
    expect(code, contains('xsolla_\${transactionId}'));
    // The existence check and the write must share one transaction, otherwise a
    // replay can credit twice.
    expect(code, contains('runTransaction'));
    expect(code, contains("if ((await tx.get(ledger)).exists) return 'already'"));
  });

  test('a caller can only claim their own player document', () {
    final String code = source.readAsStringSync();
    expect(code, contains('verifyIdToken'));
    expect(code, contains('callerUid'));
    expect(code, isNot(contains('req.body.uid')), reason:
        'a uid from the request body would let any player claim any order');
  });

  test('the merchant API key is a secret, never an inline value', () {
    final String code = source.readAsStringSync();
    expect(code, contains("defineSecret('XSOLLA_API_KEY')"));
    expect(code, isNot(contains('api_key=')));
    expect(code, contains('Buffer.from('), reason:
        'credentials are assembled at runtime from the secret');
  });

  test('the coin amounts match the app', () {
    final String code = source.readAsStringSync();
    expect(code, contains('coins_100: 100'));
    expect(code, contains('coins_500: 500'));
    expect(code, contains('coins_1500: 1500'));
  });
}
