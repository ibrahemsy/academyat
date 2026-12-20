import tempfile
import unittest
from pathlib import Path

from validate_curriculum import (
    safe_path, validate_academy_ids, validate_assessments, validate_course_pricing,
    validate_live_sessions,
)


class CurriculumValidatorTests(unittest.TestCase):

    def test_published_course_requires_explicit_pricing(self):
        with self.assertRaisesRegex(ValueError, "published but has no explicit pricing"):
            validate_course_pricing({"status": "published"}, "course-1")

    def test_draft_course_may_omit_pricing(self):
        validate_course_pricing({"status": "draft"}, "course-1")

    def test_explicit_free_course_requires_zero_amount(self):
        validate_course_pricing({
            "status": "published",
            "pricing": {"currencyCode": "SYP", "amountMinor": 0, "isFree": True},
        }, "course-1")

    def test_paid_course_requires_positive_integer_amount(self):
        validate_course_pricing({
            "status": "published",
            "pricing": {"currencyCode": "USD", "amountMinor": 2500, "isFree": False},
        }, "course-1")

    def test_free_course_rejects_positive_amount(self):
        with self.assertRaisesRegex(ValueError, "free pricing requires"):
            validate_course_pricing({
                "status": "published",
                "pricing": {"currencyCode": "USD", "amountMinor": 100, "isFree": True},
            }, "course-1")

    def test_paid_course_rejects_zero_amount(self):
        with self.assertRaisesRegex(ValueError, "paid pricing requires"):
            validate_course_pricing({
                "status": "published",
                "pricing": {"currencyCode": "USD", "amountMinor": 0, "isFree": False},
            }, "course-1")

    def test_pricing_rejects_invalid_currency_and_boolean_amount(self):
        cases = [
            {"currencyCode": "usd", "amountMinor": 100, "isFree": False},
            {"currencyCode": "USD", "amountMinor": True, "isFree": False},
        ]
        for pricing in cases:
            with self.subTest(pricing=pricing):
                with self.assertRaises(ValueError):
                    validate_course_pricing({"status": "draft", "pricing": pricing}, "course-1")

    def test_paid_course_rejects_full_discount_without_free_flag(self):
        with self.assertRaisesRegex(ValueError, "discountMinor must be less"):
            validate_course_pricing({
                "status": "published",
                "pricing": {
                    "currencyCode": "USD", "amountMinor": 100,
                    "discountMinor": 100, "isFree": False,
                },
            }, "course-1")

    def test_pricing_rejects_discount_above_list_amount(self):
        with self.assertRaisesRegex(ValueError, "cannot exceed"):
            validate_course_pricing({
                "status": "published",
                "pricing": {
                    "currencyCode": "USD", "amountMinor": 100,
                    "discountMinor": 101, "isFree": False,
                },
            }, "course-1")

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

    def test_academy_ids_reject_missing_or_non_string_ids(self):
        for entry in ({}, {"id": None}, {"id": 123}, {"id": " with-space"}):
            with self.subTest(entry=entry):
                with self.assertRaisesRegex(ValueError, "Invalid academy ID"):
                    validate_academy_ids([entry])

    def test_academy_ids_allow_empty_catalogue(self):
        self.assertEqual(validate_academy_ids([]), set())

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

    def test_safe_path_rejects_symlink_escape(self):
        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            root = base / "content"
            outside = base / "outside.json"
            root.mkdir()
            outside.touch()
            link = root / "linked.json"
            try:
                link.symlink_to(outside)
            except (OSError, NotImplementedError):
                self.skipTest("Symbolic links are unavailable on this platform")
            with self.assertRaisesRegex(ValueError, "escapes content root"):
                safe_path(root, "linked.json")

    def test_academy_ids_reject_non_object_entries(self):
        with self.assertRaisesRegex(ValueError, "entries must be objects"):
            validate_academy_ids(["languages"])

    def test_academy_ids_reject_non_array_input(self):
        with self.assertRaisesRegex(ValueError, "must be an array"):
            validate_academy_ids({"id": "languages"})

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
