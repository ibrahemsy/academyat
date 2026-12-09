#!/usr/bin/env python3
"""Fail release packaging when no real Academiyat API endpoint is configured."""
import os
import sys
from urllib.parse import urlparse

value = os.environ.get("ACADEMIYAT_API_URL", "").strip()
parsed = urlparse(value)
if not value:
    print("ACADEMIYAT_API_URL is missing. Set the repository Actions variable before producing release artifacts.", file=sys.stderr)
    raise SystemExit(1)
if parsed.scheme not in {"https", "http"} or not parsed.netloc:
    print("ACADEMIYAT_API_URL must be an absolute http(s) URL.", file=sys.stderr)
    raise SystemExit(1)
if parsed.hostname in {"example.invalid", "localhost", "127.0.0.1"}:
    print("ACADEMIYAT_API_URL must point to a reachable deployed API, not a placeholder or loopback address.", file=sys.stderr)
    raise SystemExit(1)
print("Release API endpoint configuration is present.")
