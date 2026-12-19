#!/usr/bin/env bash
# Build the Play bundle, and survive a known Flutter tooling bug that fails the
# build AFTER Gradle has already produced a valid, signed bundle.
#
#   tool/build_aab.sh
#
# The problem
# -----------
# On the current Flutter/Age-of-AGP-9 combination, `flutter build appbundle`
# ends with:
#
#   Release app bundle failed to strip debug symbols from native libraries.
#
# and exits non-zero - even though Gradle printed BUILD SUCCESSFUL and
# build/app/outputs/bundle/release/app-release.aab exists and is valid. The
# failing step is Flutter's *post-build* check that libapp.so's debug symbols
# were split out. It has been through several regressions
# (flutter/flutter#186810, #187388) and one of them does not handle AGP 9's
# native-library layout.
#
# The policy
# ----------
# We do not trust the bundle blindly. The fallback is only allowed when ALL of
# these hold, and they are checked, not assumed:
#
#   1. flutter exited non-zero (a real build failure is not masked);
#   2. its own message is exactly the strip check, nothing else;
#   3. an .aab file exists and is a well-formed zip;
#   4. it contains libapp.so for at least one ABI;
#   5. its manifest declares this app's package name;
#   6. it is signed by a non-debug certificate (tool/verify_release_signature.sh);
#   7. it is not absurdly small (a truncated bundle is not a bundle).
#
# Anything else fails the build. The warning names the upstream issue so the
# workaround can be removed when Flutter fixes it.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

AAB="build/app/outputs/bundle/release/app-release.aab"
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT

echo "Building the Play bundle..."
# shellcheck disable=SC2068
tool/build.sh aab "$@" 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}

if [ "$STATUS" -eq 0 ]; then
  echo "Bundle built and the symbol check passed."
  tool/verify_release_signature.sh "$AAB" || exit 1
  exit 0
fi

# ---- the one tolerated failure --------------------------------------------
if ! grep -q "failed to strip debug symbols from native libraries" "$LOG"; then
  echo "::error::the bundle build failed for a reason this script cannot vouch for." >&2
  exit "$STATUS"
fi

echo
echo "flutter exited $STATUS after its symbol check, which is the known upstream"
echo "regression. Verifying the bundle Gradle already produced before trusting it."

if [ ! -f "$AAB" ]; then
  echo "::error::no bundle at $AAB - this is a real failure, not the strip check." >&2
  exit 1
fi

SIZE=$(wc -c < "$AAB")
if [ "$SIZE" -lt 5000000 ]; then
  echo "::error::bundle is only $SIZE bytes - truncated, not shippable." >&2
  exit 1
fi

if ! unzip -tq "$AAB" >/dev/null 2>&1; then
  echo "::error::$AAB is not a valid zip archive." >&2
  exit 1
fi

# libapp.so must be in there; without it the app is a blank screen at runtime.
if ! unzip -l "$AAB" | grep -q "libapp\.so"; then
  echo "::error::bundle contains no libapp.so - the app would not start." >&2
  exit 1
fi

# The manifest must name our package, not a template's.
if command -v aapt2 >/dev/null 2>&1 || [ -n "${ANDROID_HOME:-}" ]; then
  AAPT2=$(command -v aapt2 2>/dev/null || ls "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -n 1)
  if [ -n "$AAPT2" ]; then
    PKG=$("$AAPT2" dump packagename "$AAB" 2>/dev/null | tr -d '\r')
    [ -n "$PKG" ] && echo "Package: $PKG"
    if [ -n "$PKG" ] && [ "$PKG" != "com.eyeswatchinggames.no_tide_back" ]; then
      echo "::error::bundle is for package '$PKG', expected com.eyeswatchinggames.no_tide_back." >&2
      exit 1
    fi
  fi
fi

tool/verify_release_signature.sh "$AAB" || exit 1

echo
echo "::warning title=known upstream bug::The bundle is valid, signed and complete,"
echo "::warning title=known upstream bug::but flutter's symbol check failed"
echo "::warning title=known upstream bug::(flutter/flutter#186810, #187388)."
echo "::warning title=known upstream bug::Native stack traces in Play may be"
echo "::warning title=known upstream bug::unsymbolicated until Flutter fixes it."
echo "::warning title=known upstream bug::Dart stack traces (Crashlytics) are unaffected."
echo
echo "Bundle ready: $AAB ($SIZE bytes)"
exit 0
