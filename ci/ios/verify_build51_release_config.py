#!/usr/bin/env python3
"""Read-only release config checks: all Xcode product targets must remain iPhone-only."""
from __future__ import annotations

import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PBX = ROOT / "ios-novameet/NovaMeet.xcodeproj/project.pbxproj"
ENTITLEMENTS = ROOT / "ios-novameet/NovaMeet.entitlements"
CONFIG = ROOT / "ci/config.json"
IPA_CHECK = ROOT / "ci/verify-ipa.sh"
XCODE_SHIM = ROOT / "ci/xcodebuild-shim.sh"
EXPECTED_BUNDLE = "app.rork.vfshalqd7dzrrfyc7qzi1"
EXPECTED_MARKETING = "1.0.12"
EXPECTED_BUILD = "51"


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def settings(block: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for key, value in re.findall(r"^\s*([A-Z0-9_]+)\s*=\s*(.*?);\s*$", block, re.M):
        out[key] = value.strip().strip('"')
    return out


text = PBX.read_text()
targets = re.findall(r"isa = PBXNativeTarget;.*?\n\s*name = ([^;]+);", text, re.S)
targets = [name.strip().strip('"') for name in targets]
expected_targets = {"NovaMeet", "NovaMeetTests", "NovaMeetUITests"}
if set(targets) != expected_targets:
    fail(f"Unexpected Xcode targets/extensions: {targets}")
if ".appex" in text or "com.apple.product-type.app-extension" in text:
    fail("Found an app extension target not covered by this check")

blocks = re.findall(
    r"(?ms)^\s*[A-F0-9]{24} /\*.*?\*/ = \{\n\s*isa = XCBuildConfiguration;.*?^\s*\};",
    text,
)
product_configs = []
for block in blocks:
    value = settings(block)
    if "PRODUCT_BUNDLE_IDENTIFIER" not in value:
        continue
    product_configs.append(value)
    target_family = value.get("TARGETED_DEVICE_FAMILY")
    if target_family != "1":
        fail(f"{value.get('PRODUCT_BUNDLE_IDENTIFIER')} has TARGETED_DEVICE_FAMILY={target_family!r}, expected only '1'")
if len(product_configs) != 6:
    fail(f"Expected Debug/Release settings for 3 product targets (6 configs), found {len(product_configs)}")
if any(re.search(r"TARGETED_DEVICE_FAMILY\s*=\s*['\"]?1\s*,\s*2", text) for _ in [0]):
    fail("Found a universal iPhone/iPad TARGETED_DEVICE_FAMILY setting")

app_configs = [c for c in product_configs if c.get("PRODUCT_BUNDLE_IDENTIFIER") == EXPECTED_BUNDLE]
if len(app_configs) != 2:
    fail(f"Expected exactly two app configurations with {EXPECTED_BUNDLE}; found {len(app_configs)}")
for c in app_configs:
    if c.get("MARKETING_VERSION") != EXPECTED_MARKETING or c.get("CURRENT_PROJECT_VERSION") != EXPECTED_BUILD:
        fail(f"App version/build mismatch: marketing={c.get('MARKETING_VERSION')}, build={c.get('CURRENT_PROJECT_VERSION')}")
    if c.get("CODE_SIGN_ENTITLEMENTS") != "NovaMeet.entitlements":
        fail("App target is not using the reviewed NovaMeet.entitlements file")
    if c.get("CODE_SIGN_STYLE") != "Automatic":
        fail(f"Unexpected signing style: {c.get('CODE_SIGN_STYLE')}")
    if c.get("DEVELOPMENT_TEAM"):
        fail("Unexpectedly found a locally configured Development Team")

cfg = json.loads(CONFIG.read_text())
if cfg.get("application_officielle", {}).get("bundle") != EXPECTED_BUNDLE:
    fail("ci/config.json official app Bundle ID differs from the Xcode app target")
if cfg.get("application_a_retirer", {}).get("bundle") != "com.zola.novameet":
    fail("Legacy bundle identity changed unexpectedly; do not select it without live ASC confirmation")
if "com.zola.novameet" in text:
    fail("The legacy Bundle ID is present in the Xcode project")

with ENTITLEMENTS.open("rb") as f:
    entitlements = plistlib.load(f)
if "com.apple.security.application-groups" in entitlements:
    fail("Unexpected App Groups entitlement; reconcile before release")
required = {"aps-environment", "com.apple.developer.game-center", "com.apple.developer.associated-domains", "com.apple.developer.applesignin"}
missing = required - set(entitlements)
if missing:
    fail(f"Missing expected app entitlements: {sorted(missing)}")

ipa_text = IPA_CHECK.read_text()
shim_text = XCODE_SHIM.read_text()
if 'if [ "$famille" != "1" ]' not in ipa_text or "verify-ipa.sh" not in shim_text:
    fail("The exported IPA iPhone-only gate is missing or not wired into the export shim")

print("PASS: NovaMeet and both XCTest targets have iPhone-only family=1 in Debug and Release (6/6 product configurations).")
print(f"PASS: app identity/version/build match local release config: {EXPECTED_BUNDLE} {EXPECTED_MARKETING} ({EXPECTED_BUILD}).")
print("PASS: no app extension target or App Groups entitlement; known Apple capabilities are present.")
print("PASS: IPA export shim enforces UIDeviceFamily exactly [1].")
print(f"INFO: source aps-environment={entitlements['aps-environment']!r}; distribution profile must sign as production.")
print("INFO: official-app identity is the local repository declaration; App Store Connect itself is not queried by this script.")
print("INFO: signing team is unset in this checkout; archive/upload must stop until the authorized Apple team/profile is selected.")
