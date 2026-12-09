#!/usr/bin/env python3
"""Scan the actual Flutter Web release bundle for remotely loaded executable code or styles."""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

REMOTE_HTML = re.compile(
    r"<script\\b[^>]*\\bsrc\\s*=\\s*['\\\"](?:https?:)?//|"
    r"<link\\b(?=[^>]*\\brel\\s*=\\s*['\\\"](?:stylesheet|modulepreload|preload)['\\\"])[^>]*"
    r"\\b(?:href|imagesrcset)\\s*=\\s*['\\\"](?:https?:)?//",
    re.IGNORECASE,
)
REMOTE_CSS = re.compile(
    r"@import\\s+(?:url\\(\\s*)?['\\\"]?(?:https?:)?//|"
    r"url\\(\\s*['\\\"]?(?:https?:)?//",
    re.IGNORECASE,
)
REMOTE_JS = re.compile(
    r"\\b(?:import|export)\\s+(?:[^;]*?\\s+from\\s+)?['\\\"](?:https?:)?//|"
    r"\\bimport\\(\\s*['\\\"](?:https?:)?//|"
    r"\\bimportScripts\\s*\\(\\s*['\\\"](?:https?:)?//|"
    r"\\b(?:new\\s+)?(?:Worker|SharedWorker)\\s*\\(\\s*['\\\"](?:https?:)?//|"
    r"\\bserviceWorker\\.register\\s*\\(\\s*['\\\"](?:https?:)?//|"
    r"\\.src\\s*=\\s*['\\\"](?:https?:)?//",
    re.IGNORECASE,
)

def scan_bundle(root: Path) -> list[str]:
    if not root.is_dir():
        return [f"Web release bundle directory does not exist: {root}"]
    errors: list[str] = []
    scanned = 0
    for path in sorted(p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in {".html", ".js", ".mjs", ".css"}):
        try:
            content = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            errors.append(f"{path}: cannot inspect text asset ({exc})")
            continue
        scanned += 1
        rel = path.relative_to(root)
        suffix = path.suffix.lower()
        if suffix == ".html" and REMOTE_HTML.search(content):
            errors.append(f"{rel}: remote script or executable/style preload")
        if suffix == ".css" and REMOTE_CSS.search(content):
            errors.append(f"{rel}: remote stylesheet import or remote CSS asset")
        if suffix in {".js", ".mjs"} and REMOTE_JS.search(content):
            errors.append(f"{rel}: remote executable module, worker, or dynamic script")
        if suffix == ".html":
            for inline in re.findall(r"<script\\b[^>]*>(.*?)</script\\s*>", content, re.IGNORECASE | re.DOTALL):
                if REMOTE_JS.search(inline):
                    errors.append(f"{rel}: inline script loads remote executable code")
            for inline in re.findall(r"<style\\b[^>]*>(.*?)</style\\s*>", content, re.IGNORECASE | re.DOTALL):
                if REMOTE_CSS.search(inline):
                    errors.append(f"{rel}: inline style loads remote CSS or assets")
    if scanned == 0:
        errors.append(f"No HTML, JavaScript, or CSS assets found in release bundle: {root}")
    return errors

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path, help="Flutter Web build output directory")
    args = parser.parse_args()
    errors = scan_bundle(args.bundle)
    if errors:
        print("\\n".join(f"ERROR: {item}" for item in errors), file=sys.stderr)
        return 1
    print(f"Built-in runtime policy passed for the generated Web bundle: {args.bundle}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
