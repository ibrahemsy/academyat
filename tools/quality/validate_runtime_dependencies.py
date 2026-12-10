#!/usr/bin/env python3
"""Reject remote executable/style resources in the Flutter Web shell and runtime installs in production."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WEB_ROOT = ROOT / "frontend" / "academiyat_app" / "web"
# This legacy standalone page is explicitly copied into the Flutter Web release artifact.
RUNTIME_HTML_FILES = (ROOT / "certificate.html",)
DOCKERFILE = ROOT / "Dockerfile"

REMOTE_HTML_RESOURCE = re.compile(
    r"<script\b[^>]*\bsrc\s*=\s*['\"](?:https?:)?//|"
    r"<link\b(?=[^>]*\brel\s*=\s*['\"](?:stylesheet|modulepreload|preload)['\"])[^>]*"
    r"\b(?:href|imagesrcset)\s*=\s*['\"](?:https?:)?//",
    re.IGNORECASE,
)
REMOTE_CSS_RESOURCE = re.compile(
    r"@import\s+(?:url\(\s*)?['\"]?(?:https?:)?//|"
    r"url\(\s*['\"]?(?:https?:)?//",
    re.IGNORECASE,
)
REMOTE_JS_MODULE = re.compile(
    r"\b(?:import|export)\s+(?:[^;]*?\s+from\s+)?['\"](?:https?:)?//|"
    r"\bimport\(\s*['\"](?:https?:)?//",
    re.IGNORECASE,
)
REMOTE_JS_EXECUTOR = re.compile(
    r"\bimportScripts\s*\(\s*['\"](?:https?:)?//|"
    r"\b(?:new\s+)?(?:Worker|SharedWorker)\s*\(\s*['\"](?:https?:)?//|"
    r"\bserviceWorker\.register\s*\(\s*['\"](?:https?:)?//|"
    r"\b(?:script|scriptElement|moduleScript)\.src\s*=\s*['\"](?:https?:)?//",
    re.IGNORECASE,
)

def validate() -> list[str]:
    errors: list[str] = []
    if not WEB_ROOT.is_dir():
        return [f"Flutter web source directory not found: {WEB_ROOT}"]

    runtime_files = set(path for path in WEB_ROOT.rglob("*") if path.is_file())
    runtime_files.update(path for path in RUNTIME_HTML_FILES if path.is_file())
    for path in sorted(runtime_files):
        if path.suffix.lower() not in {".html", ".css", ".js", ".mjs"}:
            continue
        try:
            content = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            errors.append(f"{path.relative_to(ROOT)} is not valid UTF-8 text")
            continue
        relative = path.relative_to(ROOT)
        if path.suffix.lower() == ".html":
            if REMOTE_HTML_RESOURCE.search(content):
                errors.append(f"{relative} references a remote script or executable/style preload")
            # Inline code is runtime code too; inspect it instead of checking only src/href attributes.
            for inline_style in re.findall(r"<style\b[^>]*>(.*?)</style\s*>", content, re.IGNORECASE | re.DOTALL):
                if REMOTE_CSS_RESOURCE.search(inline_style):
                    errors.append(f"{relative} contains inline CSS that imports remote styles or assets")
            for inline_script in re.findall(r"<script\b[^>]*>(.*?)</script\s*>", content, re.IGNORECASE | re.DOTALL):
                if REMOTE_JS_MODULE.search(inline_script) or REMOTE_JS_EXECUTOR.search(inline_script):
                    errors.append(f"{relative} contains inline JavaScript that imports or loads remote executable code")
        if path.suffix.lower() == ".css" and REMOTE_CSS_RESOURCE.search(content):
            errors.append(f"{relative} imports remote CSS or assets")
        if path.suffix.lower() in {".js", ".mjs"} and (
            REMOTE_JS_MODULE.search(content) or REMOTE_JS_EXECUTOR.search(content)
        ):
            errors.append(f"{relative} imports or loads executable code from a remote origin")

    if not DOCKERFILE.is_file():
        return errors + ["Dockerfile is missing"]
    docker = DOCKERFILE.read_text(encoding="utf-8")
    stages = re.split(r"(?im)^FROM\s+", docker)
    if len(stages) < 3 or not stages[-1].lower().startswith("mcr.microsoft.com/dotnet/runtime-deps:"):
        errors.append("Final API image must use the .NET runtime-deps base image")
    final_stage = stages[-1] if len(stages) >= 2 else ""
    if re.search(r"(?im)^\s*RUN\s+.*(?:dotnet restore|dotnet publish|pip install|npm install|flutter pub get)", final_stage):
        errors.append("Production image must not install or publish packages in its runtime stage")
    if 'ENTRYPOINT ["./Academiyat.Api"]' not in final_stage:
        errors.append("Self-contained API must start its bundled executable")
    if "--self-contained true" not in docker or "--runtime linux-x64" not in docker:
        errors.append("API publish must target linux-x64 and be self-contained")
    return errors

if __name__ == "__main__":
    problems = validate()
    if problems:
        print("\n".join(f"ERROR: {item}" for item in problems), file=sys.stderr)
        raise SystemExit(1)
    print("Runtime dependency policy passed for checked web source files and production API image.")
