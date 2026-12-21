#!/usr/bin/env bash
# Single entry point for every build, so the version shown in the UI, the APK
# version and the artifact names can never drift apart.
#
#   tool/build.sh apk            release APK, versioned from ./version.yml
#   tool/build.sh aab            release App Bundle
#   tool/build.sh debug          debug APK (sandbox grants, no store account)
#
# Publish a release by editing ./version.yml (one line, e.g. `version: 1.0.1`).
# Nothing else in the repository needs to change.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION_FILE="$ROOT/version.yml"
[ -f "$VERSION_FILE" ] || { echo "missing $VERSION_FILE" >&2; exit 1; }

# One line, `version: 1.2.3`. Parsed with sed rather than a YAML library so the
# build needs no extra dependency; the file is deliberately trivial YAML.
VERSION="$(sed -n 's/^[[:space:]]*version:[[:space:]]*//p' "$VERSION_FILE" | head -n 1)"
# Strip whitespace, stray quotes and a leading "v".
VERSION="${VERSION//[[:space:]]/}"
VERSION="${VERSION//\"/}"
VERSION="${VERSION//\'/}"
VERSION="${VERSION#v}"

[ -n "$VERSION" ] || { echo "no 'version:' key in $VERSION_FILE" >&2; exit 1; }
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "version must look like 1.2.3, got '$VERSION' (in $VERSION_FILE)" >&2
  exit 1
}

# Android needs a monotonically increasing integer; CI supplies the run number,
# a local build derives it from the version so two local builds can differ.
BUILD_NUMBER="${NTB_BUILD_NUMBER:-$(echo "$VERSION" | awk -F. '{print $1*10000+$2*100+$3}')}"

TARGET="${1:-apk}"
shift || true

COMMON=(
  --build-name "$VERSION"
  --build-number "$BUILD_NUMBER"
  --dart-define=NTB_VERSION="$VERSION"
)

# The Play licensing key, if the caller has it in the environment. It is a
# public key, so it is not a secret — but it does not exist until the app exists
# in Play Console, which is why it is optional. Purchases are disabled by the
# default safe-release switch regardless of this value. When the diagnostic is
# used in a future backend-backed flow, this remains no substitute for trusted
# server verification; see docs/payments.md.
if [ -n "${NTB_PLAY_LICENSING_KEY:-}" ]; then
  COMMON+=(--dart-define=NTB_PLAY_LICENSING_KEY="$NTB_PLAY_LICENSING_KEY")
fi

echo "No Tide Back $VERSION (build $BUILD_NUMBER) -> $TARGET"

case "$TARGET" in
  apk)   flutter build apk --release "${COMMON[@]}" "$@" ;;
  aab)   flutter build appbundle --release "${COMMON[@]}" "$@" ;;
  debug) flutter build apk --debug "${COMMON[@]}" "$@" ;;
  *)     echo "unknown target '$TARGET' (apk | aab | debug)" >&2; exit 1 ;;
esac
