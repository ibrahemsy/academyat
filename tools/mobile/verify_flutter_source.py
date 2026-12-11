#!/usr/bin/env python3
"""Catch accidental duplicated Flutter entry points and class declarations."""
from __future__ import annotations

import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENTRYPOINT = ROOT / "frontend" / "academiyat_app" / "lib" / "main.dart"

if not ENTRYPOINT.is_file():
    raise SystemExit(f"Flutter entry point is missing: {ENTRYPOINT}")

source = ENTRYPOINT.read_text(encoding="utf-8")
main_count = len(re.findall(r"(?m)^void\\s+main\\s*\\(", source))
class_names = re.findall(
    r"(?m)^(?:abstract\\s+)?class\\s+([A-Za-z_$][A-Za-z0-9_$]*)\\b",
    source,
)
duplicates = sorted(name for name, count in Counter(class_names).items() if count > 1)

errors = []
if main_count != 1:
    errors.append(f"Expected exactly one top-level main() in main.dart; found {main_count}")
if duplicates:
    errors.append("Duplicate class declarations in main.dart: " + ", ".join(duplicates))

if errors:
    print("Flutter source integrity check failed:")
    for error in errors:
        print(f" - {error}")
    sys.exit(1)

print(f"Flutter source integrity check passed: one main(), {len(class_names)} unique classes.")
