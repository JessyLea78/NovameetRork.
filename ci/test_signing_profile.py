import plistlib
import unittest
from pathlib import Path

from signing_profile import profile_contract_errors

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_GROUP = "group.app.rork.vfshalqd7dzrrfyc7qzi1"
EXPECTED_TEAM = "RDJBD672X4"
SHARE_BUNDLE = "app.rork.vfshalqd7dzrrfyc7qzi1.share"


def make_profile(*, bundle=SHARE_BUNDLE, team=EXPECTED_TEAM,
                 group=EXPECTED_GROUP, get_task_allow=False,
                 provisioned_devices=None):
    entitlements = {
        "application-identifier": f"{team}.{bundle}",
        "com.apple.developer.team-identifier": team,
        "com.apple.security.application-groups": [group] if group else [],
        "get-task-allow": get_task_allow,
    }
    profile = {
        "Entitlements": entitlements,
        "TeamIdentifier": [team],
    }
    if provisioned_devices is not None:
        profile["ProvisionedDevices"] = provisioned_devices
    return plistlib.dumps(profile, fmt=plistlib.FMT_XML)


class SigningProfileContractTests(unittest.TestCase):
    def errors(self, content):
        return profile_contract_errors(content, bundle_id=SHARE_BUNDLE,
                                       team_id=EXPECTED_TEAM, app_group=EXPECTED_GROUP)

    def test_accepts_matching_app_store_share_profile(self):
        self.assertEqual(self.errors(make_profile()), [])

    def test_rejects_missing_app_group(self):
        self.assertIn("App Group mismatch", self.errors(make_profile(group="")))

    def test_rejects_wrong_team_in_profile_or_entitlement(self):
        errors = self.errors(make_profile(team="OTHERTEAM"))
        self.assertIn("application-identifier mismatch", errors)
        self.assertIn("TeamIdentifier mismatch", errors)
        self.assertIn("team entitlement mismatch", errors)

    def test_rejects_wrong_bundle_identifier(self):
        self.assertIn("application-identifier mismatch",
                      self.errors(make_profile(bundle="app.wrong.share")))

    def test_rejects_development_or_ad_hoc_profile(self):
        self.assertIn("get-task-allow must be false",
                      self.errors(make_profile(get_task_allow=True)))
        self.assertIn("profile is not App Store distribution",
                      self.errors(make_profile(provisioned_devices=["UDID"])))

    def test_ci_requires_expected_team_and_checks_both_profiles(self):
        source = (ROOT / "ci/setup-signing.py").read_text()
        self.assertIn('EXPECTED_TEAM = "RDJBD672X4"', source)
        self.assertIn("if TEAM != EXPECTED_TEAM:", source)
        self.assertIn("profile_contract_errors(", source)
        self.assertIn("bundle_id=SHARE_BUNDLE, team_id=TEAM, app_group=APP_GROUP", source)


if __name__ == "__main__":
    unittest.main()
