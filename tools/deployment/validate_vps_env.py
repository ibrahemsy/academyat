#!/usr/bin/env python3
"""Fail-closed preflight for an Academiyat single-host VPS .env file."""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

REQUIRED = (
    "POSTGRES_PASSWORD",
    "ACADEMIYAT_SIGNING_KEY",
    "BOOTSTRAP_ADMIN_EMAIL",
    "BOOTSTRAP_ADMIN_PASSWORD",
    "ACADEMIYAT_API_DOMAIN",
    "ACADEMIYAT_PUBLIC_API_ORIGIN",
    "ACADEMIYAT_WEB_ORIGIN",
)
PLACEHOLDERS = ("CHANGE_ME", "example.org", "your-domain", "api.example")
HOST_RE = re.compile(r"^(?=.{1,253}$)(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)(?:\.(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?))+$")


def parse_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line_number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise ValueError(f"Line {line_number} is not KEY=VALUE.")
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if value[:1] in ("'", '"') and value[-1:] == value[:1] and len(value) >= 2:
            value = value[1:-1]
        if not re.fullmatch(r"[A-Z][A-Z0-9_]*", key):
            raise ValueError(f"Line {line_number} has an invalid variable name.")
        values[key] = value
    return values


def validate(values: dict[str, str]) -> list[str]:
    errors: list[str] = []
    for key in REQUIRED:
        value = values.get(key, "").strip()
        if not value:
            errors.append(f"{key} is missing.")
        elif any(marker.lower() in value.lower() for marker in PLACEHOLDERS):
            errors.append(f"{key} still contains an example or placeholder value.")

    for key in ("POSTGRES_PASSWORD", "ACADEMIYAT_SIGNING_KEY", "BOOTSTRAP_ADMIN_PASSWORD"):
        value = values.get(key, "")
        if value and len(value.encode("utf-8")) < 32:
            errors.append(f"{key} must contain at least 32 UTF-8 bytes.")

    secrets = [values.get(key, "") for key in (
        "POSTGRES_PASSWORD", "ACADEMIYAT_SIGNING_KEY", "BOOTSTRAP_ADMIN_PASSWORD"
    )]
    nonempty = [secret for secret in secrets if secret]
    if len(nonempty) != len(set(nonempty)):
        errors.append("Database, signing, and bootstrap passwords must be different values.")

    domain = values.get("ACADEMIYAT_API_DOMAIN", "").strip().lower()
    if domain and not HOST_RE.fullmatch(domain):
        errors.append("ACADEMIYAT_API_DOMAIN must be a fully qualified DNS hostname.")

    api_origin = values.get("ACADEMIYAT_PUBLIC_API_ORIGIN", "").strip()
    if api_origin:
        parsed = urlsplit(api_origin)
        if parsed.scheme != "https" or not parsed.netloc or parsed.path not in ("", "/") or parsed.query or parsed.fragment:
            errors.append("ACADEMIYAT_PUBLIC_API_ORIGIN must be an HTTPS origin without a path, query, or fragment.")
        elif parsed.hostname and parsed.hostname.lower() != domain:
            errors.append("ACADEMIYAT_PUBLIC_API_ORIGIN hostname must match ACADEMIYAT_API_DOMAIN.")

    web_origin = values.get("ACADEMIYAT_WEB_ORIGIN", "").strip()
    if web_origin:
        parsed = urlsplit(web_origin)
        if parsed.scheme != "https" or not parsed.netloc or parsed.path not in ("", "/") or parsed.query or parsed.fragment:
            errors.append("ACADEMIYAT_WEB_ORIGIN must be an HTTPS origin without a path, query, or fragment.")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env-file", type=Path, default=Path(".env"))
    args = parser.parse_args()
    try:
        values = parse_env(args.env_file)
    except (OSError, UnicodeError, ValueError) as exc:
        print(f"VPS configuration check failed: {exc}", file=sys.stderr)
        return 2
    errors = validate(values)
    if errors:
        print("VPS configuration check failed:")
        for error in errors:
            print(f"- {error}")
        return 1
    print("VPS configuration check passed. Required secrets are present; values were not displayed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
