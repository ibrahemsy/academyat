#!/usr/bin/env bash
set -euo pipefail

manifest="android/app/src/debug/AndroidManifest.xml"
mkdir -p "$(dirname "$manifest")"

cat > "$manifest" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- Local HTTP is permitted only in the debug QA variant. Release builds stay HTTPS-only. -->
    <application android:usesCleartextTraffic="true" />
</manifest>
XML

echo "Configured cleartext HTTP for the Android debug QA variant only."
