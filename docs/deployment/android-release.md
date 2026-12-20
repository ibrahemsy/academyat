# Android Release Build

This repository can build a release-mode APK, but a build artifact is not a production-ready signed release until the deployment endpoint and signing identity are configured.

## Minimum Android version

The Android application supports **Android 6.0 Marshmallow (API 23) and later**. CI verifies the APK's `minSdkVersion` is exactly 23; do not lower it to API 21 or 22.

## Required API endpoint

The Flutter client rejects non-HTTPS API URLs in release mode. For GitHub Actions, add a repository Actions variable:

- Name: `ACADEMIYAT_API_URL`
- Value: the HTTPS origin of the deployed Academiyat API, for example `https://api.your-domain.tld`

Do not use `localhost`, emulator bridge addresses, or a made-up `.local` hostname for a distributable build. The hostname must resolve for the intended users and present a certificate trusted by their devices.

The release workflow intentionally stops before building Web/Android release artifacts if this variable is absent or is not an HTTPS URL.

## Build locally

From the repository root:

```sh
cd frontend/academiyat_app
flutter pub get
flutter test
flutter analyze
flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://api.your-domain.tld
```

The output is:

`build/app/outputs/flutter-apk/app-release.apk`

## Signing

Do not distribute a debug-signed or unsigned candidate as the production release. Configure a private Android upload/release key in a protected CI secret store, wire it to the Android Gradle signing configuration, and keep the keystore and passwords out of Git. Verify the resulting APK signature with Android build tools before publishing.

## Built-in runtime dependency policy

Flutter/Dart packages are resolved at build time and compiled/bundled into the application. The runtime audit is enforced by `tools/mobile/verify_builtin_runtime.py`. This policy does not remove the API server requirement: accounts, permissions, enrolments, progress, and managed content still use the configured API and its database.
