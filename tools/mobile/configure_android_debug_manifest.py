from pathlib import Path
import re

# Android 6.0 Marshmallow is API level 23. Flutter 3.32.x is pinned in CI because
# Flutter 3.35+ requires API 24 and is retained to support Android 6 devices.
MIN_ANDROID_API = 23
gradle_files = (
    Path("android/app/build.gradle.kts"),
    Path("android/app/build.gradle"),
)
existing = [path for path in gradle_files if path.is_file()]
if len(existing) != 1:
    raise SystemExit(
        "Expected exactly one generated Android app Gradle file "
        "(build.gradle.kts or build.gradle); found: "
        + ", ".join(str(path) for path in existing)
    )

gradle_file = existing[0]
gradle = gradle_file.read_text(encoding="utf-8")
patterns = (
    re.compile(r"(?m)^(\s*)minSdk\s*=\s*[^\n]+$"),
    re.compile(r"(?m)^(\s*)minSdkVersion\s+[^\n]+$"),
    re.compile(r"(?m)^(\s*)minSdkVersion\s*=\s*[^\n]+$"),
)
matches = [(pattern, list(pattern.finditer(gradle))) for pattern in patterns]
count = sum(len(found) for _, found in matches)
if count != 1:
    raise SystemExit(
        f"Expected one app minSdk declaration in {gradle_file}; found {count}. "
        "Refusing to build with an unknown Android minimum."
    )

for pattern, found in matches:
    if found:
        gradle = pattern.sub(
            lambda match: f"{match.group(1)}"
            + (
                f"minSdk = {MIN_ANDROID_API}"
                if "minSdk =" in match.group(0)
                else f"minSdkVersion {MIN_ANDROID_API}"
                if "minSdkVersion " in match.group(0)
                else f"minSdkVersion = {MIN_ANDROID_API}"
            ),
            gradle,
            count=1,
        )
        break

# Verify the generated app module now explicitly targets API 23.
if not re.search(
    r"(?m)^\s*(?:minSdk\s*=\s*23|minSdkVersion\s+(?:=\s*)?23)\s*$",
    gradle,
):
    raise SystemExit("Failed to enforce Android minSdk 23 (Android 6.0).")

gradle_file.write_text(gradle, encoding="utf-8")

# This overlay applies to debug builds only. Release builds must use HTTPS.
manifest = Path("android/app/src/debug/AndroidManifest.xml")
manifest.parent.mkdir(parents=True, exist_ok=True)
manifest.write_text(
    "\n".join(
        [
            '<manifest xmlns:android="http://schemas.android.com/apk/res/android">',
            '    <uses-permission android:name="android.permission.INTERNET" />',
            '    <application android:usesCleartextTraffic="true" />',
            '</manifest>',
            '',
        ]
    ),
    encoding="utf-8",
)
print(f"Configured Android minSdk={MIN_ANDROID_API} (Android 6.0+) in {gradle_file}")
print(f"Configured local HTTP access for Android debug builds: {manifest}")
