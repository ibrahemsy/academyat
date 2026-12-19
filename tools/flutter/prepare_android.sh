#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="$ROOT/frontend/academiyat_app"

if ! command -v flutter >/dev/null 2>&1; then
  echo "Flutter SDK is required. Install Flutter stable and add flutter to PATH." >&2
  exit 1
fi

cd "$APP"
flutter create --platforms=android --project-name academiyat_app --org com.academiyat .
flutter pub get

echo "Android project files generated in: $APP/android"
echo "Run: flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://YOUR_API_HOST"
