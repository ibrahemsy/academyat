import tempfile
import unittest
from pathlib import Path

from import_curriculum import normalize_course, normalize_question


class CurriculumImportTests(unittest.TestCase):
    def test_invalid_answer_index_is_flagged(self):
        result = normalize_question(
            {"id": "q1", "options": ["a", "b"], "correctIndex": 4},
            "sample",
            "lesson1",
        )
        self.assertIn("invalid_correct_index", result["reviewIssues"])

    def test_course_keeps_bilingual_content_and_draft_status(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "sample.json"
            source.write_text(
                '{"id":"sample","name":"Sample","nameAr":"عينة",'
                '"levels":[{"id":"l1","name":"Beginner","nameAr":"مبتدئ",'
                '"lessons":[{"id":"lesson1","title":"Hello","titleAr":"مرحبا",'
                '"content":"Hello world, this is a lesson.",'
                '"contentAr":"هذا درس تجريبي طويل بما يكفي."}]}]}',
                encoding="utf-8",
            )
            result = normalize_course(source, {}, "test-commit")
        self.assertEqual(result["title"]["ar"], "عينة")
        self.assertEqual(result["levels"][0]["lessons"][0]["content"]["en"],
                         "Hello world, this is a lesson.")
        self.assertEqual(result["review"]["status"], "draft")
        self.assertTrue(result["review"]["requiresHumanReview"])


if __name__ == "__main__":
    unittest.main()
