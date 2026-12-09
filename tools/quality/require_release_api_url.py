#!/usr/bin/env python3
"""Validate the API endpoint before producing distributable release artifacts."""
import os
import sys
from urllib.parse import urlparse


def validate_api_url(value: str) -> str | None:
    value = value.strip()
    if not value:
        return "ACADEMIYAT_API_URL is missing. Set the repository Actions variable before producing release artifacts."
    parsed = urlparse(value)
    if parsed.scheme not in {"https", "http"} or not parsed.netloc:
        return "ACADEMIYAT_API_URL must be an absolute http(s) URL."
    if parsed.hostname in {"example.invalid", "localhost", "127.0.0.1", "::1"}:
        return "ACADEMIYAT_API_URL must point to a deployed API, not a placeholder or loopback address."
    return None


if __name__ == "__main__":
    error = validate_api_url(os.environ.get("ACADEMIYAT_API_URL", ""))
    if error:
        print(error, file=sys.stderr)
        raise SystemExit(1)
    print("Release API endpoint configuration is present.")
