import unittest
from pathlib import Path

from import_legacy_curriculum import ROOT, convert_assessment, convert_course, localized
from validate_curriculum import validate_assessments, validate_live_sessions


class CurriculumConversionTests(unittest.TestCase):
    def test_assessment_answer_keys_must_reference_existing_options(self):
        assessment = [{
            "id": "quiz-1",
            "questions": [{
                "id": "question-1",
                "options": [{"id": "option-1"}, {"id": "option-2"}],
                "correctOptionIds": ["option-3"],
            }],
        }]
        with self.assertRaisesRegex(ValueError, "unknown correct option"):
            validate_assessments(assessment, "test course")

    def test_assessment_question_and_option_ids_must_be_unique(self):
        assessment = [{
            "id": "quiz-1",
            "questions": [{
                "id": "question-1",
                "options": [{"id": "option-1"}, {"id": "option-1"}],
            }],
        }]
        with self.assertRaisesRegex(ValueError, "duplicate option ID"):
            validate_assessments(assessment, "test course")

    def test_live_sessions_require_https_google_meet_and_valid_time_range(self):
        session = [{
            "id": "meet-session-1",
            "provider": "google_meet",
            "title": {"ar": "جلسة", "en": "Session"},
            "startsAt": "2026-12-06T10:00:00Z",
            "endsAt": "2026-12-06T11:00:00Z",
            "meetingUrl": "https://meet.google.com/abc-defg-hij",
            "status": "scheduled",
        }]
        validate_live_sessions(session, "test level")
        session[0]["meetingUrl"] = "https://example.com/meeting"
        with self.assertRaisesRegex(ValueError, "invalid Google Meet URL"):
            validate_live_sessions(session, "test level")

    def test_localized_text_is_preserved_for_both_languages(self):
        self.assertEqual(localized({"ar": "مرحبا", "en": "Hello"}), {"ar": "مرحبا", "en": "Hello"})

    def test_import_catalog_merge_preserves_legacy_programming_courses(self):
        from import_legacy_curriculum import merge_programming_catalog

        existing = [
            {"id": "legacy-design", "academyId": "programming", "status": "published"},
            {"id": "python", "academyId": "programming", "status": "published"},
            {"id": "language-course", "academyId": "languages"},
        ]
        imported = [
            {"id": "python", "academyId": "programming", "status": "draft"},
            {"id": "windows", "academyId": "programming", "status": "draft"},
        ]

        merged = merge_programming_catalog(existing, imported)
        self.assertIn("legacy-design", [item["id"] for item in merged])
        self.assertIn("language-course", [item["id"] for item in merged])
        self.assertEqual(
            next(item for item in merged if item["id"] == "python")["status"],
            "published",
        )
        self.assertIn("windows", [item["id"] for item in merged])

    def test_short_answer_key_is_preserved_for_server_grading(self):
        assessment = convert_assessment({
            "id": "short-answer",
            "title": {"ar": "إجابة قصيرة", "en": "Short answer"},
            "questions": [{
                "id": "q1",
                "prompt": {"ar": "كم يساوي 6×7؟", "en": "What is 6×7?"},
                "options": [],
                "correctAnswer": "42",
            }],
        })
        self.assertEqual(assessment["questions"][0]["type"], "short_answer")
        self.assertEqual(assessment["questions"][0]["correctTextAnswers"], ["42"])

    def test_course_is_split_into_level_documents(self):
        source = {
            "id": "sample-course",
            "title": {"ar": "دورة تجريبية", "en": "Sample course"},
            "description": {"ar": "وصف", "en": "Description"},
            "assessments": [{
                "id": "sample-level-exam",
                "title": {"ar": "اختبار المستوى", "en": "Level exam"},
                "passPercent": 75,
                "questions": [{
                    "id": "exam-question",
                    "prompt": {"ar": "سؤال", "en": "Question"},
                    "options": {"ar": ["نعم", "لا"], "en": ["Yes", "No"]},
                    "correctIndex": 1,
                }],
            }],
            "levels": [{
                "id": "sample-level",
                "requiredExamId": "sample-level-exam",
                "title": {"ar": "المستوى الأول", "en": "Level one"},
                "lessons": [{
                    "id": "sample-lesson",
                    "title": {"ar": "الدرس الأول", "en": "Lesson one"},
                    "content": {"ar": "محتوى", "en": "Content"},
                    "codeExamples": ["print('hello')"],
                    "assessment": {
                        "id": "sample-quiz",
                        "title": {"ar": "اختبار", "en": "Quiz"},
                        "questions": [{
                            "id": "question-1",
                            "prompt": {"ar": "اختر", "en": "Choose"},
                            "options": {"ar": ["صحيح", "خطأ"], "en": ["True", "False"]},
                            "correctIndex": 0,
                            "explanation": {"ar": "شرح", "en": "Explanation"},
                        }],
                    },
                }],
            }],
        }
        source_path = ROOT / "content/catalog/imported/develop-unified-curriculum/sample-course.json"
        course, levels = convert_course(source, source_path)

        self.assertEqual(course["id"], "sample-course")
        self.assertEqual(course["levelRefs"][0]["path"], "levels/sample-level.json")
        self.assertEqual(len(levels), 1)
        lesson = levels[0]["units"][0]["lessons"][0]
        self.assertEqual(lesson["assessmentRefs"], ["sample-quiz"])
        self.assertEqual(lesson["content"]["blocks"][1]["type"], "code")
        lesson_assessment = next(item for item in levels[0]["assessments"] if item["id"] == "sample-quiz")
        question = lesson_assessment["questions"][0]
        self.assertEqual(question["correctOptionIds"], ["option-1"])
        self.assertEqual(question["options"][0]["text"]["en"], "True")
        level_exam = next(item for item in levels[0]["assessments"] if item["id"] == "sample-level-exam")
        self.assertEqual(level_exam["scope"], "level")
        self.assertEqual(level_exam["levelId"], "sample-level")
        self.assertEqual(level_exam["questions"][0]["correctOptionIds"], ["option-2"])
        self.assertEqual(course["assessments"], [])
        self.assertEqual(course["status"], "draft")
        self.assertEqual(course["provenance"]["reviewStatus"], "needs_review")


if __name__ == "__main__":
    unittest.main()
