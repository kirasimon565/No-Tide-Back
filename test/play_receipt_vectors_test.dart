import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/play_signature.dart';

/// Real receipts, signed by an implementation that is not this one.
///
/// The key and both signatures below were produced with OpenSSL (`openssl dgst
/// -sha1|-sha256 -sign`) over exactly [payload]. That matters: the earlier
/// vectors were generated the same way but for SHA-1 only, so when receipts
/// stopped verifying there was nothing in the suite that could say whether the
/// fault was the digest, the key, or the receipt itself.
///
/// Two signatures exist over the *same* payload because Play does not promise
/// which digest it signs with. A verifier that knows only one refuses every
/// genuine purchase on the build where the other is used, and refuses silently —
/// which is the failure this file exists to catch.
void main() {
  const String key = '-----BEGIN PUBLIC KEY-----\n'
      'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAyZdaoN96a5KUSKWhQwPU\n'
      'WZw68zCPPWwCynIraBwthii9DcPMaYxpVnx8R3C58ieoUXdqITrqRRU3jTk3n6t4\n'
      'Ge5U2LDvEBWWuhUYmBIIvEql1EY5jvh7NDtqsVO+ZNe9r5bgwlvYfbkQiBXEdosO\n'
      '+/X75SBBmO9fW3TLtz9tDCKpQ2F2P+FOcB3r5lMd6/ZoZjOIBBLpEwN0cSpM6pah\n'
      'SSjlJFDM3kq/9k/k+GJYm3+Akoz5V8/zwGJvNc5ce5jEh+A5W6mFHnn1fl1xc1bc\n'
      'sTzh94gAw1dUgIoBhDGm6NfWwCKT51hNIrQjCMmzf6VH81CauxuZLPGUCCxrngZY\n'
      'cQIDAQAB\n'
      '-----END PUBLIC KEY-----';

  const String payload = '{"orderId":"GPA.3355-7806-7711-76244",'
      '"packageName":"com.eyeswatchinggames.no_tide_back",'
      '"productId":"coins_100","purchaseTime":1765400000000,'
      '"purchaseState":0,"purchaseToken":"tok_starter_pack_abc",'
      '"quantity":1,"acknowledged":false}';

  /// `openssl dgst -sha1 -sign k.pem payload.json`, base64 encoded.
  const String sha1Signature =
      'rED3ox+VgFvSsYpW48f5If7r0MJWSzo7TfdH9EcE4oglhIDyMh4XvuIx5eQrga9qNyLHu1yue1'
      'dVTMinpkaoxQEmi/VLaxjhpz7Md3AXWo/INLyF3eYInRg+WVhhJzOpsB5f2dEmbDfYJg/HNrks'
      'gr0bLuRekEytdBwUqDtr8357on8tNchJT6CB8PENDanRJSH/cQmPCCi/UmmB2RwC8IvUVpUF5m'
      'L1YgIlPow4ZvM3XxAE+y/aNRGDmzawlFSkX63ag6cBuqNCAhZD7FYLEWeKlgzvKqYfLpikqjjz'
      'nxglyYOpMA3JtQvyewp34NWkRjp1VABjM1l2AW5ZVlgySQ==';

  /// `openssl dgst -sha256 -sign k.pem payload.json`, base64 encoded.
  const String sha256Signature =
      'p6m1EBkT0GcxFY3nHsnq62izNdAO8Lrc2WiBjrlBsySQ1ThgtgorAR0QkJEmy/SWKZCQi5X8Cl'
      'G3yOvcDcmSfptHZId34SgYZlKtRQy30UrWVo8Jrb6/2EXABjeUCC+a/YVdxyH7BHtsFZ78G37C'
      'A5jBms284KHpJVjU40dt3h4OwzP4LgDMyzuMyFtn0/spVFCN2WXCkClTKWoANxtMBf5vUYZman'
      'RN/cGSAY9etb0KHM7tDEaS15DGGjJ4c8klFuthtKHCzlOG8nEi9ru1soRCyDiniTRhGGrR1jCT'
      'W9JB6KUXPdwTiMhp0MlePztGjRTMOFW7NR0HNVqfYB6GDA==';

  setUp(() => PlaySignature.overrideKey(key));
  tearDown(() => PlaySignature.overrideKey(null));

  test('a SHA-1 signed receipt verifies', () async {
    expect(
      PlaySignature.verify(originalJson: payload, signature: sha1Signature),
      isTrue,
    );
  });

  test('a SHA-256 signed receipt verifies', () async {
    // The case that was missing. If Play signs with SHA-256 for an account, a
    // SHA-1-only verifier refuses every genuine purchase while every synthetic
    // test still passes — and the player is charged for nothing.
    expect(
      PlaySignature.verify(originalJson: payload, signature: sha256Signature),
      isTrue,
    );
  });

  test('one altered character of the receipt invalidates it', () async {
    // Tampering stays refused. Accepting two digests must not mean accepting
    // anything, and this is the property a player's money rests on.
    final String tampered = payload.replaceFirst('coins_100', 'coins_500');
    expect(tampered, isNot(payload));
    expect(
      PlaySignature.verify(originalJson: tampered, signature: sha1Signature),
      isFalse,
    );
    expect(
      PlaySignature.verify(originalJson: tampered, signature: sha256Signature),
      isFalse,
    );
  });

  test('a truncated signature is refused rather than crashing', () async {
    expect(
      PlaySignature.verify(
        originalJson: payload,
        signature: sha256Signature.substring(0, 88),
      ),
      isFalse,
    );
  });
}
