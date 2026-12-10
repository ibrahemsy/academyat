"""Regression guards for learner API authorization order."""
from pathlib import Path
import unittest

SOURCE = Path("backend/Academiyat.Api/Program.cs").read_text(encoding="utf-8")


def route_block(route: str, next_route: str) -> str:
    start = SOURCE.index(route)
    end = SOURCE.index(next_route, start)
    return SOURCE[start:end]


class LearnerRouteAuthorizationTests(unittest.TestCase):
    def assert_order(self, block: str, *needles: str) -> None:
        positions = [block.index(needle) for needle in needles]
        self.assertEqual(positions, sorted(positions), "authorization checks must precede content access")

    def test_progress_read_checks_database_and_enrollment_before_content(self):
        block = route_block(
            'app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/progress"',
            'app.MapPut("/api/v1/learning/enrollments/{enrollmentId:guid}/progress"',
        )
        self.assert_order(
            block,
            "if (!identity.IsAvailable)",
            "HasActiveEnrollmentAsync(",
            "content.ReadLevelAsync(",
        )

    def test_progress_write_checks_database_and_enrollment_before_content(self):
        block = route_block(
            'app.MapPut("/api/v1/learning/enrollments/{enrollmentId:guid}/progress"',
            'app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/',
        )
        self.assert_order(
            block,
            "if (!identity.IsAvailable)",
            "HasActiveEnrollmentAsync(",
            "content.ReadLevelAsync(",
            "SaveLessonProgressAsync(",
        )

    def test_assessment_history_routes_check_database_and_enrollment_first(self):
        course_block = route_block(
            'app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/',
            'app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/',
        )
        level_block = route_block(
            'app.MapGet("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts",
            'app.MapPost("/api/v1/learning/enrollments/{enrollmentId:guid}/academies/{academyId}/courses/{courseId}/assessments/',
        )
        for block in (course_block, level_block):
            self.assert_order(
                block,
                "if (!identity.IsAvailable)",
                "HasActiveEnrollmentAsync(",
                "content.ReadCourseAsync(",
            )


if __name__ == "__main__":
    unittest.main()
