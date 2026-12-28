import tempfile
import unittest
from pathlib import Path

from validate_curriculum import (
    safe_path, validate_academy_ids, validate_assessments, validate_live_sessions,
    validate_course_learning_profile,
)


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


    def test_assessment_accepts_boolean_required_flags(self):
        for required in (True, False):
            with self.subTest(required=required):
                validate_assessments([{
                    "id": "quiz-1",
                    "questions": [{"id": "question-1", "required": required, "options": []}],
                }], "test course")

    def test_assessment_rejects_non_boolean_required_flags(self):
        for required in ("false", 0, None, []):
            with self.subTest(required=required):
                with self.assertRaisesRegex(ValueError, "required flag must be a boolean"):
                    validate_assessments([{
                        "id": "quiz-1",
                        "questions": [{"id": "question-1", "required": required, "options": []}],
                    }], "test course")

    def test_legacy_assessment_without_required_flag_remains_valid(self):
        validate_assessments([{
            "id": "quiz-1",
            "questions": [{"id": "question-1", "options": []}],
        }], "legacy course")

    def test_language_course_accepts_any_target_locale(self):
        validate_course_learning_profile({
            "contentDomain": "language_learning",
            "learningProfile": {
                "kind": "language",
                "instructionLocales": ["ar", "en"],
                "targetLocales": ["tr"],
                "bridgeLocales": ["en"],
                "terminologyLocales": ["tr", "en"],
            },
        }, "turkish-a1")


    def test_course_profile_accepts_visible_language_order_and_bridge_setting(self):
        validate_course_learning_profile({
            "learningProfile": {
                "kind": "language",
                "instructionLocales": ["ar"],
                "targetLocales": ["tr"],
                "bridgeLocales": ["en"],
                "visibleLanguages": ["ar", "tr", "en"],
                "showBridgeLanguage": True,
            },
        }, "turkish-course-visible-locales")

    def test_course_profile_rejects_duplicate_visible_languages(self):
        with self.assertRaisesRegex(ValueError, "learningProfile.visibleLanguages contains duplicates"):
            validate_course_learning_profile({
                "learningProfile": {
                    "kind": "language",
                    "instructionLocales": ["ar"],
                    "targetLocales": ["tr"],
                    "visibleLanguages": ["ar", "tr", "tr"],
                },
            }, "duplicate-visible-locales")

    def test_course_profile_rejects_case_insensitive_duplicate_visible_languages(self):
        with self.assertRaisesRegex(ValueError, "learningProfile.visibleLanguages contains duplicates"):
            validate_course_learning_profile({
                "learningProfile": {
                    "kind": "language",
                    "instructionLocales": ["pt-BR"],
                    "targetLocales": ["PT-br"],
                    "visibleLanguages": ["pt-BR", "PT-br"],
                },
            }, "case-insensitive-duplicate-visible-locales")

    def test_course_profile_rejects_case_insensitive_duplicate_instruction_locales(self):
        with self.assertRaisesRegex(ValueError, "learningProfile.instructionLocales contains duplicates"):
            validate_course_learning_profile({
                "learningProfile": {
                    "kind": "language",
                    "instructionLocales": ["pt-BR", "PT-br"],
                    "targetLocales": ["tr"],
                },
            }, "case-insensitive-duplicate-instruction-locales")

    def test_course_profile_requires_boolean_bridge_language_setting(self):
        for invalid in ("false", 0, None, []):
            with self.subTest(invalid=invalid):
                with self.assertRaisesRegex(ValueError, "showBridgeLanguage must be a boolean"):
                    validate_course_learning_profile({
                        "learningProfile": {
                            "kind": "language",
                            "instructionLocales": ["ar"],
                            "targetLocales": ["tr"],
                            "showBridgeLanguage": invalid,
                        },
                    }, "invalid-bridge-setting")


    def test_course_profile_accepts_extended_bcp47_locale_tags(self):
        validate_course_learning_profile({
            "learningProfile": {
                "kind": "language",
                "instructionLocales": ["ar-SA"],
                "targetLocales": ["pt-BR"],
                "bridgeLocales": ["zh-Hans-CN"],
                "visibleLanguages": ["ar-SA", "pt-BR", "zh-Hans-CN"],
                "showBridgeLanguage": True,
            },
        }, "extended-bcp47-course")

    def test_course_profile_rejects_malformed_bcp47_locale_tags(self):
        for locale in ("pt-", "en--US", "abcdefghi", "en-US-"):
            with self.subTest(locale=locale):
                with self.assertRaisesRegex(ValueError, "contains an invalid locale"):
                    validate_course_learning_profile({
                        "learningProfile": {
                            "kind": "language",
                            "instructionLocales": ["ar"],
                            "targetLocales": [locale],
                        },
                    }, "invalid-bcp47-course")

    def test_language_course_requires_target_locale(self):
        with self.assertRaisesRegex(ValueError, "requires at least one targetLocale"):
            validate_course_learning_profile({
                "learningProfile": {
                    "kind": "language",
                    "instructionLocales": ["ar"],
                    "targetLocales": [],
                },
            }, "language-without-target")

    def test_excel_course_does_not_require_a_target_language(self):
        validate_course_learning_profile({
            "contentDomain": "office_productivity",
            "learningProfile": {
                "kind": "office_skill",
                "instructionLocales": ["ar"],
                "targetLocales": [],
                "terminologyLocales": ["en"],
            },
        }, "excel-foundations")

    def test_course_profile_rejects_invalid_locale_lists(self):
        with self.assertRaisesRegex(ValueError, "contains an invalid locale"):
            validate_course_learning_profile({
                "learningProfile": {
                    "kind": "software_training",
                    "instructionLocales": ["english language"],
                },
            }, "excel-invalid")

    def test_legacy_course_without_learning_profile_remains_valid(self):
        validate_course_learning_profile({"language": "ar"}, "legacy-course")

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
