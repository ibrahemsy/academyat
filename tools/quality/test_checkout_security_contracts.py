"""Security contract checks for learner checkout and manual-payment workflows."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
API = ROOT / "backend/Academiyat.Api/Program.cs"
APP_MAIN = ROOT / "frontend/academiyat_app/lib/main.dart"
CHECKOUT = ROOT / "backend/Academiyat.Api/MarketplaceCheckoutStore.cs"
MANUAL = ROOT / "backend/Academiyat.Api/MarketplaceManualPaymentStore.cs"
EVIDENCE = ROOT / "backend/Academiyat.Api/MarketplacePaymentEvidenceStore.cs"
MANUAL_MIGRATION = ROOT / "backend/Academiyat.Api/Migrations/20261209_c_manual_payment_resubmission.sql"


def block(source: str, route: str) -> str:
    start = source.index(route)
    end = source.find("\napp.Map", start + len(route))
    return source[start:] if end < 0 else source[start:end]


class CheckoutSecurityContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.api = API.read_text(encoding="utf-8")
        cls.app_main = APP_MAIN.read_text(encoding="utf-8")
        cls.checkout = CHECKOUT.read_text(encoding="utf-8")
        cls.manual = MANUAL.read_text(encoding="utf-8")
        cls.evidence = EVIDENCE.read_text(encoding="utf-8")

    def test_paid_enrollment_fails_closed_without_verified_payment(self):
        route = block(self.api, 'app.MapPost("/api/v1/learning/enrollments"')
        self.assertIn("CourseEnrollmentPolicy.IsExplicitlyFree(course)", route)
        self.assertIn("StatusCodes.Status402PaymentRequired", route)
        self.assertIn("payment_required", route)

    def test_checkout_resolves_price_on_server_and_uses_idempotency(self):
        route = block(self.api, 'app.MapPost("/api/v1/learning/checkout/orders"')
        self.assertIn('HasAcademyRoleAsync(learnerId.Value, request.AcademyId, ["student"]', route)
        self.assertIn("pricing.GetCurrentPriceAsync(", route)
        self.assertIn("price.AmountMinor", route)
        self.assertIn("request.IdempotencyKey", route)
        self.assertNotIn("request.AmountMinor", route)
        self.assertIn("ON CONFLICT (idempotency_key) DO NOTHING", self.checkout)
        self.assertIn("idempotency_key_reused", self.checkout)
        idempotency_guard = self.checkout.index("Idempotent retries must return the original order")
        enrollment_guard = self.checkout.index("SELECT EXISTS (", idempotency_guard)
        duplicate_guard = self.checkout.index("checkout_already_open", enrollment_guard)
        insert_order = self.checkout.index("INSERT INTO marketplace_course_orders", duplicate_guard)
        self.assertLess(idempotency_guard, enrollment_guard)
        self.assertLess(enrollment_guard, duplicate_guard)
        self.assertLess(duplicate_guard, insert_order)
        self.assertIn("await transaction.CommitAsync(cancellationToken)", self.checkout[idempotency_guard:enrollment_guard])

    def test_flutter_checkout_persists_complete_intent_before_network_request(self):
        start = self.app_main.index("Future<void> _startPaidCheckout(String token)")
        end = self.app_main.index("Future<void> _manageCoursePrice", start)
        checkout = self.app_main[start:end]
        intent_read = checkout.index("_tokenStorage.read(key: intentStorageKey)")
        intent_write = checkout.index("_tokenStorage.write(", checkout.index("Persist the complete request intent"))
        request = checkout.index("http.post(", intent_write)
        self.assertLess(intent_read, intent_write)
        self.assertLess(intent_write, request)
        self.assertIn("'currencyCode': checkoutDetails['currencyCode']", checkout)
        self.assertIn("'countryCode': checkoutDetails['countryCode']", checkout)
        self.assertIn("'idempotencyKey': idempotencyKey", checkout)
        self.assertIn("checkoutDetails = {", checkout)
        order_save = checkout.index("_tokenStorage.write(key: pendingOrderKey")
        intent_cleanup = checkout.index("_tokenStorage.delete(key: intentStorageKey)", order_save)
        self.assertLess(request, order_save)
        self.assertLess(order_save, intent_cleanup)

    def test_checkout_blocks_existing_enrollment_and_duplicate_open_orders(self):
        route = block(self.api, 'app.MapPost("/api/v1/learning/checkout/orders"')
        self.assertIn('"already_enrolled"', route)
        self.assertIn('"checkout_already_open"', route)
        self.assertIn('Results.Conflict(new { code = error })', route)
        self.assertIn('pg_advisory_xact_lock(hashtextextended(@lock_key, 0))', self.checkout)
        self.assertIn("status IN ('active','completed')", self.checkout)
        self.assertIn("status = 'payment_review'", self.checkout)
        self.assertIn("status = 'pending_payment'", self.checkout)
        self.assertIn("expires_at > now()", self.checkout)

    def test_payment_evidence_is_private_scoped_and_signature_checked(self):
        route = block(self.api, 'app.MapPost("/api/v1/learning/checkout/orders/{orderId:guid}/evidence"')
        self.assertIn("RequireAuthorization()", route)
        self.assertIn('form.Files.GetFile("file")', route)
        self.assertIn("RequireRateLimiting(\"media-upload\")", route)
        self.assertIn("HasValidSignatureAsync", self.evidence)
        self.assertIn("learner_user_id=@learner", self.evidence)
        self.assertIn("academy_id=@academy", self.evidence)
        self.assertIn("Cache-Control", self.api)

    def test_manual_payment_provider_and_submission_fields_are_bounded(self):
        route = block(self.api, 'app.MapPost("/api/v1/learning/checkout/orders/{orderId:guid}/manual-payment"')
        for provider in ('"sham_cash"', '"in_person"', '"bank_transfer"', '"other_local"'):
            self.assertIn(provider, route)
        self.assertIn("payerReference?.Length > 160", route)
        self.assertIn("evidenceReference?.Length > 500", route)
        self.assertIn("note.Length > 1000", route)
        self.assertIn("payment_reference_or_evidence_required", route)
        submit = self.manual[self.manual.index("SubmitManualPaymentAsync"):self.manual.index("ListPendingManualPaymentsAsync")]
        self.assertIn('const string evidencePrefix = "payment-evidence:"', submit)
        self.assertIn('Guid.TryParseExact(evidenceReference[evidencePrefix.Length..], "D", out var evidenceId)', submit)
        self.assertIn('"evidence_reference_invalid"', submit)
        self.assertIn("WHERE id=@evidence AND order_id=@order", submit)
        self.assertIn('"evidence_reference_invalid" or "evidence_reference_not_found"', route)
        self.assertIn("Results.BadRequest(new { code = error })", route)
        self.assertIn("FOR UPDATE", self.manual)
        self.assertIn("status='payment_review'", self.manual)

    def test_review_is_academy_scoped_and_payment_enrollment_are_atomic(self):
        route = block(self.api, 'app.MapPost("/api/v1/admin/academies/{academyId}/manual-payments/{submissionId:guid}/review"')
        self.assertIn('CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"]', route)
        self.assertIn("ReviewManualPaymentAsync(", route)
        self.assertIn("WHERE s.id=@submission AND o.academy_id=@academy", self.manual)
        self.assertIn("FOR UPDATE OF s, o", self.manual)
        self.assertIn("commission_rule_not_configured", self.manual)
        self.assertIn("UPDATE marketplace_course_orders", self.manual)
        self.assertIn("INSERT INTO course_enrollments", self.manual)
        self.assertIn("manual_payment.approved", self.manual)
        self.assertIn("await transaction.CommitAsync(cancellationToken)", self.manual)

    def test_manual_payment_rejection_allows_safe_resubmission(self):
        migration = MANUAL_MIGRATION.read_text(encoding="utf-8")
        self.assertIn("DROP CONSTRAINT IF EXISTS marketplace_manual_payment_submissions_order_id_key", migration)
        self.assertIn("ON marketplace_manual_payment_submissions(order_id)", migration)
        self.assertIn("WHERE status = 'pending_review'", migration)
        self.assertIn("ix_manual_payment_order_history", migration)
        submit = self.manual[self.manual.index("SubmitManualPaymentAsync"):self.manual.index("ListPendingManualPaymentsAsync")]
        self.assertIn("FOR UPDATE", submit)
        self.assertIn("status='payment_review'", submit)
        review = self.manual[self.manual.index("ReviewManualPaymentAsync"):]
        self.assertIn("approve ? \"approved\" : \"rejected\"", review)
        self.assertIn("SET status='pending_payment'", review)
        self.assertIn("WHERE id=@order AND status='payment_review'", review)

    def test_manual_payment_evidence_download_requires_academy_admin(self):
        route = block(self.api, 'app.MapGet("/api/v1/admin/academies/{academyId}/manual-payments/evidence/{evidenceId:guid}"')
        self.assertIn('CanManageAcademyAsync(principal, identity, academyId, ["academy_admin"]', route)
        self.assertIn("GetPendingPaymentEvidenceAsync", route)
        self.assertIn("Cache-Control", route)
        self.assertIn("X-Content-Type-Options", route)


if __name__ == "__main__":
    unittest.main()
