#!/usr/bin/env python3
"""Regression tests for generated Android Gradle compileSdk configuration."""
from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from configure_android_compile_sdk import (
    ALL_MODULES_MARKER,
    configure_android_compile_sdk,
    update_all_modules_compile_sdk,
    update_compile_sdk,
)


class AndroidCompileSdkTests(unittest.TestCase):
    def test_kotlin_flutter_default_is_raised_to_api_36(self) -> None:
        source = "android {\n    compileSdk = flutter.compileSdkVersion\n}\n"
        updated, changed = update_compile_sdk(source)
        self.assertTrue(changed)
        self.assertIn("compileSdk = 36", updated)

    def test_numeric_kotlin_compile_sdk_is_raised(self) -> None:
        source = "android {\n    compileSdk = 34\n}\n"
        updated, changed = update_compile_sdk(source)
        self.assertTrue(changed)
        self.assertIn("compileSdk = 36", updated)

    def test_groovy_flutter_default_is_raised(self) -> None:
        source = "android {\n    compileSdkVersion flutter.compileSdkVersion\n}\n"
        updated, changed = update_compile_sdk(source)
        self.assertTrue(changed)
        self.assertIn("compileSdkVersion 36", updated)

    def test_newer_compile_sdk_is_not_downgraded(self) -> None:
        source = "android {\n    compileSdk = 37\n}\n"
        updated, changed = update_compile_sdk(source)
        self.assertFalse(changed)
        self.assertEqual(source, updated)

    def test_unknown_gradle_template_fails_closed(self) -> None:
        with self.assertRaises(ValueError):
            update_compile_sdk("android {\n    minSdk = 23\n}\n")

    def test_duplicate_compile_sdk_declarations_fail_closed(self) -> None:
        source = "compileSdk = 34\ncompileSdkVersion 35\n"
        with self.assertRaises(ValueError):
            update_compile_sdk(source)

    def test_kotlin_root_override_is_inserted_before_evaluation_order(self) -> None:
        source = '''allprojects {\n    repositories { }\n}\nsubprojects {\n    project.evaluationDependsOn(":app")\n}\n'''
        updated, changed = update_all_modules_compile_sdk(source)
        self.assertTrue(changed)
        self.assertIn(ALL_MODULES_MARKER, updated)
        self.assertIn("afterEvaluate", updated)
        self.assertLess(updated.index(ALL_MODULES_MARKER), updated.index('evaluationDependsOn(":app")'))

    def test_groovy_root_override_is_inserted(self) -> None:
        source = "allprojects { repositories { } }\nsubprojects {\n project.evaluationDependsOn(':app')\n}\n"
        updated, changed = update_all_modules_compile_sdk(source, kotlin_dsl=False)
        self.assertTrue(changed)
        self.assertIn("method.parameterTypes[0] == Integer.TYPE", updated)
        self.assertLess(updated.index(ALL_MODULES_MARKER), updated.index("evaluationDependsOn(':app')"))

    def test_root_override_is_idempotent(self) -> None:
        source = "subprojects {\n project.evaluationDependsOn(\":app\")\n}\n"
        once, changed_once = update_all_modules_compile_sdk(source)
        twice, changed_twice = update_all_modules_compile_sdk(once)
        self.assertTrue(changed_once)
        self.assertFalse(changed_twice)
        self.assertEqual(once, twice)

    def test_unknown_root_template_fails_closed(self) -> None:
        with self.assertRaises(ValueError):
            update_all_modules_compile_sdk("allprojects { repositories { } }\n")

    def test_configure_updates_app_and_root_gradle_files(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            android = Path(temporary) / "android"
            app = android / "app"
            app.mkdir(parents=True)
            app_file = app / "build.gradle.kts"
            root_file = android / "build.gradle.kts"
            app_file.write_text("android {\n    compileSdk = flutter.compileSdkVersion\n}\n", encoding="utf-8")
            root_file.write_text(
                "allprojects {\n    repositories { }\n}\nsubprojects {\n    project.evaluationDependsOn(\":app\")\n}\n",
                encoding="utf-8",
            )
            configured_app, configured_root = configure_android_compile_sdk(android)
            self.assertEqual(configured_app, app_file)
            self.assertEqual(configured_root, root_file)
            self.assertIn("compileSdk = 36", app_file.read_text(encoding="utf-8"))
            self.assertIn(ALL_MODULES_MARKER, root_file.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
