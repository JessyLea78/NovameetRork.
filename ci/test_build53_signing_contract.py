import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBX = ROOT / "ios-novameet/NovaMeet.xcodeproj/project.pbxproj"
ENTITLEMENTS = ROOT / "ios-novameet/NovaMeetShareExtension/ShareExtension.entitlements"
SIGNING = ROOT / "ci/setup-signing.py"
SHIM = ROOT / "ci/xcodebuild-shim.sh"
VERIFY_IPA = ROOT / "ci/verify-ipa.sh"


class Build53SigningContractTests(unittest.TestCase):
    def test_share_bundle_id_is_project_defined_and_consistent(self):
        text = PBX.read_text()
        share_configs = [line for line in text.splitlines()
                         if "isa = XCBuildConfiguration;" in line
                         and "CODE_SIGN_ENTITLEMENTS = NovaMeetShareExtension/ShareExtension.entitlements;" in line]
        ids = {re.search(r"PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);", line).group(1)
               for line in share_configs}
        self.assertEqual(len(share_configs), 2)
        self.assertEqual(ids, {"app.rork.vfshalqd7dzrrfyc7qzi1.share"})
        self.assertTrue(all('TARGETED_DEVICE_FAMILY = "1";' in line for line in share_configs))
        self.assertNotIn('TARGETED_DEVICE_FAMILY = "1,2";', text)

    def test_app_group_is_identical_in_entitlements_and_signing_guard(self):
        import plistlib
        with ENTITLEMENTS.open("rb") as f:
            entitlements = plistlib.load(f)
        expected = "group.app.rork.vfshalqd7dzrrfyc7qzi1"
        self.assertEqual(entitlements["com.apple.security.application-groups"], [expected])
        source = SIGNING.read_text()
        self.assertIn(f'APP_GROUP = "{expected}"', source)
        self.assertIn("profile_contract_errors(", source)
        self.assertIn("bundle_id=SHARE_BUNDLE, team_id=TEAM, app_group=APP_GROUP", source)
        self.assertIn("_share_bundle_du_projet()", source)

    def test_manual_export_maps_both_bundle_ids_to_profiles(self):
        source = SIGNING.read_text()
        shim = SHIM.read_text()
        self.assertIn('SHARE_PROFILE_NAME=', source)
        self.assertIn('profiles[bundle] = profile', shim)
        self.assertIn('DEVELOPMENT_TEAM = "{TEAM}"', source)
        self.assertIn('PROVISIONING_PROFILE_SPECIFIER', source)

    def test_export_verifier_checks_signed_team_and_group_for_both_targets(self):
        source = VERIFY_IPA.read_text()
        self.assertIn('Share Extension absente de l\'IPA', source)
        self.assertIn('signed_team', source)
        self.assertIn('profile TeamIdentifier mismatch', source)
        self.assertIn('com.apple.security.application-groups', source)
        self.assertIn('expected_group="group.app.rork.vfshalqd7dzrrfyc7qzi1"', source)


if __name__ == "__main__":
    unittest.main()
