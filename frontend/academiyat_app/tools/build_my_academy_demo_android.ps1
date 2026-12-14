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

    Write-Host "== MY ACADEMY: preparing standalone Android demo ==" -ForegroundColor Cyan
    flutter create --platforms=android --project-name academiyat_app --org com.myacademy .
    if ($LASTEXITCODE -ne 0) { throw "Flutter Android project generation failed." }

    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw "Flutter dependency resolution failed." }

    if (-not $SkipTests) {
        flutter test test/screens/guest_workspace_preview_page_test.dart test/screens/platform_ui_catalog_page_test.dart test/screens/forgot_password_page_test.dart
        if ($LASTEXITCODE -ne 0) { throw "Demo widget tests failed." }
    }

    flutter analyze lib/main_demo.dart lib/screens/catalogue/home_page.dart lib/screens/catalogue/guest_workspace_preview_page.dart lib/screens/auth/auth_page.dart lib/screens/catalogue/platform_ui_catalog_page.dart lib/screens/auth/forgot_password_page.dart test/screens/guest_workspace_preview_page_test.dart test/screens/platform_ui_catalog_page_test.dart test/screens/forgot_password_page_test.dart
    if ($LASTEXITCODE -ne 0) { throw "Flutter analysis failed." }

    flutter build apk --release -t lib/main_demo.dart
    if ($LASTEXITCODE -ne 0) { throw "Android release build failed." }

    $BuiltApk = Join-Path $AppRoot "build\app\outputs\flutter-apk\app-release.apk"
    if (-not (Test-Path $BuiltApk)) { throw "The release APK was not generated." }

    $DistDir = Join-Path $AppRoot "dist"
    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $Apk = Join-Path $DistDir "my-academy-demo-android.apk"
    Copy-Item $BuiltApk $Apk -Force

    Write-Host ""
    Write-Host "Build completed: $Apk" -ForegroundColor Green
    Write-Host "Copy the APK to an Android device and install it. This is a local demo with synthetic data."
}
finally {
    Pop-Location
}
