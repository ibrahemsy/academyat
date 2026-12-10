"""Regression checks for creator earnings amount parsing and API contracts."""
from pathlib import Path
import unittest

SOURCE = Path(
    "frontend/academiyat_app/lib/features/creator/creator_earnings_page.dart"
).read_text(encoding="utf-8")
BACKEND = Path("backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")
EARNINGS_BACKEND = Path("backend/Academiyat.Api/MarketplaceCreatorEarningsStore.cs").read_text(encoding="utf-8")


class CreatorEarningsStructureTests(unittest.TestCase):
    def test_amount_parser_rejects_malformed_decimal_and_grouping(self):
        self.assertIn(
            r"RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?$').hasMatch(rawValue)",
            SOURCE,
        )
        self.assertIn("rawValue.replaceAll(',', '')", SOURCE)
        self.assertNotIn(
            r"RegExp(r'^\d+(?:\.\d+)?').hasMatch(value)",
            SOURCE,
        )

    def test_paid_earnings_subtract_creator_refunds(self):
        paid_total = EARNINGS_BACKEND.split("),\n                   (COALESCE(SUM(GREATEST", 1)[-1]
        self.assertIn(
            "SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0),0)) FILTER (WHERE e.status='paid')",
            paid_total,
        )
        self.assertIn(
            "SUM(GREATEST(a.paid_minor - COALESCE(r.creator_refunded_minor,0),0)) FILTER (WHERE e.status <> 'paid')",
            paid_total,
        )

    def test_payout_api_contract_matches_backend(self):
        self.assertIn("/api/v1/creator/earnings", SOURCE)
        self.assertIn("/api/v1/creator/payout-requests", SOURCE)
        self.assertIn('MapGet("/api/v1/creator/earnings"', BACKEND)
        self.assertIn('MapPost("/api/v1/creator/payout-requests"', BACKEND)
        self.assertIn('MapGet("/api/v1/creator/payout-requests"', BACKEND)


if __name__ == "__main__":
    unittest.main()
