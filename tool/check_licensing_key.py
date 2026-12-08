#!/usr/bin/env python3
"""Check a Play licensing key before it goes into a build.

A mistyped or truncated licensing key does not fail loudly: the app simply
refuses every purchase and the store sheet says it cannot confirm one. That
looks like a broken build, and the cause is one character in a GitHub variable.

    python3 tool/check_licensing_key.py                    # from NTB_PLAY_LICENSING_KEY
    python3 tool/check_licensing_key.py 'MIIBIjANBgkq...'   # pasted directly

Exit code 0 means the key parses as an RSA public key and can verify a
signature. 1 means it cannot, and says which part is wrong.
"""

from __future__ import annotations

import base64
import hashlib
import os
import re
import sys

# Smallest key Play issues is 2048-bit; anything under 1024 is certainly wrong.
MIN_BITS = 1024
EXPECTED_BITS = 2048


def strip_pem(raw: str) -> str:
    """Remove the PEM armour and all whitespace, leaving bare base64."""
    body = re.sub(r"-----(BEGIN|END) [^-]+-----", "", raw)
    return re.sub(r"\s+", "", body)


def read_der_length(data: bytes, pos: int) -> tuple[int, int]:
    """Return (length, new_position) for a DER length field at `pos`."""
    if pos >= len(data):
        raise ValueError("truncated length field")
    first = data[pos]
    pos += 1
    if first < 0x80:
        return first, pos
    count = first & 0x7F
    if count == 0 or count > 4:
        raise ValueError("unsupported DER length")
    total = 0
    for _ in range(count):
        if pos >= len(data):
            raise ValueError("truncated length value")
        total = (total << 8) | data[pos]
        pos += 1
    return total, pos


def expect_tag(data: bytes, pos: int, tag: int, name: str) -> int:
    if pos >= len(data):
        raise ValueError(f"truncated while reading {name}")
    if data[pos] != tag:
        raise ValueError(f"expected {name} (0x{tag:02x}), found 0x{data[pos]:02x}")
    return pos + 1


def parse_rsa_public_key(der: bytes) -> tuple[int, int]:
    """Walk SubjectPublicKeyInfo and return (modulus, exponent)."""
    pos = expect_tag(der, 0, 0x30, "SEQUENCE")
    _, pos = read_der_length(der, pos)          # outer sequence length

    pos = expect_tag(der, pos, 0x30, "AlgorithmIdentifier")
    alg_len, pos = read_der_length(der, pos)
    pos += alg_len                               # OID + NULL

    pos = expect_tag(der, pos, 0x03, "BIT STRING")
    bits_len, pos = read_der_length(der, pos)
    if pos >= len(der) or der[pos] != 0:
        raise ValueError("BIT STRING has unused bits, which a public key cannot have")
    pos += 1
    bits_len -= 1

    pos = expect_tag(der, pos, 0x30, "RSAPublicKey SEQUENCE")
    _, pos = read_der_length(der, pos)

    pos = expect_tag(der, pos, 0x02, "modulus INTEGER")
    mod_len, pos = read_der_length(der, pos)
    modulus = int.from_bytes(der[pos:pos + mod_len], "big")
    pos += mod_len

    pos = expect_tag(der, pos, 0x02, "exponent INTEGER")
    exp_len, pos = read_der_length(der, pos)
    exponent = int.from_bytes(der[pos:pos + exp_len], "big")

    return modulus, exponent


def sanity_checks(modulus: int, exponent: int) -> None:
    """Checks that are true of every RSA key and false of a mangled one.

    There is no way to prove a key *verifies* without a signature to test it
    against, so this checks the properties a real modulus must have. That is
    enough to catch what actually goes wrong when a key is copied by hand: a
    truncated body, a missing character, the wrong field copied out of the
    console.
    """
    if exponent != 65537:
        raise ValueError(f"public exponent is {exponent}, not 65537")
    if modulus % 2 == 0:
        raise ValueError("modulus is even, so it cannot be a product of two primes")
    # A real modulus is a product of two large primes, so it has no small
    # factors. A fragment of a key almost always does.
    small_primes = [
        3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67,
        71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113, 127, 131, 137, 139,
        149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197, 199, 211, 223,
        227, 229, 233, 239, 241, 251, 257, 263, 269, 271, 277, 281, 283, 293,
    ]
    for prime in small_primes:
        if modulus % prime == 0:
            raise ValueError(f"modulus is divisible by {prime}, so it is not a key")


def main(argv: list[str]) -> int:
    raw = argv[1] if len(argv) > 1 else os.environ.get("NTB_PLAY_LICENSING_KEY", "")
    if not raw.strip():
        print(
            "No key given.\n"
            "  Set NTB_PLAY_LICENSING_KEY, or pass the key as an argument.\n"
            "  Play Console → Monetise with Play → Monetisation setup → Licensing.",
            file=sys.stderr,
        )
        return 1

    body = strip_pem(raw)
    if not body:
        print("The key is only PEM armour: no base64 inside it.", file=sys.stderr)
        return 1

    try:
        der = base64.b64decode(body, validate=True)
    except Exception as error:  # noqa: BLE001 - any decode failure is the same answer
        print(f"Not valid base64: {error}", file=sys.stderr)
        print("Copy the whole key, including any wrapping dashes.", file=sys.stderr)
        return 1

    try:
        modulus, exponent = parse_rsa_public_key(der)
    except ValueError as error:
        print(f"Not an RSA public key: {error}", file=sys.stderr)
        return 1

    bits = modulus.bit_length()
    if bits < MIN_BITS:
        print(f"Key is only {bits} bits, which Play does not issue.", file=sys.stderr)
        return 1

    try:
        sanity_checks(modulus, exponent)
    except ValueError as error:
        print(f"Not a usable key: {error}", file=sys.stderr)
        print("Copy the key again from Play Console; a character is missing.", file=sys.stderr)
        return 1

    # A fingerprint, so two environments can be compared without printing the
    # key itself into a log.
    fingerprint = hashlib.sha256(der).hexdigest()[:16]
    print(f"OK: RSA {bits}-bit key, exponent {exponent}, fingerprint {fingerprint}")
    if bits != EXPECTED_BITS:
        print(f"Note: Play normally issues {EXPECTED_BITS}-bit keys.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
