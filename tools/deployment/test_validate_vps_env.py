import tempfile
import unittest
from pathlib import Path

from validate_vps_env import validate


def valid_config():
    return {
        "POSTGRES_PASSWORD": "db-" + "d" * 48,
        "ACADEMIYAT_SIGNING_KEY": "sign-" + "s" * 48,
        "BOOTSTRAP_ADMIN_EMAIL": "admin@academiyat.example",
        "BOOTSTRAP_ADMIN_PASSWORD": "admin-" + "p" * 48,
        "ACADEMIYAT_API_DOMAIN": "api.academiyat.example",
        "ACADEMIYAT_PUBLIC_API_ORIGIN": "https://api.academiyat.example",
        "ACADEMIYAT_WEB_ORIGIN": "https://learn.academiyat.example",
    }


class VpsEnvironmentValidationTests(unittest.TestCase):
    def test_accepts_distinct_secrets_and_matching_https_origins(self):
        self.assertEqual(validate(valid_config()), [])

    def test_rejects_missing_required_values(self):
        values = valid_config()
        del values["BOOTSTRAP_ADMIN_EMAIL"]
        self.assertTrue(any("BOOTSTRAP_ADMIN_EMAIL is missing" in e for e in validate(values)))

    def test_rejects_short_or_placeholder_secrets(self):
        values = valid_config()
        values["POSTGRES_PASSWORD"] = "CHANGE_ME"
        errors = validate(values)
        self.assertTrue(any("placeholder" in e for e in errors))
        self.assertTrue(any("at least 32" in e for e in errors))

    def test_rejects_reused_secrets(self):
        values = valid_config()
        values["ACADEMIYAT_SIGNING_KEY"] = values["POSTGRES_PASSWORD"]
        self.assertTrue(any("must be different" in e for e in validate(values)))

    def test_rejects_http_api_origin(self):
        values = valid_config()
        values["ACADEMIYAT_PUBLIC_API_ORIGIN"] = "http://api.academiyat.example"
        self.assertTrue(any("must be an HTTPS origin" in e for e in validate(values)))

    def test_rejects_api_domain_mismatch(self):
        values = valid_config()
        values["ACADEMIYAT_PUBLIC_API_ORIGIN"] = "https://other.academiyat.example"
        self.assertTrue(any("hostname must match" in e for e in validate(values)))

    def test_rejects_paths_on_origins(self):
        values = valid_config()
        values["ACADEMIYAT_WEB_ORIGIN"] = "https://learn.academiyat.example/app"
        self.assertTrue(any("ACADEMIYAT_WEB_ORIGIN" in e for e in validate(values)))

    def test_env_parser_handles_comments_and_quotes(self):
        from validate_vps_env import parse_env
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / ".env"
            path.write_text('# comment\nA="value with spaces"\nB=plain\n', encoding="utf-8")
            self.assertEqual(parse_env(path), {"A": "value with spaces", "B": "plain"})


if __name__ == "__main__":
    unittest.main()
