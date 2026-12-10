import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
API = (ROOT / "backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")
UI_ROOT = ROOT / "frontend/academiyat_app/lib/features"


class CreatorAdminRouteContractTests(unittest.TestCase):
    def test_payout_admin_routes_and_response_envelope_match_flutter(self):
        ui = (UI_ROOT / "creator/creator_payout_admin_page.dart").read_text(encoding="utf-8")
        self.assertIn("/api/v1/admin/creator-payouts", ui)
        self.assertIn("decoded['payouts']", ui)
        self.assertIn("/api/v1/admin/creator-payouts/{requestId:guid}/review", API)
        self.assertIn("return Results.Ok(new { payouts = await earnings.GetPendingPayoutsAsync(ct) });", API)
        self.assertIn('}).RequireAuthorization("SuperAdmin");', API)

    def test_payout_destination_is_only_exposed_to_superadmin_route(self):
        store = (ROOT / "backend/Academiyat.Api/MarketplaceCreatorEarningsStore.cs").read_text(encoding="utf-8")
        creator_start = store.index("GetCreatorPayoutRequestsAsync(")
        admin_start = store.index("GetPendingPayoutsAsync(", creator_start)
        creator_query = store[creator_start:admin_start]
        self.assertNotIn("destination_reference", creator_query)
        admin_start = API.index('app.MapGet("/api/v1/admin/creator-payouts"')
        admin_end = API.index('app.MapPost("/api/v1/admin/creator-payouts/{requestId:guid}/review"', admin_start)
        admin_route = API[admin_start:admin_end]
        self.assertIn("GetPendingPayoutsAsync", admin_route)
        self.assertIn('}).RequireAuthorization("SuperAdmin");', admin_route)

    def test_payout_destination_requires_audited_explicit_reveal(self):
        store = (ROOT / "backend/Academiyat.Api/MarketplaceCreatorEarningsStore.cs").read_text(encoding="utf-8")
        ui = (UI_ROOT / "creator/creator_payout_admin_page.dart").read_text(encoding="utf-8")
        list_start = store.index("GetPendingPayoutsAsync(")
        reveal_start = store.index("RevealPayoutDestinationAsync(", list_start)
        listing = store[list_start:reveal_start]
        reveal = store[reveal_start:store.index("ReviewPayoutAsync(", reveal_start)]
        self.assertNotIn("p.destination_reference,\\n", listing)
        self.assertIn("AS destination_reference_available", listing)
        self.assertIn("creator.payout.destination_revealed", reveal)
        self.assertIn("await transaction.CommitAsync", reveal)
        self.assertIn("/reveal-destination", API)
        self.assertIn("RequireAuthorization(\"SuperAdmin\")", API)
        self.assertIn('context.Response.Headers["Cache-Control"] = "private, no-store"', API)
        self.assertIn('options.AddPolicy("sensitive-data"', API)
        self.assertIn('.RequireRateLimiting("sensitive-data")', API)
        self.assertIn("_revealDestination(id)", ui)
        self.assertIn("وجهة الاستلام: مخفية لحماية البيانات", ui)
        self.assertIn("destinationReferenceAvailable = reader.GetBoolean(8)", store)
        self.assertIn("item['destinationReferenceAvailable'] == true", ui)

    def test_creator_workspace_review_route_and_envelope_match_flutter(self):
        ui = (UI_ROOT / "admin/creator_workspace_review_page.dart").read_text(encoding="utf-8")
        self.assertIn("/api/v1/admin/creator-workspaces", ui)
        self.assertIn("decoded['workspaces']", ui)
        self.assertIn("app.MapGet(\"/api/v1/admin/creator-workspaces\"", API)
        self.assertIn("return Results.Ok(new { workspaces = await workspaces.ListPendingAsync(ct) });", API)
        self.assertIn("/api/v1/admin/creator-workspaces/{workspaceId:guid}/review", API)

    def test_commission_rules_routes_and_response_envelope_match_flutter(self):
        ui = (UI_ROOT / "admin/commission_rules_page.dart").read_text(encoding="utf-8")
        self.assertIn("/api/v1/admin/commission-rules", ui)
        self.assertIn("decoded['rules']", ui)
        self.assertIn("return Results.Ok(new { rules = await rules.ListAsync(ct) });", API)
        self.assertIn('app.MapPost("/api/v1/admin/commission-rules"', API)
        self.assertIn('app.MapDelete("/api/v1/admin/commission-rules/{ruleId:guid}"', API)

    def test_marketplace_refund_routes_and_response_envelope_match_flutter(self):
        ui = (UI_ROOT / "admin/marketplace_refund_admin_page.dart").read_text(encoding="utf-8")
        self.assertIn("/api/v1/admin/marketplace/payments", ui)
        self.assertIn("decoded['payments']", ui)
        self.assertIn("return Results.Ok(new { payments = await refunds.ListRecentPaymentsAsync(ct) });", API)
        self.assertIn('app.MapPost("/api/v1/admin/marketplace/payments/{paymentId:guid}/refunds"', API)
        self.assertIn('}).RequireAuthorization("SuperAdmin");', API)


if __name__ == "__main__":
    unittest.main()
