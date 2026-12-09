"""Regression checks for creator earnings amount parsing and API contracts."""
from pathlib import Path
import unittest

SOURCE = Path(
    "frontend/academiyat_app/lib/features/creator/creator_earnings_page.dart"
).read_text(encoding="utf-8")
BACKEND = Path("backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")


class CreatorEarningsStructureTests(unittest.TestCase):
    def test_amount_parser_uses_a_valid_decimal_expression(self):
        self.assertIn(
            r"RegExp(r'^\d+(?:\.\d+)?').hasMatch(value)",
            SOURCE,
        )
        self.assertNotIn(
            r"RegExp(r'^\d+(?:\.\d+)?.hasMatch(value)",
            SOURCE,
        )

    def test_payout_api_contract_matches_backend(self):
        self.assertIn("/api/v1/creator/earnings", SOURCE)
        self.assertIn("/api/v1/creator/payout-requests", SOURCE)
        self.assertIn('MapGet("/api/v1/creator/earnings"', BACKEND)
        self.assertIn('MapPost("/api/v1/creator/payout-requests"', BACKEND)
        self.assertIn('MapGet("/api/v1/creator/payout-requests"', BACKEND)


if __name__ == "__main__":
    unittest.main()
