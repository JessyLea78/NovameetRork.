#!/usr/bin/env python3
"""Wait until an uploaded TestFlight build is visible and VALID in App Store Connect."""
from __future__ import annotations

import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api.appstoreconnect.apple.com/v1"


def required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"Missing required environment variable: {name}")
    return value


def make_token() -> str:
    import jwt

    key_path = Path(required("ASC_KEY_PATH"))
    key = key_path.read_text(encoding="utf-8")
    now = int(time.time())
    return jwt.encode(
        {"iss": required("ASC_ISSUER_ID"), "iat": now - 10, "exp": now + 600,
         "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": required("ASC_KEY_ID"), "typ": "JWT"},
    )


def get_json(path: str, token: str) -> dict:
    request = urllib.request.Request(
        f"{API}{path}",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
    )
    last_error: Exception | None = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                import json
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            body = error.read().decode("utf-8", errors="replace")[:1000]
            if error.code not in (429, 500, 502, 503, 504) or attempt == 3:
                raise RuntimeError(f"App Store Connect HTTP {error.code}: {body}") from error
            last_error = error
        except (urllib.error.URLError, TimeoutError) as error:
            if attempt == 3:
                raise RuntimeError(f"App Store Connect request failed: {error}") from error
            last_error = error
        time.sleep(min(2 ** attempt, 8))
    raise RuntimeError(f"App Store Connect request failed: {last_error}")


def matching_build(payload: dict, build_number: str, marketing_version: str) -> dict | None:
    included = {
        item.get("id"): item
        for item in payload.get("included", [])
        if item.get("type") == "preReleaseVersions"
    }
    for build in payload.get("data", []):
        attrs = build.get("attributes", {})
        if str(attrs.get("version", "")) != build_number:
            continue
        rel = build.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}
        pre_release = included.get(rel.get("id"), {}).get("attributes", {})
        if pre_release.get("version") == marketing_version:
            return build
    return None


def main() -> int:
    bundle_id = required("APP_BUNDLE_ID")
    marketing_version = required("APP_MARKETING_VERSION")
    build_number = required("APP_BUILD_NUMBER")
    timeout = int(os.environ.get("ASC_PROCESSING_TIMEOUT_SECONDS", "1800"))
    token = make_token()

    apps_query = urllib.parse.urlencode({"filter[bundleId]": bundle_id, "limit": "2"})
    apps = get_json(f"/apps?{apps_query}", token).get("data", [])
    if len(apps) != 1:
        raise RuntimeError(f"Expected exactly one App Store Connect app for bundle {bundle_id}; found {len(apps)}")
    app_id = apps[0]["id"]

    query = urllib.parse.urlencode({
        "filter[app]": app_id,
        "filter[buildNumber]": build_number,
        "filter[preReleaseVersion.version]": marketing_version,
        "include": "preReleaseVersion",
        "limit": "200",
    })
    deadline = time.monotonic() + timeout
    last_state = "not visible yet"
    while True:
        payload = get_json(f"/builds?{query}", token)
        build = matching_build(payload, build_number, marketing_version)
        if build:
            attrs = build.get("attributes", {})
            state = attrs.get("processingState", "unknown")
            last_state = state
            if state in {"FAILED", "INVALID"}:
                raise RuntimeError(f"Apple received build {marketing_version} ({build_number}) but processing state is {state}")
            if state == "VALID":
                print(
                    "APPLE_BUILD_CONFIRMED "
                    f"version={marketing_version} build={build_number} state={state} "
                    f"apple_id={build.get('id')} uploaded={attrs.get('uploadedDate', 'unknown')}"
                )
                return 0
        if time.monotonic() >= deadline:
            raise RuntimeError(
                f"Build {marketing_version} ({build_number}) was not confirmed VALID within {timeout}s; "
                f"last state: {last_state}"
            )
        print(f"Waiting for App Store Connect processing; last state: {last_state}", flush=True)
        time.sleep(min(60, max(1, int(deadline - time.monotonic()))))


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
