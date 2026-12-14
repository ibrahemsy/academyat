[CmdletBinding()]
param(
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"
$AppRoot = Split-Path -Parent $PSScriptRoot
Push-Location $AppRoot
try {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "Flutter SDK was not found. Install Flutter and add flutter\bin to PATH, then reopen PowerShell."
    }

    Write-Host "== MY ACADEMY: preparing standalone Windows demo ==" -ForegroundColor Cyan
    flutter create --platforms=windows --project-name academiyat_app --org com.myacademy .
    if ($LASTEXITCODE -ne 0) { throw "Flutter Windows project generation failed." }

    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "Flutter dependency resolution failed." }

    if (-not $SkipTests) {
        flutter test test/screens/guest_workspace_preview_page_test.dart test/screens/platform_ui_catalog_page_test.dart test/screens/forgot_password_page_test.dart
        if ($LASTEXITCODE -ne 0) { throw "Demo widget tests failed." }
    }

    flutter analyze lib/main_demo.dart lib/screens/catalogue/home_page.dart lib/screens/catalogue/guest_workspace_preview_page.dart lib/screens/auth/auth_page.dart lib/screens/catalogue/platform_ui_catalog_page.dart lib/screens/auth/forgot_password_page.dart test/screens/guest_workspace_preview_page_test.dart test/screens/platform_ui_catalog_page_test.dart test/screens/forgot_password_page_test.dart
    if ($LASTEXITCODE -ne 0) { throw "Flutter analysis failed." }

    flutter build windows --release -t lib/main_demo.dart
    if ($LASTEXITCODE -ne 0) { throw "Windows release build failed." }

    $ReleaseDir = Join-Path $AppRoot "build\windows\x64\runner\Release"
    if (-not (Test-Path (Join-Path $ReleaseDir "my_academy_demo.exe"))) {
        $Exe = Get-ChildItem -Path $ReleaseDir -Filter "*.exe" -File | Select-Object -First 1
        if (-not $Exe) { throw "The Windows executable was not found in the release folder." }
    }

    $DistDir = Join-Path $AppRoot "dist"
    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $Archive = Join-Path $DistDir "my-academy-demo-windows-x64.zip"
    if (Test-Path $Archive) { Remove-Item $Archive -Force }
    Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $Archive -CompressionLevel Optimal

    Write-Host ""
    Write-Host "Build completed: $Archive" -ForegroundColor Green
    Write-Host "Extract the ZIP and run the application EXE. Keep all extracted files together."
}
finally {
    Pop-Location
}
