"""Regression checks that creator payout mutations and audit events commit atomically."""
from pathlib import Path
import unittest

STORE = Path("backend/Academiyat.Api/MarketplaceCreatorEarningsStore.cs").read_text(encoding="utf-8")
API = Path("backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")


class CreatorPayoutAuditAtomicityTests(unittest.TestCase):
    def test_payout_request_audit_is_inside_the_reservation_transaction(self):
        method_start = STORE.index("RequestPayoutAsync(")
        method_end = STORE.index("GetCreatorPayoutRequestsAsync(", method_start)
        method = STORE[method_start:method_end]
        audit = method.index("'creator.payout.requested'")
        commit = method.index("await transaction.CommitAsync")
        self.assertLess(audit, commit)
        self.assertIn("NpgsqlTypes.NpgsqlDbType.Jsonb", method[audit:commit])

    def test_payout_review_audit_is_inside_the_status_transaction(self):
        method_start = STORE.index("ReviewPayoutAsync(")
        method_end = STORE.index("DisposeAsync(", method_start)
        method = STORE[method_start:method_end]
        audit = method.index('"creator.payout." + nextStatus')
        commit = method.index("await transaction.CommitAsync")
        self.assertLess(audit, commit)
        self.assertIn("NpgsqlTypes.NpgsqlDbType.Jsonb", method[audit:commit])

    def test_api_does_not_write_payout_audit_after_store_commit(self):
        request_start = API.index('app.MapPost("/api/v1/creator/payout-requests"')
        review_start = API.index('app.MapPost("/api/v1/admin/creator-payouts/{requestId:guid}/review"')
        creator_get_start = API.index('app.MapGet("/api/v1/creator/payout-requests"')
        request_endpoint = API[request_start:creator_get_start]
        review_endpoint = API[review_start:]
        self.assertNotIn("RecordAuditEventAsync", request_endpoint)
        self.assertNotIn("RecordAuditEventAsync", review_endpoint)


if __name__ == "__main__":
    unittest.main()
