#!/usr/bin/env bash
set -euo pipefail

validator="$(dirname "$0")/validate-release-bundle.sh"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT

mkdir -p "$fixture/web" "$fixture/windows" "$fixture/android" "$fixture/api/Migrations" \
  "$fixture/content" "$fixture/nginx"

for file in \
  web/index.html web/certificate.html windows/academiyat_app.exe android/app-debug.apk \
  api/Academiyat.Api.dll api/Migrations/001_initial.sql \
  docker-compose.release.yml Dockerfile.release .env.example \
  start-academiyat-windows.ps1 nginx/default.conf README.md BUILD-MANIFEST.txt \
  content/catalog.json; do
  printf 'fixture\n' > "$fixture/$file"
done

bash "$validator" "$fixture" >/dev/null

printf 'must never ship\n' > "$fixture/.env"
if bash "$validator" "$fixture" >/dev/null 2>&1; then
  echo "Validator accepted a private .env file." >&2
  exit 1
fi
rm "$fixture/.env"

rm "$fixture/windows/academiyat_app.exe"
if bash "$validator" "$fixture" >/dev/null 2>&1; then
  echo "Validator accepted a bundle without the Windows executable." >&2
  exit 1
fi

echo "Release bundle validator tests passed."
