import tempfile
import unittest
from pathlib import Path

from validate_curriculum import (\n    safe_path, validate_academy_ids, validate_assessments, validate_live_sessions,\n)


class CurriculumValidatorTests(unittest.TestCase):

    def test_academy_ids_must_be_safe(self):
        with self.assertRaisesRegex(ValueError, "Invalid academy ID"):
            validate_academy_ids([{"id": "../outside"}])

    def test_academy_ids_must_be_unique(self):
        with self.assertRaisesRegex(ValueError, "Duplicate academy ID"):
            validate_academy_ids([{"id": "languages"}, {"id": "languages"}])

    def test_academy_ids_accept_valid_identifiers(self):
        self.assertEqual(
            validate_academy_ids([{"id": "languages"}, {"id": "programming_101"}]),
            {"languages", "programming_101"},
        )

    def test_safe_path_rejects_parent_traversal(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "content"
            root.mkdir()
            with self.assertRaisesRegex(ValueError, "escapes content root"):
                safe_path(root, "../outside.json")

    def test_safe_path_accepts_nested_content_file(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "content"
            nested = root / "courses" / "course.json"
            nested.parent.mkdir(parents=True)
            nested.touch()
            self.assertEqual(safe_path(root, "courses/course.json"), nested.resolve())

    def test_assessment_rejects_duplicate_question_ids(self):
        assessment = [{
            "id": "quiz-1",
            "questions": [
                {"id": "question-1", "options": []},
                {"id": "question-1", "options": []},
            ],
        }]
        with self.assertRaisesRegex(ValueError, "duplicate question ID"):
            validate_assessments(assessment, "test course")

    def test_live_session_rejects_end_before_start(self):
        sessions = [{
            "id": "meet-session-1",
            "provider": "google_meet",
            "title": {"en": "Session"},
            "startsAt": "2026-12-06T11:00:00Z",
            "endsAt": "2026-12-06T10:00:00Z",
            "meetingUrl": "https://meet.google.com/abc-defg-hij",
            "status": "scheduled",
        }]
        with self.assertRaisesRegex(ValueError, "invalid time range"):
            validate_live_sessions(sessions, "test level")


if __name__ == "__main__":
    unittest.main()
