#!/usr/bin/env bash
# Prove that a release artifact is signed by the PRODUCTION certificate.
#
#   tool/verify_release_signature.sh build/app/outputs/bundle/release/app-release.aab
#   tool/verify_release_signature.sh build/app/outputs/flutter-apk/app-release.apk
#
# Why this exists: for months the release workflow verified a *split APK* and
# never the AAB, and the Gradle release config fell back to the debug key when no
# keystore was supplied. Both halves were green. The bundle that actually goes to
# Play could have been signed with a throwaway key that Play refuses to accept,
# and nothing in CI would have said a word.
#
# Exit codes:
#   0  artifact is signed and the certificate is NOT the Android debug key
#   1  artifact is unsigned, or signed with the debug certificate
#   2  could not check (no artifact / no apksigner / not an APK-or-AAB)
set -uo pipefail

ARTIFACT="${1:-}"
if [ -z "$ARTIFACT" ]; then
  echo "usage: $0 <path-to.aab|path-to.apk>" >&2
  exit 2
fi
if [ ! -f "$ARTIFACT" ]; then
  echo "::error::no artifact at $ARTIFACT" >&2
  exit 2
fi

# --- locate apksigner -------------------------------------------------------
APKSIGNER="${APKSIGNER:-}"
if [ -z "$APKSIGNER" ]; then
  if [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/build-tools" ]; then
    APKSIGNER=$(ls "$ANDROID_HOME"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n 1)
  elif [ -n "${ANDROID_SDK_ROOT:-}" ] && [ -d "$ANDROID_SDK_ROOT/build-tools" ]; then
    APKSIGNER=$(ls "$ANDROID_SDK_ROOT"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n 1)
  fi
fi
if [ -z "$APKSIGNER" ] || [ ! -x "$APKSIGNER" ]; then
  echo "::error::apksigner not found. Set APKSIGNER=/path/to/apksigner or ANDROID_HOME." >&2
  exit 2
fi

# --- locate keytool (ships with the JDK apksigner needs) --------------------
KEYTOOL="${KEYTOOL:-}"
if [ -z "$KEYTOOL" ]; then
  if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/keytool" ]; then
    KEYTOOL="$JAVA_HOME/bin/keytool"
  else
    KEYTOOL=$(command -v keytool || true)
  fi
fi

# APKs and AABs carry their signature in different places, so they need
# different tools. This is the reason AABs were never actually verified here
# before: apksigner reads a zip whose AndroidManifest.xml is at the ROOT, and an
# AAB keeps its manifest at base/manifest/ — so `apksigner verify` on a bundle
# fails with "Missing AndroidManifest.xml" no matter how well it is signed.
case "$ARTIFACT" in
  *.aab)
    if [ -z "$KEYTOOL" ] || [ ! -x "$KEYTOOL" ]; then
      echo "::error::keytool not found, cannot verify an AAB. Set KEYTOOL or JAVA_HOME." >&2
      exit 2
    fi
    # An AAB is a signed JAR. -printcert -jarfile both verifies the signature
    # and prints the certificate, and unlike `jarsigner -verify` it fails loudly
    # on a tampered or unsigned archive.
    CERTS=$("$KEYTOOL" -printcert -jarfile "$ARTIFACT" 2>&1)
    STATUS=$?
    if [ $STATUS -ne 0 ]; then
      echo "$CERTS" >&2
      echo "::error::$(basename "$ARTIFACT") is NOT signed ($(echo "$CERTS" | head -n 1))." >&2
      echo "If this was a release build: the keystore secrets are absent or wrong." >&2
      exit 1
    fi
    SUBJECT=$(echo "$CERTS" | sed -n 's/^Owner: //p' | head -n 1)
    SHA256=$(echo "$CERTS" | sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)
    SHA1=$(echo "$CERTS" | sed -n 's/^[[:space:]]*SHA1: //p' | head -n 1)
    ;;
  *)
    CERTS=$("$APKSIGNER" verify --print-certs "$ARTIFACT" 2>&1)
    STATUS=$?
    if [ $STATUS -ne 0 ]; then
      echo "$CERTS" >&2
      echo "::error::$(basename "$ARTIFACT") is NOT signed ($(echo "$CERTS" | head -n 1))." >&2
      echo "If this was a release build: the keystore secrets are absent or wrong." >&2
      exit 1
    fi
    # Three spellings in the wild, depending on the build-tools release and on
    # whether the APK is signed v1, v2 or both:
    #   Signer #1 certificate DN: ...
    #   V2 Signer: certificate DN: ...
    #   V3 Signer: certificate DN: ...
    # The prefix is stripped before matching, so a new scheme number does not
    # silently turn into "could not read a signer" on a signed artifact.
    NORMALISED=$(echo "$CERTS" | sed -e 's/^V[0-9] Signer: //')
    SUBJECT=$(echo "$NORMALISED" | sed -n 's/^Signer #[0-9]* certificate DN: //p' | head -n 1)
    [ -n "$SUBJECT" ] || SUBJECT=$(echo "$NORMALISED" | sed -n 's/^certificate DN: //p' | head -n 1)
    SHA256=$(echo "$NORMALISED" | sed -n 's/^Signer #[0-9]* certificate SHA-256 digest: //p' | head -n 1)
    [ -n "$SHA256" ] || SHA256=$(echo "$NORMALISED" | sed -n 's/^certificate SHA-256 digest: //p' | head -n 1)
    SHA1=$(echo "$NORMALISED" | sed -n 's/^Signer #[0-9]* certificate SHA-1 digest: //p' | head -n 1)
    [ -n "$SHA1" ] || SHA1=$(echo "$NORMALISED" | sed -n 's/^certificate SHA-1 digest: //p' | head -n 1)
    # apksigner verified it but printed no certificate: some build-tools
    # release ignores --print-certs. The APK is also JAR-signed (v1) unless it
    # was built v2-only, so keytool can answer for it. Not reached in the normal
    # case — but the alternative is a red build that says "could not read a
    # signer" about an artifact that is signed correctly.
    if [ -z "$SUBJECT" ] && [ -n "$KEYTOOL" ] && [ -x "$KEYTOOL" ]; then
      JAR_CERTS=$("$KEYTOOL" -printcert -jarfile "$ARTIFACT" 2>&1)
      if [ $? -eq 0 ]; then
        CERTS=$(printf '%s\n%s' "$CERTS" "$JAR_CERTS")
        SUBJECT=$(echo "$JAR_CERTS" | sed -n 's/^Owner: //p' | head -n 1)
        SHA256=$(echo "$JAR_CERTS" | sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)
        SHA1=$(echo "$JAR_CERTS" | sed -n 's/^[[:space:]]*SHA1: //p' | head -n 1)
      fi
    fi
    ;;
esac

if [ -z "$SUBJECT" ]; then
  echo "$CERTS" >&2
  # One line, because this is what a workflows annotation shows.
  detail=$(echo "$CERTS" | grep -a . | head -n 2 | tr '\n' ' ' | sed -e 's/%/%25/g')
  echo "::error::could not read a signer from $(basename "$ARTIFACT") (said: ${detail:-nothing})" >&2
  exit 2
fi

echo "Artifact : $(basename "$ARTIFACT")"
echo "Signer   : $SUBJECT"
[ -n "$SHA256" ] && echo "SHA-256  : $SHA256"
[ -n "$SHA1" ] && echo "SHA-1    : $SHA1"

# --- reject the debug certificate -------------------------------------------
# The Android debug key's DN is "CN=Android Debug, O=Android, C=US" and it is
# regenerated on every CI run, so it can never be the principal Play trusts.
DEBUG_CN="CN=Android Debug"
if echo "$SUBJECT" | grep -q "$DEBUG_CN"; then
  echo "::error::$(basename "$ARTIFACT") is signed with the ANDROID DEBUG KEY. Play will reject it. Supply ANDROID_KEYSTORE_BASE64 / _PASSWORD / KEY_ALIAS / KEY_PASSWORD (or run tool/setup_signing.sh)." >&2
  exit 1
fi

# --- if a throwaway key was used, say so loudly ------------------------------
# A self-generated local key is fine for local QA and useless for Play: Play
# pins the upload key on the first upload and refuses every later certificate.
case "$SUBJECT" in
  *"CN=Android Debug"*) ;; # already handled
  *"NTB LOCAL QA"*|*"localhost"*)
    echo "::warning::signed with a LOCAL QA key, not your production upload key. Fine for testing on your own device; do NOT upload this to Play." ;;
esac

# --- optional: pin the expected certificate ---------------------------------
# Set NTB_EXPECTED_SHA256 (e.g. a repository secret) to make this an exact
# match rather than a "not obviously wrong" check.
#
# The colon format is not the pin's business. `apksigner` prints
# `B5:DC:BF:…`, `keytool -list -v` prints `B5DCBF…`, and both describe the same
# certificate — so compare on hex digits only. Failing a correct key because the
# colons are missing is a false alarm about the one thing CI exists to prove.
strip_colons() { printf '%s' "${1:-}" | tr -d ':[:space:]' | tr 'A-F' 'a-f'; }

if [ -n "${NTB_EXPECTED_SHA256:-}" ]; then
  have=$(strip_colons "$SHA256")
  want=$(strip_colons "$NTB_EXPECTED_SHA256")
  if [ "$have" != "$want" ]; then
    echo "::error::certificate mismatch. Expected $NTB_EXPECTED_SHA256, got $SHA256." >&2
    echo "This artifact was NOT signed with the production upload key." >&2
    exit 1
  fi
  echo "Certificate matches NTB_EXPECTED_SHA256."
fi

echo "OK: signed with a non-debug certificate."
exit 0
