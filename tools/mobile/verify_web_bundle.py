#!/usr/bin/env python3
"""Verify Flutter Web executable entry assets are bundled in the build output."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "frontend" / "academiyat_app" / "build" / "web"
INDEX = WEB / "index.html"

if not INDEX.is_file():
    raise SystemExit(f"Flutter Web output is missing: {INDEX}")

html = INDEX.read_text(encoding="utf-8")
executable_refs = []
for tag in re.finditer(r"<(script|link)\b[^>]*>", html, flags=re.IGNORECASE):
    markup = tag.group(0)
    is_script = tag.group(1).lower() == "script"
    is_module_preload = is_script or bool(
        re.search(r"""\brel\s*=\s*["']modulepreload["']""", markup, re.IGNORECASE)
        or (
            re.search(r"""\brel\s*=\s*["']preload["']""", markup, re.IGNORECASE)
            and re.search(r"""\bas\s*=\s*["']script["']""", markup, re.IGNORECASE)
        )
    )
    if not is_module_preload:
        continue
    match = re.search(r"""\b(?:src|href)\s*=\s*["']([^"']+)["']""", markup, re.IGNORECASE)
    if match:
        executable_refs.append(match.group(1))

if not executable_refs:
    raise SystemExit("No executable Flutter Web entry assets were found in index.html")

failures = []
web_root = WEB.resolve()
for reference in executable_refs:
    parsed = urlsplit(reference)
    if parsed.scheme or parsed.netloc or reference.startswith("//"):
        failures.append(f"Remote executable asset reference: {reference}")
        continue
    relative_path = unquote(parsed.path).lstrip("/")
    local_path = (WEB / relative_path).resolve()
    try:
        local_path.relative_to(web_root)
    except ValueError:
        failures.append(f"Executable asset escapes the build directory: {reference}")
        continue
    if not local_path.is_file():
        failures.append(f"Referenced executable asset is missing: {reference}")

remote_module = re.compile(
    r"""(?:\bimport\s*\(|\bfrom\s*)\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
remote_side_effect_import = re.compile(
    r"""\bimport\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
remote_script_assignment = re.compile(
    r"""(?:\.\s*src\s*=|\[\s*["']src["']\s*\]\s*=|\.setAttribute\s*\(\s*["']src["']\s*,)\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)
remote_script_element = re.compile(
    r"""<script\b[^>]*\bsrc\s*=\s*["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)

remote_css_import = re.compile(
    r"""@import\s+(?:url\(\s*)?["']?\s*(?:https?:)?//""",
    re.IGNORECASE,
)


remote_css_font = re.compile(
    r"""@font-face\s*\{[^}]*\bsrc\s*:\s*[^;}]*url\(\s*["']?\s*(?:https?:)?//""",
    re.IGNORECASE | re.DOTALL,
)
remote_stylesheet_link = re.compile(
    r"""<link\b(?=[^>]*\brel\s*=\s*["'][^"']*\bstylesheet\b)(?=[^>]*\bhref\s*=\s*["']\s*(?:https?:)?//)[^>]*>""",
    re.IGNORECASE,
)


# Flutter's bundled CanvasKit/Skwasm renderer legitimately compiles and instantiates
# local WebAssembly assets at runtime. Local WASM is part of the application bundle,
# not a runtime network dependency; remote executable URLs are checked separately.

remote_worker_constructor = re.compile(
    r"""(?:new\s+(?:Shared)?Worker\s*\(\s*|serviceWorker\s*\.\s*register\s*\(\s*)["']\s*(?:https?:)?//""",
    re.IGNORECASE,
)

def _remote_importmap_values(value: object) -> list[str]:
    found: list[str] = []
    if isinstance(value, dict):
        for nested in value.values():
            found.extend(_remote_importmap_values(nested))
    elif isinstance(value, list):
        for nested in value:
            found.extend(_remote_importmap_values(nested))
    elif isinstance(value, str) and re.match(r"^(?:https?:)?//", value.strip(), re.IGNORECASE):
        found.append(value)
    return found


def inspect_importmaps(document: str) -> None:
    for index, match in enumerate(
        re.finditer(
            r"""<script\b(?=[^>]*\btype\s*=\s*["']importmap["'])[^>]*>([\s\S]*?)</script\s*>""",
            document,
            re.IGNORECASE,
        ),
        start=1,
    ):
        try:
            mapping = json.loads(match.group(1))
        except json.JSONDecodeError as error:
            failures.append(f"index.html import map #{index} is invalid JSON: {error}")
            continue
        for remote_url in _remote_importmap_values(mapping):
            failures.append(f"index.html import map #{index} points to remote executable module: {remote_url}")


def inspect_executable_source(label: str, source: str) -> None:
    if remote_css_font.search(source):
        failures.append(f"{label}: remote runtime font URL")
    if remote_module.search(source) or remote_side_effect_import.search(source):
        failures.append(f"{label}: remote executable module import")
    if remote_script_assignment.search(source):
        failures.append(f"{label}: dynamically assigned remote script URL")
    if remote_script_element.search(source):
        failures.append(f"{label}: remote script element")
    if remote_worker_constructor.search(source):
        failures.append(f"{label}: remote executable worker/service-worker URL")
    if remote_wasm_runtime.search(source):
        failures.append(f"{label}: runtime WebAssembly compilation or instantiation")

# Guard the scanner itself against regressions in common module syntaxes.
_scanner_fixtures = (
    ('import "https://cdn.example/module.js";', True),
    ('import("https://cdn.example/module.js");', True),
    ('export { value } from "https://cdn.example/module.js";', True),
    ('import localModule from "./local-module.js";', False),
    ('new Worker("https://cdn.example/module-worker.js");', True),
    ('navigator.serviceWorker.register("https://cdn.example/sw.js");', True),
    ('WebAssembly.instantiate(bytes);', False),
    ('const localValue = calculateProgress(10, 5);', False),
)
_importmap_fixtures = (
    ('{"imports":{"app":"https://cdn.example/app.js"}}', True),
    ('{"imports":{"app":"/assets/app.js"}}', False),
    ('{"scopes":{"/assets/":{"lib":"//cdn.example/lib.js"}}}', True),
)
for _fixture, _must_reject in _importmap_fixtures:
    try:
        _detected = bool(_remote_importmap_values(json.loads(_fixture)))
    except json.JSONDecodeError:
        _detected = True
    if _detected != _must_reject:
        raise SystemExit(f"Remote import map scanner self-test failed for: {_fixture}")

for _fixture, _must_reject in _scanner_fixtures:
    _detected = bool(
        remote_module.search(_fixture)
        or remote_side_effect_import.search(_fixture)
        or remote_worker_constructor.search(_fixture)
    )
    if _detected != _must_reject:
        raise SystemExit(f"Remote module scanner self-test failed for: {_fixture}")

# Stylesheets and their font-face URLs are executable presentation dependencies too.
if remote_stylesheet_link.search(html):
    failures.append("index.html: remote runtime stylesheet URL")
for stylesheet in WEB.rglob("*.css"):
    try:
        css_source = stylesheet.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        failures.append(f"Unable to inspect generated stylesheet: {stylesheet.relative_to(WEB)}")
        continue
    if remote_css_font.search(css_source):
        failures.append(f"{stylesheet.relative_to(WEB)}: remote runtime font URL")
    if remote_css_import.search(css_source):
        failures.append(f"{stylesheet.relative_to(WEB)}: remote runtime stylesheet import")

# Import maps can redirect otherwise-local module specifiers to remote code.
inspect_importmaps(html)

# Inline scripts execute as part of index.html and must be checked too.
for index, match in enumerate(
    re.finditer(r"<script\b[^>]*>([\s\S]*?)</script\s*>", html, re.IGNORECASE),
    start=1,
):
    if match.group(1).strip():
        inspect_executable_source(f"index.html inline script #{index}", match.group(1))

for script in WEB.rglob("*"):
    if not script.is_file() or script.suffix.lower() not in {".js", ".mjs"}:
        continue
    try:
        source = script.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        failures.append(f"Unable to inspect generated executable asset: {script.relative_to(WEB)}")
        continue
    inspect_executable_source(str(script.relative_to(WEB)), source)

if failures:
    print("Flutter Web bundled-runtime verification failed:")
    for failure in failures:
        print(f" - {failure}")
    sys.exit(1)

print(
    f"Flutter Web bundle verified: {len(executable_refs)} local entry asset(s); "
    "inline and generated JavaScript contain no detected remote executable loaders."
)
