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
    "JavaScript Function constructor": re.compile(r"\b(?:new\s+)?Function\s*\("),
    "JavaScript dynamic script element": re.compile(r"""document\s*\.\s*createElement\s*\(\s*[\'"]script[\'"]\s*\)""", re.IGNORECASE),
    "JavaScript module loader": re.compile(r"\bSystem\s*\.\s*import\s*\("),
    "worker script loader": re.compile(r"\bimportScripts\s*\("),
}
REMOTE_SCRIPT_ASSIGNMENT = re.compile(
    r"""(?:\.\s*src\s*=|\[\s*['"]src['"]\s*\]\s*=|\.setAttribute\s*\(\s*['"]src['"]\s*,)\s*(?:new\s+URL\s*\(\s*)?['"]\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_SCRIPT = re.compile(
    r"""<script\b[^>]*\bsrc\s*=\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_MODULE = re.compile(
    r"""(?:from\s*|import\s*\()\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)

PUBSPEC = APP / "pubspec.yaml"
LOCKFILE = APP / "pubspec.lock"
if not PUBSPEC.is_file():
    FAILURES.append("Flutter app pubspec.yaml is missing")
else:
    manifest = PUBSPEC.read_text(encoding="utf-8")
    if re.search(r"(?m)^\s*(?:git|path|url)\s*:", manifest):
        FAILURES.append("pubspec.yaml contains a non-hosted dependency source; vendor it at build time instead")
    if re.search(r"(?m)^dependency_overrides\s*:", manifest):
        FAILURES.append("pubspec.yaml contains dependency_overrides; resolve and lock dependencies explicitly")
if not LOCKFILE.is_file():
    FAILURES.append("pubspec.lock is missing; resolve dependencies with Flutter and commit the generated lockfile")
else:
    # A transient lockfile created by flutter pub get in CI is not reproducible.
    # Require the resolved dependency graph to be committed to source control.
    import subprocess

    tracked = subprocess.run(
        ["git", "ls-files", "--error-unmatch", str(LOCKFILE.relative_to(ROOT))],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if tracked.returncode != 0:
        FAILURES.append("pubspec.lock exists but is not tracked by Git; commit the generated lockfile")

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
    if path.suffix.lower() in {".dart", ".js", ".mjs"} and REMOTE_SCRIPT_ASSIGNMENT.search(source):
        FAILURES.append(f"{relative}: dynamically assigned remote executable script URL")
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
