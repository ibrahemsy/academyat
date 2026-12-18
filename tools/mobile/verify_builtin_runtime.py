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
SOURCE_SUFFIXES = {".dart", ".html", ".js", ".mjs", ".css"}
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
    "runtime WebAssembly compilation or instantiation": re.compile(r"\bWebAssembly\s*\.\s*(?:compile|compileStreaming|instantiate|instantiateStreaming)\s*\("),
}
REMOTE_SCRIPT_ASSIGNMENT = re.compile(
    r"""(?:\.\s*src\s*=|\[\s*['"]src['"]\s*\]\s*=|\.setAttribute\s*\(\s*['"]src['"]\s*,)\s*(?:new\s+URL\s*\(\s*)?['"]\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_SCRIPT = re.compile(
    r"""<script\b[^>]*\bsrc\s*=\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_MODULE_PRELOAD = re.compile(
    r"""<link\b(?=[^>]*\brel\s*=\s*["'][^"']*\bmodulepreload\b)(?=[^>]*\bhref\s*=\s*["']\s*(?:https?:)?//)[^>]*>""",
    re.IGNORECASE,
)
REMOTE_STYLESHEET = re.compile(
    r"""<link\b(?=[^>]*\brel\s*=\s*["'][^"']*\bstylesheet\b)(?=[^>]*\bhref\s*=\s*["']\s*(?:https?:)?//)[^>]*>""",
    re.IGNORECASE,
)
REMOTE_CSS_IMPORT = re.compile(
    r"""@import\s+(?:url\(\s*)?["']?\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_CSS_FONT = re.compile(
    r"""@font-face\s*\{[^}]*\bsrc\s*:\s*[^;}]*url\(\s*["']?\s*(?:https?:)?//""",
    re.IGNORECASE | re.DOTALL,
)
REMOTE_WORKER = re.compile(
    r"""(?:new\s+(?:Shared)?Worker\s*\(\s*|serviceWorker\s*\.\s*register\s*\(\s*)["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
REMOTE_MODULE = re.compile(
    # Catch static bare imports, dynamic imports, and remote re-exports.
    r"""(?:\bfrom\s*|\bimport\s*(?:\(\s*)?)["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)

def should_scan_dynamic_code(label: str, suffix: str) -> bool:
    """Apply language-specific syntax checks only to the relevant source files."""
    if label.startswith("Dart "):
        return suffix == ".dart"
    if label.startswith("JavaScript") or label in {
        "worker script loader",
        "runtime WebAssembly compilation or instantiation",
    }:
        return suffix in {".html", ".js", ".mjs"}
    return True

# Import maps and script preloads can redirect executable code to a remote host.
REMOTE_IMPORT_MAP = re.compile(
    r"""<script\b(?=[^>]*\btype\s*=\s*["']importmap["'])[^>]*>.*?["'](?:imports|scopes)["']\s*:\s*\{[^}]*["'][^"']+["']\s*:\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE | re.DOTALL,
)
REMOTE_SCRIPT_PRELOAD = re.compile(
    r"""<link\b(?=[^>]*\brel\s*=\s*["'][^"']*\bpreload\b)(?=[^>]*\bas\s*=\s*["']script["'])(?=[^>]*\bhref\s*=\s*["']\s*(?:https?:)?//)[^>]*>""",
    re.IGNORECASE,
)

PUBSPEC = APP / "pubspec.yaml"
if not PUBSPEC.is_file():
    FAILURES.append("Flutter app pubspec.yaml is missing")
else:
    manifest = PUBSPEC.read_text(encoding="utf-8")
    if re.search(r"(?m)^\s*(?:git|path|url)\s*:", manifest):
        FAILURES.append("pubspec.yaml contains a non-hosted dependency source; vendor it at build time instead")
    if re.search(r"(?m)^dependency_overrides\s*:", manifest):
        FAILURES.append("pubspec.yaml contains dependency_overrides; resolve dependencies explicitly")

# Flutter resolves packages during CI/build. The compiler bundles package code
# into the app; this audit is intentionally about runtime code loading, not
# whether a generated package lockfile is checked into source control.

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
        if not should_scan_dynamic_code(label, path.suffix.lower()):
            continue
        if pattern.search(source):
            FAILURES.append(f"{relative}: forbidden {label}")
    if path.suffix.lower() == ".html" and REMOTE_SCRIPT.search(source):
        FAILURES.append(f"{relative}: remote executable script URL")
    if path.suffix.lower() == ".html" and REMOTE_STYLESHEET.search(source):
        FAILURES.append(f"{relative}: remote runtime stylesheet URL")
    if path.suffix.lower() == ".html" and REMOTE_MODULE_PRELOAD.search(source):
        FAILURES.append(f"{relative}: remote executable modulepreload URL")
    if path.suffix.lower() == ".html" and REMOTE_IMPORT_MAP.search(source):
        FAILURES.append(f"{relative}: remote executable import-map target")
    if path.suffix.lower() == ".html" and REMOTE_SCRIPT_PRELOAD.search(source):
        FAILURES.append(f"{relative}: remote executable script preload URL")
    if path.suffix.lower() == ".css" and REMOTE_CSS_IMPORT.search(source):
        FAILURES.append(f"{relative}: remote CSS import URL")
    if path.suffix.lower() == ".css" and REMOTE_CSS_FONT.search(source):
        FAILURES.append(f"{relative}: remote runtime font URL")
    if path.suffix.lower() in {".dart", ".js", ".mjs"} and REMOTE_SCRIPT_ASSIGNMENT.search(source):
        FAILURES.append(f"{relative}: dynamically assigned remote executable script URL")
    if path.suffix.lower() in {".dart", ".js", ".mjs"} and REMOTE_MODULE.search(source):
        FAILURES.append(f"{relative}: remote executable module URL")
    if path.suffix.lower() in {".dart", ".js", ".mjs"} and REMOTE_WORKER.search(source):
        FAILURES.append(f"{relative}: remote executable worker/service-worker URL")

# Regression checks for static and dynamic remote module syntax.
REMOTE_MODULE_SELF_TESTS = {
    "static import": 'import "https://cdn.example.invalid/module.js";',
    "dynamic import": 'import("https://cdn.example.invalid/module.js");',
    "remote re-export": 'export { value } from "https://cdn.example.invalid/module.js";',
    "local package import": 'import "package:collection/collection.dart";',
    "remote worker": 'new Worker("https://cdn.example.invalid/worker.js");',
    "remote service worker": 'navigator.serviceWorker.register("https://cdn.example.invalid/sw.js");',
    "remote stylesheet": '<link rel="stylesheet" href="https://cdn.example.invalid/theme.css">',
    "remote modulepreload": '<link rel="modulepreload" href="https://cdn.example.invalid/module.js">',
    "remote import map": '<script type="importmap">{"imports":{"app":"https://cdn.example.invalid/app.js"}}</script>',
    "remote script preload": '<link rel="preload" as="script" href="https://cdn.example.invalid/app.js">',
    "remote CSS import": '@import url("https://cdn.example.invalid/theme.css");',
}
for label, sample in REMOTE_MODULE_SELF_TESTS.items():
    if label in {"static import", "dynamic import", "remote re-export", "local package import"}:
        expected = label != "local package import"
        if bool(REMOTE_MODULE.search(sample)) != expected:
            FAILURES.append(f"remote module detector self-test failed: {label}")
    elif label == "remote stylesheet":
        if not REMOTE_STYLESHEET.search(sample):
            FAILURES.append("remote stylesheet detector self-test failed")
    elif label == "remote modulepreload":
        if not REMOTE_MODULE_PRELOAD.search(sample):
            FAILURES.append("remote modulepreload detector self-test failed")
    elif label == "remote CSS import":
        if not REMOTE_CSS_IMPORT.search(sample):
            FAILURES.append("remote CSS import detector self-test failed")
    elif label == "remote import map":
        if not REMOTE_IMPORT_MAP.search(sample):
            FAILURES.append("remote import-map detector self-test failed")
    elif label == "remote script preload":
        if not REMOTE_SCRIPT_PRELOAD.search(sample):
            FAILURES.append("remote script preload detector self-test failed")
    elif not REMOTE_WORKER.search(sample):
        FAILURES.append(f"remote worker detector self-test failed: {label}")

# Dart callback types use the Function type and are not JavaScript constructors.
if should_scan_dynamic_code("JavaScript Function constructor", ".dart"):
    FAILURES.append("JavaScript Function constructor detector must not scan Dart sources")
if not should_scan_dynamic_code("JavaScript Function constructor", ".js"):
    FAILURES.append("JavaScript Function constructor detector must scan JavaScript sources")
if not should_scan_dynamic_code("Dart mirrors", ".dart"):
    FAILURES.append("Dart mirrors detector must scan Dart sources")
if should_scan_dynamic_code("Dart mirrors", ".js"):
    FAILURES.append("Dart mirrors detector must not scan JavaScript sources")

# Keep the remaining security detectors covered by focused regression tests.
DETECTOR_SELF_TESTS = [
    ("remote script tag", REMOTE_SCRIPT, '<script src="https://cdn.example.invalid/app.js"></script>', True),
    ("local script tag", REMOTE_SCRIPT, '<script src="/assets/app.js"></script>', False),
    ("remote script assignment", REMOTE_SCRIPT_ASSIGNMENT, 'script.src = "https://cdn.example.invalid/app.js";', True),
    ("local script assignment", REMOTE_SCRIPT_ASSIGNMENT, 'script.src = "/assets/app.js";', False),
    ("dynamic script element", DYNAMIC_CODE_PATTERNS["JavaScript dynamic script element"], "document.createElement('script')", True),
    ("eval", DYNAMIC_CODE_PATTERNS["JavaScript eval"], "eval(userInput)", True),
    ("Function constructor", DYNAMIC_CODE_PATTERNS["JavaScript Function constructor"], "new Function(userInput)", True),
    ("Dart deferred import", DYNAMIC_CODE_PATTERNS["Dart deferred library loading"], "import 'x.dart' deferred as x;", True),
    ("WebAssembly runtime execution", DYNAMIC_CODE_PATTERNS["runtime WebAssembly compilation or instantiation"], "WebAssembly.instantiate(bytes)", True),
    ("local stylesheet", REMOTE_STYLESHEET, '<link rel="stylesheet" href="/assets/app.css">', False),
    ("remote CSS font", REMOTE_CSS_FONT, '@font-face { font-family: remote; src: url("https://cdn.example.invalid/font.woff2"); }', True),
    ("local CSS font", REMOTE_CSS_FONT, '@font-face { font-family: local; src: url("/assets/font.woff2"); }', False),
]
for label, pattern, sample, expected in DETECTOR_SELF_TESTS:
    if bool(pattern.search(sample)) != expected:
        FAILURES.append(f"security detector self-test failed: {label}")

if FAILURES:
    print("Built-in runtime dependency audit failed:")
    for failure in FAILURES:
        print(f" - {failure}")
    sys.exit(1)

print("Built-in runtime dependency audit passed.")
print("No dynamic code loaders or remote executable script/module URLs were found.")
print("API calls, media streaming, and user-opened meeting links are outside this check.")
