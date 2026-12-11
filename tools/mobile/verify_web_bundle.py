#!/usr/bin/env python3
"""Verify the generated Flutter Web entry page loads executable assets locally."""
from __future__ import annotations

import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "frontend" / "academiyat_app" / "build" / "web"
INDEX = WEB / "index.html"

if not INDEX.is_file():
    raise SystemExit(f"Flutter Web output is missing: {INDEX}")

html = INDEX.read_text(encoding="utf-8")
references = re.findall(
    r"""<(?:script|link)\\b[^>]*?\\b(?:src|href)\\s*=\\s*["']([^"']+)["'][^>]*>""",
    html,
    flags=re.IGNORECASE,
)
executable_refs = []
for tag in re.finditer(r"<(script|link)\\b[^>]*>", html, flags=re.IGNORECASE):
    markup = tag.group(0)
    is_script = tag.group(1).lower() == "script"
    is_module_preload = is_script or re.search(
        r"""\\brel\\s*=\\s*["']modulepreload["']""", markup, re.IGNORECASE
    )
    if not is_module_preload:
        continue
    match = re.search(r"""\\b(?:src|href)\\s*=\\s*["']([^"']+)["']""", markup, re.IGNORECASE)
    if match:
        executable_refs.append(match.group(1))

if not executable_refs:
    raise SystemExit("No local executable Flutter Web entry assets were found in index.html")

failures = []
for reference in executable_refs:
    parsed = urlsplit(reference)
    if parsed.scheme or parsed.netloc or reference.startswith("//"):
        failures.append(f"Remote executable asset reference: {reference}")
        continue
    local_path = (WEB / parsed.path).resolve()
    try:
        local_path.relative_to(WEB.resolve())
    except ValueError:
        failures.append(f"Executable asset escapes the build directory: {reference}")
        continue
    if not local_path.is_file():
        failures.append(f"Referenced executable asset is missing: {reference}")

if failures:
    print("Flutter Web bundled-runtime verification failed:")
    for failure in failures:
        print(f" - {failure}")
    sys.exit(1)

print(f"Flutter Web bundle verified: {len(executable_refs)} executable asset reference(s) are local and present.")
