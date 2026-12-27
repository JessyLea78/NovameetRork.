import unittest

from verify_app_store_build import matching_build


class MatchingBuildTests(unittest.TestCase):
    def setUp(self):
        self.payload = {
            "data": [
                {
                    "id": "apple-build-52",
                    "type": "builds",
                    "attributes": {"version": "52", "processingState": "VALID", "uploadedDate": "2026-11-28T10:00:00Z"},
                    "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "version-1.0.12"}}},
                },
                {
                    "id": "apple-build-51",
                    "type": "builds",
                    "attributes": {"version": "51", "processingState": "VALID"},
                    "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "version-1.0.12"}}},
                },
            ],
            "included": [
                {"id": "version-1.0.12", "type": "preReleaseVersions", "attributes": {"version": "1.0.12"}},
                {"id": "version-1.0.11", "type": "preReleaseVersions", "attributes": {"version": "1.0.11"}},
            ],
        }

    def test_matches_exact_build_and_marketing_version(self):
        self.assertEqual(matching_build(self.payload, "52", "1.0.12")["id"], "apple-build-52")

    def test_rejects_other_build_number(self):
        self.assertIsNone(matching_build(self.payload, "53", "1.0.12"))

    def test_rejects_other_marketing_version(self):
        self.assertIsNone(matching_build(self.payload, "52", "1.0.11"))

    def test_no_included_prerelease_record_is_not_a_match(self):
        payload = {"data": self.payload["data"], "included": []}
        self.assertIsNone(matching_build(payload, "52", "1.0.12"))


if __name__ == "__main__":
    unittest.main()
