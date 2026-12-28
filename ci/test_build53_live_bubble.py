import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOME_VIEW = ROOT / "ios-novameet/NovaMeet/Home/HomeView.swift"
TESTS = ROOT / "ios-novameet/NovaMeetTests/NovaMeetTests.swift"


class Build53LiveBubbleContractTests(unittest.TestCase):
    def test_dedicated_live_bubble_is_visible_and_routes_to_live_hub(self):
        source = HOME_VIEW.read_text()
        start = source.index("private var liveBubble: some View")
        end = source.index("private var myGroup:", start)
        bubble = source[start:end]
        self.assertIn("NavigationLink(value: Route.live)", bubble)
        self.assertIn("Text(LiveBubbleCopy.title)", bubble)
        self.assertIn('static let title = "LIVE"', source)
        self.assertIn('Text("Directs")', bubble)
        self.assertIn(".accessibilityLabel(LiveBubbleCopy.accessibilityLabel", bubble)
        stories_start = source.index("private var storiesRow:")
        stories_end = source.index("// MARK: Passeport", stories_start)
        self.assertIn("liveBubble", source[stories_start:stories_end])

    def test_user_and_story_live_badges_still_use_server_live_status(self):
        source = HOME_VIEW.read_text()
        self.assertIn("API.runningLives().filter(\\.isLive)", source)
        self.assertIn("LiveStoryBadgePolicy.live(for: group.userId, in: runningLives)", source)
        self.assertIn('Text("LIVE")', source)

    def test_swift_test_covers_live_bubble_copy_and_accessibility(self):
        tests = TESTS.read_text()
        self.assertIn("bulleLiveResteVisibleEtAnnonceLesDiffusionsReelles", tests)
        self.assertIn('LiveBubbleCopy.title == "LIVE"', tests)
        self.assertIn("accessibilityLabel(liveCount: 2)", tests)


if __name__ == "__main__":
    unittest.main()
