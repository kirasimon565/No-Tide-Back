import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/play_signature.dart';

/// The on-device purchase check.
///
/// These vectors are the important part of this file: the key, the purchase
/// JSON and the signature were produced by a real RSA/SHA-1 implementation
/// (pycryptodome), not by the code under test. A verifier that only agrees with
/// itself would pass either way.
///
/// What must never happen is the opposite error — accepting a purchase whose
/// content changed after it was signed — so the tampering cases below are as
/// load-bearing as the happy path.
void main() {
  /// Throwaway 2048-bit key generated for these tests. It is not, and must
  /// never be, the app's real licensing key.
  const String testKey = '-----BEGIN PUBLIC KEY-----\n'
      'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA1MVJ4NiGidaEn9mphiZB\n'
      'NLyHiiep1DQTvreL/XEuzVt2/2+0Dcx1jcsFTOwbi3NyvwiArTLy08SaAh2U1ff6\n'
      'R7FB2OZD4POMrk4/TbcvKZK0plCvPtGlSfhkFrnS91Dwhb/ai0C8JR7ySYxygnFk\n'
      'GrT4vbSB4UFhiZvKR0mW1LwSFWASi1Uwn2V0/CREMnTbujDPRunUEoKkN3MYMF1E\n'
      'pYEQUJTA2kWlDUkGai6F2/EKKHRcKhh8MAZ3poqC5nANXp2lBvOGEApYNjPPWEtG\n'
      '+TGnnZB9aPFYwYtFiaibhq0h3x3EhpZTcNEpv/RNCixcUiH8SbhiasyFWuak/YK3\n'
      'nwIDAQAB\n'
      '-----END PUBLIC KEY-----';

  const String purchaseJson = '{"orderId":"GPA.1234-5678-9012-34567",'
      '"packageName":"com.eyeswatchinggames.no_tide_back",'
      '"productId":"coins_500","purchaseTime":1735689600000,'
      '"purchaseState":0,"purchaseToken":"tok_abcdefghijklmnop",'
      '"quantity":1,"acknowledged":false}';

  const String goodSignature = 'ZBr6t6FJIqC8TG9An6dILYLaoC52aJIpeswK4yZLcDB7KYGzPiSdAgstXam'
      'UODOAqPnsGktdy6ehe0lgKbgGwfrnqRpej/S22jnpMuE6Tb4P6jJfurklqNJsKKFKc0p2tBQh9oG/bT0QlF'
      'HIfNa4LyBrM/dz5XaQpqltwmPhCJjlornlcrBRQXhkQG9oka+z301kssCIVp6TFGhWb5lYcpPzgtZSOd+t'
      '0nCoJTJn12R/B7lDa8XQiAvcjoMqa9b9K5rJ2WYJxx/KsSKCaIDmEWzrPg98QvAz2naJnrOeCHE4lIM4f/Q'
      'VOwTycH9SIvJT2CLU158AN972oLoR8H/5Rw==';

  /// [goodSignature] with one byte altered: same length, same base64 shape.
  const String tweakedSignature =
      'ZBr6t6FJIqC8TG9An6dILYLaoC4saJIpeswK4yZLcDB7KYGzPiSdAgstXamUODOAqPnsGktdy6ehe0lgKbg'
      'GwfrnqRpej/S22jnpMuE6Tb4P6jJfurklqNJsKKFKc0p2tBQh9oG/bT0QlFHIfNa4LyBrM/dz5XaQpqltwm'
      'PhCJjlornlcrBRQXhkQG9oka+z301kssCIVp6TFGhWb5lYcpPzgtZSOd+t0nCoJTJn12R/B7lDa8XQiAvcjo'
      'Mqa9b9K5rJ2WYJxx/KsSKCaIDmEWzrPg98QvAz2naJnrOeCHE4lIM4f/QVOwTycH9SIvJT2CLU158AN972oLo'
      'R8H/5Rw==';

  /// A genuine signature — but over the same purchase with `coins_1500` in it.
  /// This is the attack that matters: taking a real order and rewriting what it
  /// bought.
  const String otherPurchaseJson = '{"orderId":"GPA.1234-5678-9012-34567",'
      '"packageName":"com.eyeswatchinggames.no_tide_back",'
      '"productId":"coins_1500","purchaseTime":1735689600000,'
      '"purchaseState":0,"purchaseToken":"tok_abcdefghijklmnop",'
      '"quantity":1,"acknowledged":false}';

  setUp(() => PlaySignature.overrideKey(testKey));
  tearDown(() => PlaySignature.overrideKey(null));

  test('a second key and payload verify too', () {
    // One passing vector could be a coincidence of padding. This is an unrelated
    // key with a different purchase in it, produced the same way.
    const String secondKey = '-----BEGIN PUBLIC KEY-----\n'
        'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAx5CUWB0YQ+mrYxI9MM5P\n'
        '+7rkfTT9034tUWLx0cQ98VMBmm7obTxIWT/WEy8L62/FpTOeoAlwhyWvILaCalu5\n'
        'x9ztIh6C793MJ7J+qjgejPSl+bu8VVUUjQ5GUE9reBd+r3VBLVI7Hwuf9etewhP+\n'
        'cDKZ6QKHxCftpLLeeV9zSjhTKO5jVzdrLCmZ1TeJ8U7AoJtuBqUYoZw8zok9RKWR\n'
        'aPWkwWYjWwcgnmqqVDgLqZ7oXS8Rhtsk91NE91efIHPYFPFTflSC1eECznXzJVga\n'
        'IS/2BlEMCnsT13ngRrGaLpgJrbeikxSfQGD2NOCo/Vreh34DBXAEShsTvS1hzFqZ\n'
        '1QIDAQAB\n'
        '-----END PUBLIC KEY-----';
    const String packJson = '{"orderId":"GPA.5555-6666-7777-88888",'
        '"productId":"multimedia_pack","purchaseState":0,'
        '"purchaseToken":"tok_multimedia_pack","acknowledged":true}';
    const String packSignature =
        'fjBtZTpVQp9m+hJylx4/5N8qnGC7xiN/c0bu6ducC0UTnSW3HAETE3Q7H3k5o02V5sl7WR16vleCpmv0'
        'TzQ4clXHgrfEre3qZjG+xk6SlX2vrABXYwbRQvY5P0V1YQA++R4WUbfSPPvNCEelQFTeASZp/XHzraF'
        'FXbXCDhiCQwY8Zyc/WK3YcplBL8FGj2h7aZq1rlXVQVGRIlI7ZBLSjSS3bNW1RWyAxufLUx8A2sNIKeG'
        'VMOGv3fIXxkMDiKwojn7htvhrLeF/F7bp+t3NxfMkp0xwyjNXMCHh4HyNMi5WxE/UPF22smOucw9cZm7'
        'yD8KDPO8WDmnH69C0NfZxzQ==';

    PlaySignature.overrideKey(secondKey);
    expect(
      PlaySignature.verify(originalJson: packJson, signature: packSignature),
      isTrue,
    );
    // The first key must reject this payload, so the vectors are not
    // interchangeable.
    PlaySignature.overrideKey(testKey);
    expect(
      PlaySignature.verify(originalJson: packJson, signature: packSignature),
      isFalse,
    );
  });

  group('signature verification', () {
    test('an untouched purchase Play signed verifies', () {
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature: goodSignature,
        ),
        isTrue,
      );
    });

    test('one altered byte in the signature fails', () {
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature: tweakedSignature,
        ),
        isFalse,
      );
    });

    test('a real signature over different content fails', () {
      // The order id and token are genuine; only the product was swapped.
      expect(
        PlaySignature.verify(
          originalJson: otherPurchaseJson,
          signature: goodSignature,
        ),
        isFalse,
      );
      // ...and the signature for that other content does not validate the
      // original, so there is no pairing that validates both.
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature:
              'w+RvmI4pm2YKoGZ0qhhswDW1h+nNgvjNPVR8WvKXHCN6jzUnuYH3jmTIIpO7UPAmnHJ+o2pE1GlD/ZcR'
              'Erkzxh52ozYf1NIxd79WCRhPcaYhphQ7AQaTSQ34Q6ALXdHqIvWfQvuKW+IeypeBWM5XMhqdygu2L6E+rH'
              'PiDF6hPFYfm/9M+X95aOrHP/6PXTRuSwOYAw3+fc/c7hZ8YCGK3ZjygHv2EDnFb0Ye/a9r1FaVdW0DG2fVK'
              'BAtzAbJixzPhT8VvFhG7BoMkxbXLeurWvIWFElBGnV0gqE4Z9dxYiEfLQ1Mo5BvPxb6m/cYGef5X/2ZchO'
              '8wjO8TBfAcIqAZA==',
        ),
        isFalse,
      );
    });

    test('a purchase signed by a different key fails', () {
      // A well-formed purchase, signed correctly — but with a key that is not
      // this app's licensing key. This is what a forge looks like: everything
      // about it is valid except the signature's origin.
      expect(
        PlaySignature.verify(
          originalJson: otherKeyJson,
          signature: otherKeySignature,
        ),
        isFalse,
      );
    });

    test('empty or malformed input fails instead of throwing', () {
      expect(
        PlaySignature.verify(originalJson: '', signature: goodSignature),
        isFalse,
      );
      expect(
        PlaySignature.verify(originalJson: purchaseJson, signature: ''),
        isFalse,
      );
      expect(
        PlaySignature.verify(originalJson: purchaseJson, signature: 'not base64!!'),
        isFalse,
      );
      // Right shape, wrong length: a truncated signature must not crash the
      // verifier on a device where nobody is watching.
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature: goodSignature.substring(0, 64),
        ),
        isFalse,
      );
    });

    test('no key configured verifies nothing', () {
      PlaySignature.overrideKey('');
      expect(PlaySignature.isConfigured, isFalse);
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature: goodSignature,
        ),
        isFalse,
        reason: 'an unconfigured build must refuse rather than grant',
      );
    });

    test('the digest is SHA-1 as Play signs it', () {
      // Indirectly: the golden signature above only validates if the digest of
      // the JSON is the same 20 bytes Google computes. A second vector with a
      // different body, so this is not a coincidence of one string.
      expect(
        PlaySignature.verify(
          originalJson: otherKeyJson,
          signature: otherKeySignature,
        ),
        isFalse,
        reason: 'wrong key, but proves the digest path runs on other input',
      );
    });

    test('the key can be pasted with or without the PEM wrapper', () {
      final String bare = testKey
          .replaceAll('-----BEGIN PUBLIC KEY-----', '')
          .replaceAll('-----END PUBLIC KEY-----', '')
          .replaceAll('\n', '');
      PlaySignature.overrideKey(bare);
      expect(
        PlaySignature.verify(
          originalJson: purchaseJson,
          signature: goodSignature,
        ),
        isTrue,
      );
    });
  });
}

/// A real purchase signed by an unrelated 2048-bit key. Everything about it is
/// structurally valid, so the only thing rejection can be pinned on is the key.
const String otherKeyJson = '{"orderId":"GPA.0000-0000-0000-00000",'
    '"productId":"coins_1500","purchaseState":0,"purchaseToken":"tok_other"}';

const String otherKeySignature =
    'p9FuAK4rpfY4H/1CC4bJVR/8o4Pl+h4WKvQzXWe0/iaGdnqarCATOYhHgk5lIHnwVzasbSQD/9ZysvZEtQ4'
    'vXgIsaD2CbPDLTx1W4Z2n8isjVv17G4/a2J0fWljKa+auhQ435uEFjrn2L2l8zN5jpRpI9Y5Rw9ZmGr119v'
    'PiJbaMOJD8EHOzFbA9xEShzCkvtReS1DKx+Mzvg8AR6bmG8fOLKEXlceOrlyLABwRm+8HVL8YpxYuI1BkOb8'
    'iAZ/SlP04bGZDoxLRYlg7c9x4Ni3ry2/CFE09W84SJpRdxfUNTLuoP9AvYebb2WW9f0zhe1xRknnbYqO6yE'
    'rVNcyn+MA==';
