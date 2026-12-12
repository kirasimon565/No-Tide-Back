import 'dart:convert';
import 'dart:typed_data';

/// Checks that Google Play signed a purchase, without asking a server.
///
/// Play signs every purchase with the private half of a key pair whose public
/// half is the app's **licensing key** — the RSA public key cut and pasted out
/// of Play Console. Play's own documentation on the Developer API assumes you
/// verify server-side, but the same check is a signature verification and needs
/// no network at all: SHA1 over the purchase JSON, RSA PKCS#1 v1.5, compared
/// against the signature Play attached to it.
///
/// ## What this does and does not prove
///
/// It proves the purchase JSON arrived unmodified and was signed by Google's key
/// for this app. It does **not** prove that the purchase is still valid: a
/// refund, a chargeback or a cancelled order leaves the original signature
/// intact, and only the Play Developer API can tell you about that. It also
/// cannot stop a patched build that removes the check — the verification lives
/// in the app.
///
/// That trade-off was chosen deliberately. Verifying against the Developer API
/// needs a service account and a Cloud Function, which needs Firebase Blaze,
/// which needs a billing card that is not available here. Local verification is
/// the honest alternative: it stops a forged or edited purchase being granted,
/// and it costs the app nothing to run.
///
/// The key is a **public** key: it is safe in the APK and safe in a build log.
/// Publishing it lets someone check a purchase, not make one.
abstract final class PlaySignature {
  /// The app's Play licensing key, passed in at build time:
  ///
  /// ```
  /// flutter build appbundle --dart-define=NTB_PLAY_LICENSING_KEY=<key>
  /// ```
  ///
  /// Play Console shows it under **Monetise with Play → Monetisation setup →
  /// Licensing** as a bare base64 string. Both forms are accepted — with or
  /// without the `-----BEGIN PUBLIC KEY-----` wrapper — because people paste
  /// what they are given and that should not be a broken store.
  ///
  /// It is not in the repository because it does not exist until the app exists
  /// in Play Console, and because a key that ships in the source of a game
  /// someone else forks is a key someone else will forget to replace.
  ///
  /// **If it is absent, [verify] returns false and release builds refuse every
  /// purchase.** That is deliberate: an unverifiable receipt is not a receipt.
  /// `StoreModalSheet` checks [isConfigured] and closes the store with an
  /// explanation rather than opening a payment sheet for something the app must
  /// then refuse to grant. `tool/check_licensing_key.py` validates the value
  /// before it reaches a build.
  static const String licensingKey = String.fromEnvironment(
    'NTB_PLAY_LICENSING_KEY',
    defaultValue: '',
  );

  static String? _keyOverride;
  static List<int>? _modulus;
  static int? _exponent;

  /// Points the verifier at a key without using `--dart-define`. Tests only.
  static void overrideKey(String? pem) {
    _keyOverride = pem;
    _modulus = null;
    _exponent = null;
  }

  /// True when a key is configured, so the UI can be honest about whether a
  /// purchase could possibly be granted.
  static bool get isConfigured => _keyMaterial() != null;

  /// Verifies [signature] (base64, as Play sent it) against [originalJson].
  ///
  /// Returns false on any malformed input — a purchase that cannot be verified
  /// is not a purchase, and this never throws into the caller.
  static bool verify({
    required String originalJson,
    required String signature,
  }) {
    if (originalJson.isEmpty || signature.isEmpty) return false;

    final _RsaKey? key = _keyMaterial();
    if (key == null) return false;

    final Uint8List signatureBytes;
    try {
      signatureBytes = base64Decode(signature.trim());
    } catch (_) {
      return false;
    }

    final List<int> message = utf8.encode(originalJson);
    // Both digests are tried, and the reason is not laziness.
    //
    // Play has always documented SHA1withRSA here, but the server that mints the
    // signature is not something this app can inspect, and a wrong guess does
    // not fail loudly — it refuses every genuine purchase, which is exactly the
    // bug that shipped twice. Accepting either digest is strictly weaker than
    // accepting one (an attacker who could forge under SHA-256 could not forge
    // under SHA-1 anyway; the work is in the encoding, not the hash), and it
    // removes a whole class of "the receipt did not verify on one device" that
    // was invisible from here.
    return _rsaVerifyPkcs1(key, _sha1(message), signatureBytes) ||
        _rsaVerifyPkcs1(key, _sha256(message), signatureBytes);
  }

  // ------------------------------------------------------------ key handling

  /// Parses the licensing key once. Accepts either the full PEM text or the bare
  /// base64 body, because Play Console shows the former and people paste both.
  static _RsaKey? _keyMaterial() {
    if (_modulus != null && _exponent != null) {
      return _RsaKey(_modulus!, _exponent!);
    }
    final String raw = _keyOverride ?? licensingKey;
    if (raw.trim().isEmpty) return null;

    final String body = raw
        .replaceAll(RegExp(r'-----(BEGIN|END) [^-]+-----'), '')
        .replaceAll(RegExp(r'\s'), '');
    final Uint8List der;
    try {
      der = base64Decode(body);
    } catch (_) {
      // A mistyped key must close the store, not crash it.
      return null;
    }

    final _RsaKey? key = _parseSubjectPublicKeyInfo(der);
    if (key == null) return null;
    _modulus = key.modulus;
    _exponent = key.exponent;
    return key;
  }

  /// Reads an X.509 `SubjectPublicKeyInfo` (what a PEM key holds) down to the
  /// RSA modulus and exponent. Only the parts a licensing key can contain are
  /// handled; anything else is rejected rather than guessed at.
  static _RsaKey? _parseSubjectPublicKeyInfo(Uint8List der) {
    try {
      final _Der outer = _Der(der);
      final _Der sequence = outer.readSequence();
      sequence.readSequence(); // AlgorithmIdentifier: rsaEncryption + NULL
      final _Der bitString = sequence.readBitString();
      final _Der rsa = bitString.readSequence();
      final List<int> modulus = rsa.readInteger();
      final List<int> exponent = rsa.readInteger();
      if (modulus.isEmpty || exponent.isEmpty) return null;
      return _RsaKey(modulus, _bytesToInt(exponent));
    } catch (_) {
      return null;
    }
  }

  static int _bytesToInt(List<int> bytes) {
    int value = 0;
    for (final int b in bytes) {
      value = (value << 8) | b;
    }
    return value;
  }

  // ---------------------------------------------------------- RSA PKCS#1 v1.5

  /// `m = s^e mod n`, then compare the padded DigestInfo against the digest.
  ///
  /// `modPow` is dart:core's arbitrary-precision exponentiation; hand-rolling
  /// this over byte arrays is how signature checks end up accepting everything.
  static bool _rsaVerifyPkcs1(_RsaKey key, List<int> digest, Uint8List signature) {
    final int k = key.modulus.length;
    if (signature.length != k) return false;

    final BigInt n = _unsigned(key.modulus);
    final BigInt s = _unsigned(signature);
    if (s >= n) return false;

    final BigInt m = s.modPow(BigInt.from(key.exponent), n);

    // Left-pad to the modulus width: a leading zero byte is not a value change
    // but it is part of the padding this compares against.
    final List<int> recovered = _unsignedBytes(m, k);
    if (recovered.length != k) return false;
    return _comparePadded(recovered, digest, k);
  }

  static BigInt _unsigned(List<int> bytes) {
    BigInt value = BigInt.zero;
    for (final int b in bytes) {
      value = (value << 8) | BigInt.from(b & 0xFF);
    }
    return value;
  }

  static List<int> _unsignedBytes(BigInt value, int width) {
    final List<int> out = <int>[];
    BigInt rest = value;
    final BigInt mask = BigInt.from(0xFF);
    while (rest > BigInt.zero) {
      out.insert(0, (rest & mask).toInt());
      rest = rest >> 8;
    }
    if (out.length > width) return out; // too wide: caller rejects it
    while (out.length < width) {
      out.insert(0, 0);
    }
    return out;
  }

  /// The decrypted signature must be exactly `0x00 0x01 FF..FF 0x00 <DigestInfo>`.
  ///
  /// [digest] is either a 20-byte SHA-1 or a 32-byte SHA-256; the length picks
  /// the DigestInfo prefix, so a signature is never accepted as one algorithm
  /// when it was made with the other.
  static bool _comparePadded(List<int> m, List<int> digest, int k) {
    if (m.length != k || m[0] != 0x00 || m[1] != 0x01) return false;
    int i = 2;
    while (i < m.length && m[i] == 0xFF) {
      i++;
    }
    // At least 8 bytes of padding, per the standard.
    if (i - 2 < 8) return false;
    if (i >= m.length || m[i] != 0x00) return false;
    i++;

    // DER-encoded DigestInfo prefix, then the digest itself. SHA-1 carries a
    // 20-byte digest and SHA-256 a 32-byte one; the prefix and the length must
    // agree or this is not a well-formed signature at all.
    final List<int> prefix = switch (digest.length) {
      20 => _sha1DigestInfo,
      32 => _sha256DigestInfo,
      _ => const <int>[],
    };
    if (prefix.isEmpty) return false;
    if (m.length - i != prefix.length + digest.length) return false;
    for (int j = 0; j < prefix.length; j++) {
      if (m[i + j] != prefix[j]) return false;
    }
    final int offset = i + prefix.length;
    for (int j = 0; j < digest.length; j++) {
      if (m[offset + j] != digest[j]) return false;
    }
    return true;
  }

  // ------------------------------------------------------------- DigestInfo
  // Both are the fixed DER header that precedes a digest in an RSA signature.

  /// `30 21 30 09 06 05 2b 0e 03 02 1a 05 00 04 14` — SHA-1, 20-byte digest.
  static const List<int> _sha1DigestInfo = <int>[
    0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2B, 0x0E, 0x03, 0x02, 0x1A,
    0x05, 0x00, 0x04, 0x14,
  ];

  /// `30 31 30 0d 06 09 60 86 48 01 65 03 04 02 01 05 00 04 20` — SHA-256.
  static const List<int> _sha256DigestInfo = <int>[
    0x30, 0x31, 0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65,
    0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20,
  ];

  // -------------------------------------------------------------------- SHA-1

  /// SHA-1, written out.
  ///
  /// Not a choice: Play signs purchases with SHA1withRSA, and the padding check
  /// above has to compare against the same digest. A `crypto` dependency would
  /// be the usual answer, but this is one function against one caller, and the
  /// alternative is a new package in the shipped APK.
  static List<int> _sha1(List<int> message) {
    final int bitLength = message.length * 8;
    final List<int> data = List<int>.of(message);
    data.add(0x80);
    while (data.length % 64 != 56) {
      data.add(0);
    }
    for (int i = 7; i >= 0; i--) {
      data.add((bitLength >> (i * 8)) & 0xFF);
    }

    int h0 = 0x67452301;
    int h1 = 0xEFCDAB89;
    int h2 = 0x98BADCFE;
    int h3 = 0x10325476;
    int h4 = 0xC3D2E1F0;

    final List<int> w = List<int>.filled(80, 0);
    for (int block = 0; block < data.length; block += 64) {
      for (int i = 0; i < 16; i++) {
        final int o = block + i * 4;
        w[i] = (data[o] << 24) |
            (data[o + 1] << 16) |
            (data[o + 2] << 8) |
            data[o + 3];
      }
      for (int i = 16; i < 80; i++) {
        final int v = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16];
        w[i] = ((v << 1) | (v >> 31)) & 0xFFFFFFFF;
      }

      int a = h0, b = h1, c = h2, d = h3, e = h4;
      for (int i = 0; i < 80; i++) {
        int f, k;
        if (i < 20) {
          f = (b & c) | ((~b & 0xFFFFFFFF) & d);
          k = 0x5A827999;
        } else if (i < 40) {
          f = b ^ c ^ d;
          k = 0x6ED9EBA1;
        } else if (i < 60) {
          f = (b & c) | (b & d) | (c & d);
          k = 0x8F1BBCDC;
        } else {
          f = b ^ c ^ d;
          k = 0xCA62C1D6;
        }
        final int temp =
            (((a << 5) | (a >> 27)) + f + e + k + w[i]) & 0xFFFFFFFF;
        e = d;
        d = c;
        c = ((b << 30) | (b >> 2)) & 0xFFFFFFFF;
        b = a;
        a = temp;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
    }

    final List<int> out = <int>[];
    for (final int h in <int>[h0, h1, h2, h3, h4]) {
      out
        ..add((h >> 24) & 0xFF)
        ..add((h >> 16) & 0xFF)
        ..add((h >> 8) & 0xFF)
        ..add(h & 0xFF);
    }
    return out;
  }

  // ------------------------------------------------------------------ SHA-256

  /// The same 32-bit-lane construction as [_sha1], with SHA-256's constants.
  ///
  /// Written out for the same reason: one caller, no new dependency in the
  /// shipped app. Dart's 64-bit integers are wide enough for the addition chain
  /// as long as every intermediate is masked back to 32 bits, which is what the
  /// `& 0xFFFFFFFF` in `temp1`/`temp2` is for.
  static List<int> _sha256(List<int> message) {
    const List<int> k = <int>[
      0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1,
      0x923F82A4, 0xAB1C5ED5, 0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3,
      0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174, 0xE49B69C1, 0xEFBE4786,
      0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
      0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147,
      0x06CA6351, 0x14292967, 0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13,
      0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85, 0xA2BFE8A1, 0xA81A664B,
      0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
      0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A,
      0x5B9CCA4F, 0x682E6FF3, 0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208,
      0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2,
    ];

    final int bitLength = message.length * 8;
    final List<int> data = List<int>.of(message);
    data.add(0x80);
    while (data.length % 64 != 56) {
      data.add(0);
    }
    for (int i = 7; i >= 0; i--) {
      data.add((bitLength >> (i * 8)) & 0xFF);
    }

    final List<int> h = <int>[
      0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
      0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
    ];

    final List<int> w = List<int>.filled(64, 0);
    for (int block = 0; block < data.length; block += 64) {
      for (int i = 0; i < 16; i++) {
        final int o = block + i * 4;
        w[i] = ((data[o] << 24) |
                (data[o + 1] << 16) |
                (data[o + 2] << 8) |
                data[o + 3]) &
            0xFFFFFFFF;
      }
      for (int i = 16; i < 64; i++) {
        final int s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final int s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      int a = h[0], b = h[1], c = h[2], d = h[3];
      int e = h[4], f = h[5], g = h[6], hh = h[7];

      for (int i = 0; i < 64; i++) {
        final int s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final int ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final int temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xFFFFFFFF;
        final int s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final int maj = (a & b) ^ (a & c) ^ (b & c);
        final int temp2 = (s0 + maj) & 0xFFFFFFFF;

        hh = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h[0] = (h[0] + a) & 0xFFFFFFFF;
      h[1] = (h[1] + b) & 0xFFFFFFFF;
      h[2] = (h[2] + c) & 0xFFFFFFFF;
      h[3] = (h[3] + d) & 0xFFFFFFFF;
      h[4] = (h[4] + e) & 0xFFFFFFFF;
      h[5] = (h[5] + f) & 0xFFFFFFFF;
      h[6] = (h[6] + g) & 0xFFFFFFFF;
      h[7] = (h[7] + hh) & 0xFFFFFFFF;
    }

    final List<int> out = <int>[];
    for (final int word in h) {
      out
        ..add((word >> 24) & 0xFF)
        ..add((word >> 16) & 0xFF)
        ..add((word >> 8) & 0xFF)
        ..add(word & 0xFF);
    }
    return out;
  }

  /// Rotate right within 32 bits. A plain `>>` would drag in nothing but would
  /// lose the bits that wrap, and SHA-256 needs them.
  static int _rotr(int value, int bits) {
    final int v = value & 0xFFFFFFFF;
    return ((v >> bits) | (v << (32 - bits))) & 0xFFFFFFFF;
  }
}

class _RsaKey {
  const _RsaKey(this.modulus, this.exponent);

  /// Big-endian bytes, most significant first.
  final List<int> modulus;
  final int exponent;
}

/// Just enough DER to walk a public key. Deliberately tiny and strict: it reads
/// exactly the shape a licensing key has and refuses anything else.
class _Der {
  _Der(this.bytes, [this.offset = 0, int? end]) : end = end ?? bytes.length;

  final Uint8List bytes;
  final int offset;
  final int end;
  int _position = 0;

  int _readByte() {
    final int position = offset + _position;
    if (position >= end) throw const FormatException('DER: truncated');
    _position++;
    return bytes[position];
  }

  _Der readSequence() {
    final int tag = _readByte();
    if (tag != 0x30) throw FormatException('DER: expected SEQUENCE, got $tag');
    final int length = _readLength();
    final int start = offset + _position;
    if (start + length > end) throw const FormatException('DER: overruns');
    final _Der child = _Der(bytes, start, start + length);
    _position += length;
    return child;
  }

  List<int> readInteger() {
    final int tag = _readByte();
    if (tag != 0x02) throw FormatException('DER: expected INTEGER, got $tag');
    final int length = _readLength();
    final List<int> value = <int>[];
    for (int i = 0; i < length; i++) {
      value.add(_readByte());
    }
    // Strip the sign byte DER prepends to a positive number.
    if (value.length > 1 && value.first == 0x00) value.removeAt(0);
    return value;
  }

  _Der readBitString() {
    final int tag = _readByte();
    if (tag != 0x03) throw FormatException('DER: expected BIT STRING, got $tag');
    final int length = _readLength();
    final int unusedBits = _readByte();
    if (unusedBits != 0) {
      throw const FormatException('DER: unexpected unused bits');
    }
    final int start = offset + _position;
    final _Der child = _Der(bytes, start, start + length - 1);
    _position += length - 1;
    return child;
  }

  int _readLength() {
    int length = _readByte();
    if (length < 0x80) return length;
    final int count = length & 0x7F;
    if (count > 4) throw const FormatException('DER: length too long');
    length = 0;
    for (int i = 0; i < count; i++) {
      length = (length << 8) | _readByte();
    }
    return length;
  }
}
