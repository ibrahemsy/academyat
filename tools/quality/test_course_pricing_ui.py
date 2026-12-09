"""Contract checks for the academy course-pricing editor and protected API."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "frontend/academiyat_app/lib/features/admin/course_pricing_page.dart"
API = ROOT / "backend/Academiyat.Api/Program.cs"


class CoursePricingUiContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ui = UI.read_text(encoding="utf-8")
        cls.api = API.read_text(encoding="utf-8")

    def test_pricing_screen_uses_server_price_endpoints(self):
        self.assertIn("/api/v1/admin/academies/", self.ui)
        self.assertIn("/courses/", self.ui)
        self.assertIn("/price", self.ui)
        self.assertIn("http.get(", self.ui)
        self.assertIn("http.put(", self.ui)
        self.assertIn("'amountMinor': amountMinor", self.ui)

    def test_pricing_screen_does_not_accept_client_checkout_totals(self):
        self.assertIn("'currencyCode': _currency.text.trim().toUpperCase()", self.ui)
        self.assertIn("'countryCode':", self.ui)
        self.assertIn("'reason': _reason.text.trim()", self.ui)
        self.assertNotIn("'totalAmount':", self.ui)
        self.assertNotIn("'checkoutTotal':", self.ui)

    def test_backend_price_routes_require_academy_admin_and_validate_amount(self):
        get_route = self.api[self.api.index('app.MapGet("/api/v1/admin/academies/{academyId}/courses/{courseId}/price?currency={currency}"'):]
        self.assertIn('app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/price"', self.api)
        self.assertIn('CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"]', get_route)
        self.assertIn("request.AmountMinor <= 0", get_route)
        self.assertIn("pricing.SetCurrentPriceAsync(", get_route)


if __name__ == "__main__":
    unittest.main()
