"""Regression contract for masking sensitive creator payout destination input."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PAGE = ROOT / "frontend/academiyat_app/lib/features/creator/creator_earnings_page.dart"


class CreatorPayoutDestinationUiTests(unittest.TestCase):
    def test_destination_reference_is_not_shown_as_plain_text(self):
        source = PAGE.read_text(encoding="utf-8")
        start = source.index("controller: destination")
        end = source.index("\n                  ),", start)
        field = source[start:end]
        self.assertIn("obscureText: true", field)
        self.assertIn("enableSuggestions: false", field)
        self.assertIn("autocorrect: false", field)


if __name__ == "__main__":
    unittest.main()
