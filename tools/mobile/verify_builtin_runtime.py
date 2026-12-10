#!/usr/bin/env python3
"""Static guard against downloading executable dependencies at app runtime.

Flutter packages remain build-time dependencies and are bundled into the
compiled app. This check rejects common dynamic-code and remote-script loaders;
it does not prohibit API calls, media streaming, or user-opened meeting links.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "frontend" / "academiyat_app"
SOURCE_SUFFIXES = {".dart", ".html", ".js", ".mjs"}
FAILURES: list[str] = []

# Dynamic executable loading is not part of the supported client architecture.
DYNAMIC_CODE_PATTERNS = {
    "Dart deferred library loading": re.compile(r"\bdeferred\s+as\b|\bloadLibrary\s*\("),
    "Dart mirrors": re.compile(r"\bdart:mirrors\b"),
    "JavaScript eval": re.compile(r"\beval\s*\("),
    "JavaScript Function constructor": re.compile(r"\bnew\s+Function\s*\("),
    "worker script loader": re.compile(r"\bimportScripts\s*\("),
}
REMOTE_SCRIPT = re.compile(
    r"""<script\b[^>]*\bsrc\s*=\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_MODULE = re.compile(
    r"""(?:from\s*|import\s*\()\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)

if not (APP / "pubspec.yaml").is_file():
    FAILURES.append("Flutter app pubspec.yaml is missing")

for path in APP.rglob("*"):
    if not path.is_file() or path.suffix.lower() not in SOURCE_SUFFIXES:
        continue
    # Generated build output is never source and is intentionally excluded.
    if any(part in {"build", ".dart_tool"} for part in path.parts):
        continue
    try:
        source = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        continue
    relative = path.relative_to(ROOT)
    for label, pattern in DYNAMIC_CODE_PATTERNS.items():
        if pattern.search(source):
            FAILURES.append(f"{relative}: forbidden {label}")
    if path.suffix.lower() == ".html" and REMOTE_SCRIPT.search(source):
        FAILURES.append(f"{relative}: remote executable script URL")
    if path.suffix.lower() in {".dart", ".js", ".mjs"} and REMOTE_MODULE.search(source):
        FAILURES.append(f"{relative}: remote executable module URL")

if FAILURES:
    print("Built-in runtime dependency audit failed:")
    for failure in FAILURES:
        print(f" - {failure}")
    sys.exit(1)

print("Built-in runtime dependency audit passed.")
print("No dynamic code loaders or remote executable script/module URLs were found.")
print("API calls, media streaming, and user-opened meeting links are outside this check.")
