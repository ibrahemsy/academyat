#!/usr/bin/env python3
"""Fail CI when the shipped web shell or production container fetches code at runtime."""
from __future__ import annotations
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WEB_ROOT = ROOT / "frontend" / "academiyat_app" / "web"
DOCKERFILE = ROOT / "Dockerfile"
REMOTE_CODE = re.compile(
    r"<script\b[^>]*\bsrc\s*=\s*['\"]https?://|"
    r"<link\b(?=[^>]*\brel\s*=\s*['\"]stylesheet['\"])[^>]*"
    r"\bhref\s*=\s*['\"]https?://",
    re.IGNORECASE,
)

def validate() -> list[str]:
    errors: list[str] = []
    if not WEB_ROOT.is_dir():
        return [f"Flutter web source directory not found: {WEB_ROOT}"]
    for path in sorted(WEB_ROOT.rglob("*.html")):
        if REMOTE_CODE.search(path.read_text(encoding="utf-8")):
            errors.append(f"{path.relative_to(ROOT)} loads a remote script or stylesheet")
    if not DOCKERFILE.is_file():
        return errors + ["Dockerfile is missing"]
    docker = DOCKERFILE.read_text(encoding="utf-8")
    stages = re.split(r"(?im)^FROM\s+", docker)
    if len(stages) < 3 or not stages[-1].lower().startswith("mcr.microsoft.com/dotnet/runtime-deps:"):
        errors.append("Final API image must use the .NET runtime-deps base image")
    final_stage = stages[-1] if len(stages) >= 2 else ""
    if "dotnet restore" in final_stage or "dotnet publish" in final_stage:
        errors.append("Production image must not restore or publish packages")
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
    print("Runtime dependency policy passed: no remote web scripts/styles; API image is self-contained.")
