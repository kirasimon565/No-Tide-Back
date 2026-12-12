#!/usr/bin/env python3
"""Upload an AAB to Play Internal App Sharing, and print the install URL.

Why this exists
---------------
Google Play Billing refuses the purchase flow unless the app was installed by
Play *and* carries Play's own signature. A sideloaded APK from GitHub, APKPure or
anywhere else therefore cannot buy, no matter how it is signed — for a game that
has opted into Play App Signing, the delivered APK is signed with a key the
developer does not hold, so no locally-built APK can ever match it.

Internal App Sharing is the one route that satisfies both conditions and still
delivers in minutes: Play re-signs the bundle with the distribution key, hands
back a link, and installing through that link registers the Play installer. There
is no review queue and no version-code conflict with the closed test.

    PLAY_SERVICE_ACCOUNT_JSON=/path/to/sa.json \\
        tool/play_internal_sharing.py build/app/outputs/bundle/release/app.aab

Prints the download URL on stdout and nothing else, so a caller can capture it.

The service account needs **Release to testing tracks** (or Admin) for this app,
and the Play Developer API must be enabled on its project. A 401 means the JSON is
not a usable service account; a 403 means the account exists but lacks access to
this app.
"""

from __future__ import annotations

import json
import os
import sys

PACKAGE = "com.eyeswatchinggames.no_tide_back"
API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications"
SCOPES = ["https://www.googleapis.com/auth/androidpublisher"]


def _fail(title: str, body: str) -> None:
    """Print a GitHub-annotation-shaped error and exit non-zero.

    The body is truncated because a Play error message is often a wall of HTML,
    and an annotation that is 20 KB long is unreadable on a phone.
    """
    detail = body.strip().replace("\n", " ")[:800]
    print(f"::error title={title}::{detail}")
    sys.exit(1)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: play_internal_sharing.py <bundle.aab>", file=sys.stderr)
        return 2
    bundle_path = argv[1]
    if not os.path.isfile(bundle_path):
        _fail("Internal App Sharing", f"no bundle at {bundle_path}")

    key_path = os.environ.get("PLAY_SERVICE_ACCOUNT", "/tmp/play-sa.json")
    try:
        import requests
        from google.auth.transport.requests import Request
        from google.oauth2 import service_account
    except ImportError as error:  # pragma: no cover - CI installs these
        _fail("Internal App Sharing", f"missing dependency: {error}")

    try:
        creds = service_account.Credentials.from_service_account_file(
            key_path, scopes=SCOPES
        )
    except Exception as error:  # noqa: BLE001 - reported, not raised
        _fail("Internal App Sharing", f"service account JSON is unusable: {error}")

    creds.refresh(Request())
    headers = {"Authorization": f"Bearer {creds.token}"}

    # An edit is required before a bundle can be validated, but no track is
    # assigned: this upload exists to make the version code known to Play, which
    # Internal App Sharing needs. Committing without a track publishes nothing to
    # any tester, which is exactly what is wanted here.
    edit = requests.post(f"{API}/{PACKAGE}/edits", headers=headers, timeout=60)
    if edit.status_code >= 400:
        _fail("Internal App Sharing (edit)", edit.text)
    edit_id = edit.json()["id"]

    with open(bundle_path, "rb") as handle:
        upload = requests.post(
            f"{API}/{PACKAGE}/edits/{edit_id}/bundles",
            headers={**headers, "Content-Type": "application/octet-stream"},
            data=handle,
            timeout=600,
        )
    if upload.status_code >= 400:
        _fail("Internal App Sharing (upload)", upload.text)
    version_code = upload.json().get("versionCode")

    commit = requests.post(
        f"{API}/{PACKAGE}/edits/{edit_id}:commit", headers=headers, timeout=300
    )
    if commit.status_code >= 400:
        _fail("Internal App Sharing (commit)", commit.text)

    with open(bundle_path, "rb") as handle:
        share = requests.post(
            f"{API}/{PACKAGE}/internalappsharingartifacts:upload",
            headers={**headers, "Content-Type": "application/octet-stream"},
            data=handle.read(),
            timeout=600,
        )
    if share.status_code >= 400:
        _fail("Internal App Sharing (share)", share.text)

    url = share.json().get("downloadUrl") or ""
    if not url:
        _fail("Internal App Sharing", f"no downloadUrl in {json.dumps(share.json())[:400]}")
    print(url)
    print(f"versionCode {version_code}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
