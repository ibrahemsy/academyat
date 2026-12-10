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

    def test_placeholder_domains_and_loopback_are_rejected(self):
        rejected = (
            "https://api.example.invalid",
            "https://sub.api.example.invalid",
            "https://API.EXAMPLE.INVALID.",
            "https://localhost:8080",
            "https://127.0.0.1:8080",
            "https://[::1]:8080",
        )
        for url in rejected:
            with self.subTest(url=url):
                self.assertIsNotNone(MODULE.validate_api_url(url))

    def test_relative_non_https_and_non_http_urls_are_rejected(self):
        rejected = (
            "/api",
            "http://api.academiyat.example",
            "ftp://api.academiyat.example",
        )
        for url in rejected:
            with self.subTest(url=url):
                self.assertIsNotNone(MODULE.validate_api_url(url))

    def test_credentials_fragments_invalid_ports_and_malformed_hosts_are_rejected(self):
        rejected = (
            "https://user:pass@api.academiyat.example",
            "https://api.academiyat.example/#token",
            "https://api.academiyat.example:bad",
            "https://[malformed-ipv6",
        )
        for url in rejected:
            with self.subTest(url=url):
                self.assertIsNotNone(MODULE.validate_api_url(url))

    def test_deployed_https_endpoint_is_accepted(self):
        self.assertIsNone(MODULE.validate_api_url("https://api.academiyat.example"))


if __name__ == "__main__":
    unittest.main()
