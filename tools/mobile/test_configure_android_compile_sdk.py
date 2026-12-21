#!/usr/bin/env python3
"""Regression tests for generated Android Gradle compileSdk configuration."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from configure_android_compile_sdk import update_compile_sdk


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


if __name__ == "__main__":
    unittest.main()
