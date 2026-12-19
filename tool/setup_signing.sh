#!/usr/bin/env bash
# One-time setup: put the production upload keystore where the release build and
# CI can use it.
#
#   tool/setup_signing.sh /path/to/upload-keystore.jks
#
# Two ways to sign a release, and you should decide which one you are doing:
#
#   A) PLAY APP SIGNING (recommended, and the default for new apps)
#      Google holds the app signing key. You upload with an *upload key*. If the
#      upload key is ever lost, support can reset it - that is the whole point.
#      The keystore this script installs is the upload key.
#
#   B) SELF-MANAGED SIGNING (old apps)
#      The keystore here IS the app signing key. Lose it and you cannot ship an
#      update to the same listing, ever. Back it up somewhere that is not this
#      laptop.
#
# Either way, nothing secret is committed: android/key.properties and the .jks
# are already git-ignored. CI reads them from repository secrets instead.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

KEYSTORE="${1:-}"
if [ -z "$KEYSTORE" ]; then
  cat <<'USAGE'
usage: tool/setup_signing.sh /path/to/keystore.jks

No keystore yet? Create an upload key (valid 30 years):

  keytool -genkeypair -v \
    -keystore ~/no-tide-back-upload.jks -alias upload \
    -keyalg RSA -keysize 4096 -validity 10000 \
    -storetype JKS

You will be asked for a store password and a key password - use a real one and
put it in a password manager. Then run this script and add the four repository
secrets it prints.
USAGE
  exit 2
fi

if [ ! -f "$KEYSTORE" ]; then
  echo "::error::no keystore at $KEYSTORE" >&2
  exit 1
fi

KEYTOOL=$(command -v keytool || true)
if [ -z "$KEYTOOL" ] && [ -n "${JAVA_HOME:-}" ]; then
  KEYTOOL="$JAVA_HOME/bin/keytool"
fi
if [ -z "$KEYTOOL" ] || [ ! -x "$KEYTOOL" ]; then
  echo "::error::keytool not found. Install a JDK 17+ or set JAVA_HOME." >&2
  exit 2
fi

echo "Reading $KEYSTORE"
CERT=$("$KEYTOOL" -list -v -keystore "$KEYSTORE" 2>/dev/null)
if [ $? -ne 0 ]; then
  echo "::error::could not read the keystore. Wrong password?" >&2
  exit 1
fi

ALIAS=$(echo "$CERT" | sed -n 's/^Alias name: //p' | head -n 1)
SHA256=$(echo "$CERT" | sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)
OWNER=$(echo "$CERT" | sed -n 's/^Owner: //p' | head -n 1)

if [ -z "$ALIAS" ]; then
  echo "::error::the keystore has no entry alias." >&2
  exit 1
fi

echo
echo "  alias  : $ALIAS"
echo "  owner  : $OWNER"
echo "  SHA-256: $SHA256"
echo

# --- install locally --------------------------------------------------------
cp "$KEYSTORE" android/app/upload-keystore.jks
chmod 600 android/app/upload-keystore.jks

printf 'storeFile=upload-keystore.jks\nstorePassword=%s\nkeyAlias=%s\nkeyPassword=%s\n' \
  '__STORE_PASSWORD__' "$ALIAS" '__KEY_PASSWORD__' > android/key.properties
chmod 600 android/key.properties

echo "Installed android/app/upload-keystore.jks and wrote android/key.properties"
echo "with PLACEHOLDERS for the two passwords - edit that file and put the real"
echo "ones in. It is git-ignored; keep it that way."
echo

# --- what CI needs ----------------------------------------------------------
echo "Repository secrets to set (Settings -> Secrets -> Actions):"
echo
echo "  ANDROID_KEYSTORE_BASE64   = $(base64 < "$KEYSTORE" | tr -d '\n' | head -c 40)...  (paste the whole base64)"
echo "  ANDROID_KEYSTORE_PASSWORD = <your store password>"
echo "  ANDROID_KEY_ALIAS         = $ALIAS"
echo "  ANDROID_KEY_PASSWORD      = <your key password>"
echo
if [ -n "$SHA256" ]; then
  echo "Optional but recommended - pins the certificate so CI cannot ship a"
  echo "bundle signed by anything else (including a self-generated QA key):"
  echo
  echo "  NTB_EXPECTED_SHA256       = $SHA256"
  echo
fi

# --- catch the most common mistake -----------------------------------------
echo "Before you rely on this key:"
echo "  1. Play Console -> your app -> Setup -> App signing. If Play App Signing"
echo "     is on, THIS key is the upload key, not the app signing key. Good."
echo "  2. If your app is already published, the certificate above must match"
echo "     the one already registered, or Play will refuse the upload with"
echo "     'the certificate does not match the one used to sign the previous"
echo "     version'. Check it against the SHA-256 on that page now."
echo "  3. Back the .jks and its password up somewhere durable. Losing it is"
echo "     survivable with Play App Signing and fatal without it."
