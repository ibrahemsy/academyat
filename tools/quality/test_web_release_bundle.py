import importlib.util
import tempfile
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("validate_web_release_bundle.py")
SPEC = importlib.util.spec_from_file_location("web_release_bundle", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MODULE)


class WebReleaseBundleTests(unittest.TestCase):
    def test_local_flutter_assets_are_allowed(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "index.html").write_text('<script src="flutter_bootstrap.js"></script>', encoding="utf-8")
            (root / "flutter_bootstrap.js").write_text('self.addEventListener("load", () => {});', encoding="utf-8")
            self.assertEqual(MODULE.scan_bundle(root), [])

    def test_remote_script_in_html_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "index.html").write_text('<script src="https://cdn.example/app.js"></script>', encoding="utf-8")
            self.assertTrue(any("remote script" in item for item in MODULE.scan_bundle(root)))

    def test_remote_module_in_compiled_javascript_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "main.dart.js").write_text('import("https://cdn.example/module.js");', encoding="utf-8")
            self.assertTrue(any("remote executable" in item for item in MODULE.scan_bundle(root)))

    def test_remote_css_import_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "styles.css").write_text('@import url("https://cdn.example/theme.css");', encoding="utf-8")
            self.assertTrue(any("remote stylesheet" in item for item in MODULE.scan_bundle(root)))

    def test_remote_media_url_is_not_mistaken_for_executable_code(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "main.dart.js").write_text('video.src = "https://media.example/lesson.mp4";', encoding="utf-8")
            self.assertEqual(MODULE.scan_bundle(root), [])

    def test_dynamic_remote_script_source_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "main.dart.js").write_text('scriptElement.src = "https://cdn.example/runtime.js";', encoding="utf-8")
            self.assertTrue(any("remote executable" in item for item in MODULE.scan_bundle(root)))

    def test_missing_bundle_fails_closed(self):
        with tempfile.TemporaryDirectory() as temp:
            missing = Path(temp) / "missing"
            self.assertTrue(MODULE.scan_bundle(missing))


if __name__ == "__main__":
    unittest.main()
