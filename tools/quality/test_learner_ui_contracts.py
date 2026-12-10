"""Contract checks between the Flutter learner experience and protected API routes."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "frontend/academiyat_app/lib/features/learning/learner_course_page.dart"
MY_COURSES = ROOT / "frontend/academiyat_app/lib/features/learning/my_courses_page.dart"
API = ROOT / "backend/Academiyat.Api/Program.cs"


class LearnerUiContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ui = UI.read_text(encoding="utf-8")
        cls.my_courses = MY_COURSES.read_text(encoding="utf-8")
        cls.api = API.read_text(encoding="utf-8")

    def test_my_courses_list_uses_authenticated_enrollment_collection(self):
        self.assertIn("/api/v1/learning/enrollments", self.my_courses)
        self.assertIn("decoded is! List", self.my_courses)
        self.assertIn('app.MapGet("/api/v1/learning/enrollments"', self.api)
        self.assertIn("ListEnrollmentsAsync(userId.Value, ct)", self.api)

    def test_course_and_level_documents_have_matching_read_routes(self):
        self.assertIn("/api/v1/academies/${widget.academyId}/courses/${widget.courseId}", self.ui)
        self.assertIn("/api/v1/academies/${widget.academyId}/courses/${widget.courseId}/levels/", self.ui)
        self.assertIn('app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}"', self.api)
        self.assertIn('app.MapGet("/api/v1/academies/{academyId}/courses/{courseId}/levels/{levelId}"', self.api)

    def test_progress_read_and_write_routes_match_request_contract(self):
        self.assertIn("/api/v1/learning/enrollments/${widget.enrollmentId}/progress", self.ui)
        self.assertIn("'lastPositionSeconds': savedPosition", self.ui)
        self.assertIn('app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/progress"', self.api)
        self.assertIn('app.MapPut("/api/v1/learning/enrollments/{enrollmentId:guid}/progress"', self.api)
        self.assertIn("SaveLessonProgressAsync(", self.api)

    def test_level_assessment_attempt_history_and_submission_routes_match(self):
        self.assertIn("/levels/$levelId/assessments/", self.ui)
        self.assertIn("decoded['attempts'] is List", self.ui)
        self.assertIn("jsonEncode({'answers': answers})", self.ui)
        self.assertIn('app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts"', self.api)
        self.assertIn('app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts"', self.api)

    def test_certificate_and_live_session_routes_match(self):
        self.assertIn("/certificate", self.ui)
        self.assertIn("/levels/$levelId/live-sessions", self.ui)
        self.assertIn('app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/certificate"', self.api)
        self.assertIn('app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions"', self.api)
        live = self.api[self.api.index('app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions"'):]
        live = live[:live.index("app.MapPost(")]
        self.assertIn("HasActiveEnrollmentAsync(", live)
        certificate = self.api[self.api.index('app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/certificate"'):]
        certificate = certificate[:certificate.index("app.MapGet(")]
        self.assertIn("HasCertificateEnrollmentAsync(", certificate)

    def test_private_media_access_is_authenticated_and_stream_is_user_bound(self):
        self.assertIn("/api/v1/media/${Uri.encodeComponent(assetId)}/access", self.ui)
        self.assertIn("data['streamUrl']", self.ui)
        access = self.api[self.api.index('app.MapGet("/api/v1/media/{assetId:guid}/access"'):]
        stream = self.api[self.api.index('app.MapGet("/api/v1/media/{assetId:guid}/stream"'):]
        access_route = access[:access.index('app.MapGet("/api/v1/media/{assetId:guid}/stream"')]
        self.assertIn("}).RequireAuthorization();", access_route)
        self.assertIn("TryValidateMediaAccessToken(token, assetId, out var userId)", stream)
        self.assertIn("CanAccessMediaAsync(userId,", stream)
        self.assertIn('Headers["Cache-Control"] = "private, no-store"', stream)
        self.assertIn('Headers["X-Content-Type-Options"] = "nosniff"', stream)


if __name__ == "__main__":
    unittest.main()
