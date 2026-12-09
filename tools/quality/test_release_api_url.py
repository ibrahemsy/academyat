import importlib.util
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("require_release_api_url.py")
SPEC = importlib.util.spec_from_file_location("release_api_url", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MODULE)


class ReleaseApiUrlTests(unittest.TestCase):
    def test_missing_url_is_rejected(self):
        self.assertIn("missing", MODULE.validate_api_url(""))

    def test_placeholder_and_loopback_are_rejected(self):
        self.assertIsNotNone(MODULE.validate_api_url("https://api.example.invalid"))
        self.assertIsNotNone(MODULE.validate_api_url("https://localhost:8080"))
        self.assertIsNotNone(MODULE.validate_api_url("https://127.0.0.1:8080"))

    def test_relative_non_https_and_non_http_urls_are_rejected(self):
        self.assertIsNotNone(MODULE.validate_api_url("/api"))
        self.assertIsNotNone(MODULE.validate_api_url("http://api.academiyat.example"))
        self.assertIsNotNone(MODULE.validate_api_url("ftp://api.academiyat.example"))

    def test_credentials_fragments_and_invalid_ports_are_rejected(self):
        self.assertIsNotNone(MODULE.validate_api_url("https://user:pass@api.academiyat.example"))
        self.assertIsNotNone(MODULE.validate_api_url("https://api.academiyat.example/#token"))
        self.assertIsNotNone(MODULE.validate_api_url("https://api.academiyat.example:bad"))

    def test_deployed_https_endpoint_is_accepted(self):
        self.assertIsNone(MODULE.validate_api_url("https://api.academiyat.example"))


if __name__ == "__main__":
    unittest.main()
