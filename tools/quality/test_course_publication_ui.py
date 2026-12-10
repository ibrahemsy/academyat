import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "frontend/academiyat_app/lib/features/creator/course_authoring_page.dart"
API = ROOT / "backend/Academiyat.Api/Program.cs"


class CoursePublicationUiTests(unittest.TestCase):
    def test_authoring_studio_exposes_course_publication_action(self):
        source = UI.read_text(encoding="utf-8")
        self.assertIn("Future<void> _publishCourse() async", source)
        self.assertIn("_uri(_base + '/publish')", source)
        self.assertIn("label: const Text('نشر الدورة')", source)
        self.assertIn("تم نشر الدورة بنجاح.", source)

    def test_authoring_operations_have_matching_backend_routes(self):
        ui = UI.read_text(encoding="utf-8")
        api = API.read_text(encoding="utf-8")
        operations = [
            ("/levels/", "app.MapGet(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}\""),
            ("/lessons", "app.MapPost(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons\""),
            ("/lessons/", "app.MapPut(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/lessons/{lessonId}\""),
            ("/assessments", "app.MapPost(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments\""),
            ("/live-sessions", "app.MapPost(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions\""),
            ("/media", "app.MapPost(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/media\""),
            ("/approve", "app.MapPost(\"/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/approve\""),
        ]
        for ui_suffix, api_route in operations:
            with self.subTest(operation=ui_suffix):
                self.assertIn(ui_suffix, ui)
                self.assertIn(api_route, api)

    def test_media_upload_contract_enforces_private_review_gate_and_file_limits(self):
        ui = UI.read_text(encoding="utf-8")
        api = API.read_text(encoding="utf-8")
        self.assertIn("req.fields['kind'] = kind", ui)
        self.assertIn("req.fields['expectedVersion']", ui)
        self.assertIn("http.MultipartFile.fromBytes('file'", ui)
        route = 'app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/media"'
        self.assertIn(route, api)
        start = api.index(route)
        section = api[start:api.index("}).RequireAuthorization()", start)]
        self.assertIn("CanEditContentWithoutPublishingAsync", section)
        self.assertIn('form.Files.GetFile("file")', section)
        self.assertIn("2L * 1024 * 1024 * 1024", section)
        self.assertIn("50L * 1024 * 1024", section)
        self.assertIn("HasValidSignatureAsync", section)

    def test_live_meeting_links_are_restricted_to_google_meet(self):
        ui = UI.read_text(encoding="utf-8")
        api = API.read_text(encoding="utf-8")
        self.assertIn("u.host != 'meet.google.com'", ui)
        route = 'app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions"'
        self.assertIn(route, api)
        start = api.index(route)
        section = api[start:api.index("}).RequireAuthorization()", start)]
        self.assertIn("CanEditContentWithoutPublishingAsync", section)
        self.assertIn('"provider"] = "google_meet"', section)

    def test_assessment_update_route_matches_authoring_method(self):
        ui = UI.read_text(encoding="utf-8")
        api = API.read_text(encoding="utf-8")
        self.assertIn("assessment == null ? 'POST' : 'PUT'", ui)
        self.assertIn('app.MapPut("/api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}"', api)

    def test_instructor_content_edits_are_checked_against_server_review_state(self):
        api = API.read_text(encoding="utf-8")
        self.assertIn("static async Task<bool> CanEditContentWithoutPublishingAsync(", api)
        self.assertIn("var courseJson = await authoring.ReadCourseForEditingAsync(academyId, courseId, cancellationToken);", api)
        self.assertIn('return (status is "draft" or "review")', api)
        self.assertIn('&& visibility == "private"', api)
        self.assertIn('["academy_admin"]', api)

    def test_publication_endpoint_requires_academy_admin(self):
        source = API.read_text(encoding="utf-8")
        route = 'app.MapPost("/api/v1/admin/academies/{academyId}/courses/{courseId}/publish"'
        self.assertIn(route, source)
        start = source.index(route)
        section = source[start:source.index("}).RequireAuthorization();", start)]
        self.assertIn('["academy_admin"]', section)
        self.assertIn("PublishCourseAsync", section)


if __name__ == "__main__":
    unittest.main()
