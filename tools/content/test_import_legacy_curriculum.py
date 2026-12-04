import unittest
from pathlib import Path

from import_legacy_curriculum import ROOT, convert_course, localized


class CurriculumConversionTests(unittest.TestCase):
    def test_localized_text_is_preserved_for_both_languages(self):
        self.assertEqual(localized({"ar": "مرحبا", "en": "Hello"}), {"ar": "مرحبا", "en": "Hello"})

    def test_course_is_split_into_level_documents(self):
        source = {
            "id": "sample-course",
            "title": {"ar": "دورة تجريبية", "en": "Sample course"},
            "description": {"ar": "وصف", "en": "Description"},
            "levels": [{
                "id": "sample-level",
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
        question = levels[0]["assessments"][0]["questions"][0]
        self.assertEqual(question["correctOptionIds"], ["option-1"])
        self.assertEqual(question["options"][0]["text"]["en"], "True")
        self.assertEqual(course["status"], "draft")
        self.assertEqual(course["provenance"]["reviewStatus"], "needs_review")


if __name__ == "__main__":
    unittest.main()
