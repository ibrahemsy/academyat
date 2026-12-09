"""Regression guards for the educator and independent-creator Flutter page."""
from pathlib import Path
import unittest

SOURCE = Path(
    "frontend/academiyat_app/lib/features/creator/educator_profile_page.dart"
).read_text(encoding="utf-8")


class EducatorProfileStructureTests(unittest.TestCase):
    def test_widget_has_one_state_and_one_build_method(self):
        self.assertEqual(SOURCE.count("class EducatorProfilePage"), 1)
        self.assertEqual(SOURCE.count("class _EducatorProfilePageState"), 1)
        self.assertEqual(SOURCE.count("Widget build(BuildContext context)"), 1)

    def test_creator_actions_are_defined_once(self):
        for signature in (
            "Future<void> _createWorkspace()",
            "Future<void> _linkChannel()",
            "Future<void> _submit()",
            "Widget _field(",
        ):
            with self.subTest(signature=signature):
                self.assertEqual(SOURCE.count(signature), 1)

    def test_public_slug_validation_is_complete(self):
        self.assertIn(
            "RegExp(r'^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$').hasMatch(slug)",
            SOURCE,
        )

    def test_creator_workspace_and_channel_api_actions_are_present(self):
        self.assertIn("/api/v1/creator/workspace", SOURCE)
        self.assertIn("/api/v1/creator/channels", SOURCE)
        self.assertIn("/api/v1/educator/profile/submit", SOURCE)


if __name__ == "__main__":
    unittest.main()
