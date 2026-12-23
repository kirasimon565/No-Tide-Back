# Release signing

The `.aab` you upload to Play must be signed by **your production certificate**.
This document is the whole path from "I have a keystore" to "CI proves it".

## The bug this replaces

Two things were true at once, and together they were invisible:

- `android/app/build.gradle` fell back to **debug signing** whenever no keystore
  was supplied. A release build always succeeded.
- `.github/workflows/release.yml` verified a **split APK** with `apksigner` and
  never looked at the `.aab`.

So a bundle signed with the throwaway CI debug key could have been built,
published to a GitHub Release, uploaded to Play, and rejected days later when
the first person tried to install it. Nothing in CI would have said a word.

Both halves are fixed:

- A release build is now **unsigned** unless `android/key.properties` exists.
  `NTB_ALLOW_DEBUG_SIGNING=true` is the only way to get the old behaviour, and
  CI never sets it.
- `tool/verify_release_signature.sh` checks the actual artifact — AAB included —
  and fails on an unsigned file or the Android debug certificate.

## One-time setup

```bash
# No keystore yet? Create an upload key (valid ~27 years):
keytool -genkeypair -v \
  -keystore ~/no-tide-back-upload.jks -alias upload \
  -keyalg RSA -keysize 4096 -validity 10000 -storetype JKS

# Then install it and get the secret list printed out:
tool/setup_signing.sh ~/no-tide-back-upload.jks
```

The script copies the keystore to `android/app/upload-keystore.jks`, writes
`android/key.properties` with **placeholder** passwords for you to fill in, and
prints the four repository secrets CI needs. Both files are already git-ignored.

Then set these in **Settings → Secrets and variables → Actions**:

| Secret | What it is |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 < upload-keystore.jks` (one line) |
| `ANDROID_KEYSTORE_PASSWORD` | store password |
| `ANDROID_KEY_ALIAS` | key alias, printed by the setup script |
| `ANDROID_KEY_PASSWORD` | key password |
| `NTB_EXPECTED_SHA256` *(optional, recommended)* | the certificate SHA-256; CI then refuses anything signed by a different key |

### Getting the value, without a colon-based mix-up

It is the **upload key's** SHA-256 — the same certificate whose SHA-1 is already
in `google-services.json` — not Play's app-signing certificate. Two formats exist
and only one matches CI:

* **`apksigner` prints colons** — `B5:DC:BF:CF:F6:DC:58:D0:A1:…` (32 pairs).
* **`keytool -list -v` prints raw hex** — a `SHA256: B5DCBF…` line, no colons.

**Either format is accepted.** The comparison strips colons and whitespace from
both sides and lowercases them, so a correct key never fails over punctuation.
It used to compare the strings verbatim, which meant a `keytool` value failed
exactly like a wrong key — the worst kind of false alarm, since the check exists
to catch a *wrong* certificate and instead reported a correct one as wrong.

A genuine mismatch still fails, with both digests printed: `certificate mismatch.
Expected …, got …`.

**Where to get it:** the run summary of any signed build prints `SHA-256` under
*Signing certificate*. Copy that line verbatim — it is already in CI's format.
That is faster and safer than reconstructing it from `keytool`.

**How it differs from the licensing key:** that one read fine as a *variable*
(a public key, not a credential). This one pins a fingerprint, and while it is
not secret either, keeping it in **Secrets** matches how the other four signing
values are stored — no security difference, just one tab to look in.

`NTB_EXPECTED_SHA256` is what turns "not obviously wrong" into "provably the
right key". Without it, a self-generated QA key would still pass — the script
warns loudly, but only the pin makes it a hard failure.

## Which key is it?

Play Console → your app → **Setup → App signing**.

- **Play App Signing on (default for new apps):** the keystore you hold is the
  *upload* key. Google holds the app signing key. If the upload key is lost,
  support can reset it.
- **Self-managed:** the keystore *is* the app signing key. Lose it and you can
  never update that listing again.

Check the SHA-256 on that page against the one `tool/setup_signing.sh` printed.
If the app is already published, a mismatched key is rejected with *"the
certificate does not match the one used to sign the previous version"* — better
to discover that here than after a build.

## The bundle build itself

`tool/build_aab.sh` builds and verifies the Play bundle. Flutter's upstream
Gradle-plugin fix for the `libapp.so` staging and symbol-check regressions is
tracked by [flutter/flutter#186810](https://github.com/flutter/flutter/issues/186810)
and [flutter/flutter#187388](https://github.com/flutter/flutter/issues/187388),
and merged in [PR #188119](https://github.com/flutter/flutter/pull/188119).
Because CI follows the moving `stable` channel, the build workflow records the
actual Flutter version and revision; do not infer the runner version from this
document or an anecdotal report.

The release build sets `ndk.debugSymbolLevel` to `SYMBOL_TABLE`. On both the
normal-success path and the narrowly allowed Flutter post-build fallback,
`tool/verify_aab_symbols.py` inspects the AAB's native libraries and AGP bundle
metadata and requires non-empty symbol entries for both `libapp.so` and
`libflutter.so` for every ABI that contains both libraries. A valid signature
alone is not symbol proof. The fallback still fails if the AAB is missing either
library or its symbols; its warning now means Flutter's check disagreed with the
AAB inspection, not that symbolication was silently waived.

This verifies the entries are packaged in the bundle; it cannot prove Play's
upload pipeline accepted them or that a particular crash will symbolicate.
Confirm Play Console's native-symbol status after upload. Do not remove
`SYMBOL_TABLE` to silence a Flutter check failure.

Play's native symbol tables are separate from Dart obfuscation symbols and
Crashlytics Dart stack traces.

## Verified builds

```bash
tool/qa_device.sh --install         # build + verify + install on the phone
tool/verify_release_signature.sh build/app/outputs/bundle/release/app-release.aab
python3 tool/verify_aab_symbols.py build/app/outputs/bundle/release/app-release.aab
```

Exit codes: `0` signed with a non-debug certificate, `1` unsigned or debug-signed,
`2` nothing to verify. CI fails the release job on `1` and `2`.

## Backups

The `.jks` and its password go in a password manager *and* somewhere offline.
With Play App Signing, losing the upload key costs you a support ticket. With
self-managed signing it costs you the app.
