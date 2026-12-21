#!/usr/bin/env python3
"""Raise the Android app and every generated plugin module to the required compile SDK."""
from __future__ import annotations

import re
import sys
from pathlib import Path

MIN_COMPILE_SDK = 36
KOTLIN_COMPILE_SDK = re.compile(
    r"(?m)^(?P<prefix>[ \t]*compileSdk[ \t]*=[ \t]*)"
    r"(?P<value>flutter\.compileSdkVersion|[0-9]+)"
    r"(?P<suffix>[ \t]*(?://.*)?)$"
)
GROOVY_COMPILE_SDK = re.compile(
    r"(?m)^(?P<prefix>[ \t]*compileSdkVersion[ \t]+)"
    r"(?P<value>flutter\.compileSdkVersion|[0-9]+)"
    r"(?P<suffix>[ \t]*(?://.*)?)$"
)
ALL_MODULES_MARKER = "// Academiyat: enforce Android compileSdk for all modules"

KOTLIN_ALL_MODULES_OVERRIDE = f'''{ALL_MODULES_MARKER}
subprojects {{
    afterEvaluate {{
        val androidExtension = extensions.findByName("android")
        if (androidExtension != null) {{
            val methods = androidExtension.javaClass.methods
            val getter = methods.firstOrNull {{ method ->
                method.name in listOf("getCompileSdkVersion", "getCompileSdk") &&
                    method.parameterCount == 0
            }}
            val currentValue = getter?.invoke(androidExtension)?.toString()
            val currentApi = currentValue?.let {{ value ->
                Regex("(?:android-)?([0-9]+)").find(value)?.groupValues?.get(1)?.toIntOrNull()
            }}
            if (currentApi == null || currentApi < {MIN_COMPILE_SDK}) {{
                val setter = methods.firstOrNull {{ method ->
                    method.name in listOf("compileSdkVersion", "setCompileSdkVersion", "compileSdk", "setCompileSdk") &&
                        method.parameterCount == 1 &&
                        method.parameterTypes[0] == Int::class.javaPrimitiveType
                }} ?: throw GradleException(
                    "Unable to set compileSdk on Android module ${{project.path}}; update the Gradle compatibility helper."
                )
                setter.invoke(androidExtension, {MIN_COMPILE_SDK})
            }}
        }}
    }}
}}
'''

GROOVY_ALL_MODULES_OVERRIDE = f'''{ALL_MODULES_MARKER}
subprojects {{
    afterEvaluate {{ project ->
        def androidExtension = project.extensions.findByName('android')
        if (androidExtension != null) {{
            def methods = androidExtension.class.methods
            def getter = methods.find {{ method ->
                ['getCompileSdkVersion', 'getCompileSdk'].contains(method.name) && method.parameterCount == 0
            }}
            def currentValue = getter == null ? null : getter.invoke(androidExtension)?.toString()
            def currentMatch = currentValue == null ? null : (currentValue =~ /(?:android-)?([0-9]+)/)
            def currentApi = currentMatch != null && currentMatch.find() ? currentMatch.group(1).toInteger() : null
            if (currentApi == null || currentApi < {MIN_COMPILE_SDK}) {{
                def setter = methods.find {{ method ->
                    ['compileSdkVersion', 'setCompileSdkVersion', 'compileSdk', 'setCompileSdk'].contains(method.name) &&
                        method.parameterCount == 1 &&
                        method.parameterTypes[0] == Integer.TYPE
                }}
                if (setter == null) {{
                    throw new GradleException("Unable to set compileSdk on Android module ${{project.path}}; update the Gradle compatibility helper.")
                }}
                setter.invoke(androidExtension, {MIN_COMPILE_SDK})
            }}
        }}
    }}
}}
'''


def update_compile_sdk(source: str, minimum: int = MIN_COMPILE_SDK) -> tuple[str, bool]:
    """Return app Gradle source with compileSdk at least minimum, or raise on unknown templates."""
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


def update_all_modules_compile_sdk(source: str, kotlin_dsl: bool = True) -> tuple[str, bool]:
    """Ensure every Android app/plugin module uses at least API 36.

    The generated Flutter root Gradle template evaluates :app before other modules.
    The override is inserted immediately before that evaluation-order block so its
    afterEvaluate callbacks are registered before plugin modules are evaluated.
    """
    if ALL_MODULES_MARKER in source:
        return source, False

    evaluation = re.search(
        r'''project\.evaluationDependsOn\(\s*["']?:app["']?\s*\)''', source
    )
    if evaluation is None:
        raise ValueError(
            "Expected the generated Android root Gradle evaluationDependsOn(':app') block; "
            "refusing to patch an unknown Gradle template."
        )

    subprojects_blocks = list(
        re.finditer(r"(?m)^[ \t]*subprojects[ \t]*\{[ \t]*$", source[:evaluation.start()])
    )
    if not subprojects_blocks:
        raise ValueError(
            "Could not locate the root subprojects block before evaluationDependsOn(':app')."
        )

    insertion = subprojects_blocks[-1].start()
    snippet = KOTLIN_ALL_MODULES_OVERRIDE if kotlin_dsl else GROOVY_ALL_MODULES_OVERRIDE
    updated = source[:insertion] + snippet + "\n" + source[insertion:]
    return updated, True


def configure_android_compile_sdk(project_dir: Path = Path("android")) -> tuple[Path, Path]:
    app_dir = project_dir / "app"
    app_gradle = next(
        (candidate for candidate in (
            app_dir / "build.gradle.kts",
            app_dir / "build.gradle",
        ) if candidate.is_file()),
        None,
    )
    root_gradle = next(
        (candidate for candidate in (
            project_dir / "build.gradle.kts",
            project_dir / "build.gradle",
        ) if candidate.is_file()),
        None,
    )
    if app_gradle is None:
        raise FileNotFoundError(
            "Generated Android app Gradle file was not found "
            "(expected app/build.gradle.kts or app/build.gradle)."
        )
    if root_gradle is None:
        raise FileNotFoundError(
            "Generated Android root Gradle file was not found "
            "(expected build.gradle.kts or build.gradle)."
        )

    app_source = app_gradle.read_text(encoding="utf-8")
    updated_app, app_changed = update_compile_sdk(app_source)
    root_source = root_gradle.read_text(encoding="utf-8")
    updated_root, root_changed = update_all_modules_compile_sdk(
        root_source, kotlin_dsl=root_gradle.suffix == ".kts"
    )

    if app_changed:
        app_gradle.write_text(updated_app, encoding="utf-8")
    if root_changed:
        root_gradle.write_text(updated_root, encoding="utf-8")

    print(
        f"Android app compileSdk verified at API {MIN_COMPILE_SDK} or later: {app_gradle}"
    )
    print(
        f"Android app/plugin modules compileSdk override configured: {root_gradle}"
    )
    return app_gradle, root_gradle


if __name__ == "__main__":
    try:
        configure_android_compile_sdk()
    except (OSError, ValueError) as error:
        print(f"Android compileSdk configuration failed: {error}", file=sys.stderr)
        raise SystemExit(1)
