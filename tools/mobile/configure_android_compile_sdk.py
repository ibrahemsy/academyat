#!/usr/bin/env python3
"""Raise the generated Android app compileSdk to the plugin-required API level."""
from __future__ import annotations

import re
import sys
from pathlib import Path

MIN_COMPILE_SDK = 36
KOTLIN_COMPILE_SDK = re.compile(
    r"(?m)^(?P<prefix>[ \\t]*compileSdk[ \\t]*=[ \\t]*)"
    r"(?P<value>flutter\\.compileSdkVersion|[0-9]+)"
    r"(?P<suffix>[ \\t]*(?://.*)?)$"
)
GROOVY_COMPILE_SDK = re.compile(
    r"(?m)^(?P<prefix>[ \\t]*compileSdkVersion[ \\t]+)"
    r"(?P<value>flutter\\.compileSdkVersion|[0-9]+)"
    r"(?P<suffix>[ \\t]*(?://.*)?)$"
)


def update_compile_sdk(source: str, minimum: int = MIN_COMPILE_SDK) -> tuple[str, bool]:
    """Return Gradle source with compileSdk at least minimum, or raise on unknown templates."""
    matches = []
    for pattern in (KOTLIN_COMPILE_SDK, GROOVY_COMPILE_SDK):
        matches.extend((pattern, match) for match in pattern.finditer(source))

    if len(matches) != 1:
        raise ValueError(
            "Expected exactly one Android compileSdk declaration; "
            f"found {len(matches)}. The generated Gradle template may have changed."
        )

    pattern, match = matches[0]
    current = match.group("value")
    if current.isdigit() and int(current) >= minimum:
        return source, False

    updated = pattern.sub(
        lambda found: found.group("prefix") + str(minimum) + found.group("suffix"),
        source,
        count=1,
    )
    return updated, updated != source


def configure_android_compile_sdk(project_dir: Path = Path("android")) -> Path:
    app_dir = project_dir / "app"
    gradle_file = next(
        (candidate for candidate in (
            app_dir / "build.gradle.kts",
            app_dir / "build.gradle",
        ) if candidate.is_file()),
        None,
    )
    if gradle_file is None:
        raise FileNotFoundError(
            "Generated Android app Gradle file was not found "
            "(expected app/build.gradle.kts or app/build.gradle)."
        )

    source = gradle_file.read_text(encoding="utf-8")
    updated, changed = update_compile_sdk(source)
    if changed:
        gradle_file.write_text(updated, encoding="utf-8")

    print(
        f"Android compileSdk verified at API {MIN_COMPILE_SDK} or later: "
        f"{gradle_file}"
    )
    return gradle_file


if __name__ == "__main__":
    try:
        configure_android_compile_sdk()
    except (OSError, ValueError) as error:
        print(f"Android compileSdk configuration failed: {error}", file=sys.stderr)
        raise SystemExit(1)
