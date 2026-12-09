import tempfile
import unittest
from pathlib import Path

from validate_web_release_bundle import scan_bundle


class WebReleaseBundleTests(unittest.TestCase):
    def test_local_flutter_assets_are_allowed(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "index.html").write_text('<script src="flutter_bootstrap.js"></script>', encoding="utf-8")
            (root / "flutter_bootstrap.js").write_text('self.addEventListener("load", () => {});', encoding="utf-8")
            self.assertEqual(scan_bundle(root), [])

    def test_remote_script_in_html_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "index.html").write_text('<script src="https://cdn.example/app.js"></script>', encoding="utf-8")
            self.assertTrue(any("remote script" in item for item in scan_bundle(root)))

    def test_remote_module_in_compiled_javascript_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "main.dart.js").write_text('import("https://cdn.example/module.js");', encoding="utf-8")
            self.assertTrue(any("remote executable" in item for item in scan_bundle(root)))

    def test_remote_css_import_is_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "styles.css").write_text('@import url("https://cdn.example/theme.css");', encoding="utf-8")
            self.assertTrue(any("remote stylesheet" in item for item in scan_bundle(root)))

    def test_missing_bundle_fails_closed(self):
        with tempfile.TemporaryDirectory() as temp:
            missing = Path(temp) / "missing"
            self.assertTrue(scan_bundle(missing))


if __name__ == "__main__":
    unittest.main()
