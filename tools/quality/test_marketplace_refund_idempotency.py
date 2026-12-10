"""Regression checks for marketplace refund idempotency and retry safety."""
from pathlib import Path
import unittest

STORE = Path("backend/Academiyat.Api/MarketplaceRefundStore.cs").read_text(encoding="utf-8")
API = Path("backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")
UI = Path(
    "frontend/academiyat_app/lib/features/admin/marketplace_refund_admin_page.dart"
).read_text(encoding="utf-8")


class MarketplaceRefundIdempotencyTests(unittest.TestCase):
    def test_store_replays_existing_refund_for_same_idempotency_key(self):
        self.assertIn("WHERE r.idempotency_key=@key", STORE)
        self.assertIn("existingPaymentId != paymentId || existingAmount != amountMinor", STORE)
        self.assertIn('return (null, "refund_idempotency_key_reused")', STORE)
        self.assertIn("new MarketplaceRefundResult(existingRefundId, paymentId, existingAmount", STORE)

    def test_concurrent_retry_is_rechecked_after_payment_row_lock(self):
        payment_lock = STORE.index("WHERE p.id=@id FOR UPDATE OF p;")
        retry_lookup = STORE.index("var concurrentRetry = new NpgsqlCommand")
        self.assertLess(payment_lock, retry_lookup)
        self.assertIn("existingPaymentId != paymentId || existingAmount != amountMinor", STORE[retry_lookup:])
        self.assertIn("new MarketplaceRefundResult(existingRefundId, paymentId, existingAmount", STORE[retry_lookup:])

    def test_api_maps_key_reuse_to_conflict(self):
        self.assertIn('"refund_idempotency_key_reused"', API)

    def test_flutter_retry_key_is_stable_for_same_refund_request(self):
        self.assertIn(
            "final idempotencyKey = 'refund-$paymentId-${amount.text.trim()}-${reference.text.trim()}';",
            UI,
        )
        self.assertIn("maxLength: 40", UI)
        self.assertNotIn("DateTime.now().microsecondsSinceEpoch", UI)


if __name__ == "__main__":
    unittest.main()
