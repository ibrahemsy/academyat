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
