#!/usr/bin/env bash
set -euo pipefail

bundle_root="${1:-release}"
fail() {
  printf 'Release bundle validation failed: %s\n' "$1" >&2
  exit 1
}
require_file() {
  [[ -s "$bundle_root/$1" ]] || fail "missing or empty $1"
}
require_dir() {
  [[ -d "$bundle_root/$1" ]] || fail "missing directory $1"
}

require_file "web/index.html"
require_file "web/certificate.html"
require_file "windows/academiyat_app.exe"
require_file "android/app-debug.apk"
require_file "api/Academiyat.Api.dll"
require_file "docker-compose.release.yml"
require_file "Dockerfile.release"
require_file ".env.example"
require_file "start-academiyat-windows.ps1"
require_file "nginx/default.conf"
require_file "README.md"
require_file "BUILD-MANIFEST.txt"
require_dir "content"
require_dir "api/Migrations"

migration_count="$(find "$bundle_root/api/Migrations" -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')"
[[ "$migration_count" -gt 0 ]] || fail "API publish output contains no SQL migrations"

content_count="$(find "$bundle_root/content" -type f | wc -l | tr -d ' ')"
[[ "$content_count" -gt 0 ]] || fail "curriculum content directory is empty"

if [[ -e "$bundle_root/.env" ]]; then
  fail "private .env file must not be shipped inside the release bundle"
fi

printf 'Release bundle validated successfully.\n'
printf 'Windows executable: %s\n' "$bundle_root/windows/academiyat_app.exe"
printf 'Android QA APK: %s\n' "$bundle_root/android/app-debug.apk"
printf 'API migrations: %s\n' "$migration_count"
printf 'Curriculum files: %s\n' "$content_count"
