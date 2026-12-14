# MY ACADEMY standalone demo builds

The demo entry point is `lib/main_demo.dart`. It opens the guest role selector immediately and uses synthetic in-memory data; it does not require an account or call the API.

## Windows desktop (run from PowerShell)

Prerequisites:
- Flutter stable SDK (Dart 3.6 or newer) on `PATH`.
- Visual Studio 2022 with the **Desktop development with C++** workload and Windows 10/11 SDK.

Run:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\build_my_academy_demo_windows.ps1
```

Output: `dist\my-academy-demo-windows-x64.zip`. Extract the whole archive and run the included EXE; do not separate the EXE from its DLLs or data folders.

## Android APK (run from PowerShell)

Prerequisites:
- Flutter stable SDK on `PATH`.
- Android SDK and accepted Android licenses (`flutter doctor --android-licenses`).

Run:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\build_my_academy_demo_android.ps1
```

Output: `dist\my-academy-demo-android.apk`. Copy it to the device and install it. The device may ask to allow installation from that file source.

Both scripts run the focused demo widget tests and static analysis before building. To skip the widget tests only (not analysis), pass `-SkipTests`.

## Manual commands

From `frontend/academiyat_app`:

```powershell
flutter pub get
flutter test test/screens/guest_workspace_preview_page_test.dart
flutter analyze lib/main_demo.dart lib/screens/catalogue/guest_workspace_preview_page.dart test/screens/guest_workspace_preview_page_test.dart
flutter build windows --release -t lib/main_demo.dart
flutter build apk --release -t lib/main_demo.dart
flutter build web --release --base-href ./ -t lib/main_demo.dart
```

The preview is a demonstration, not the production multi-user application. Registration and payment interactions in this preview are local simulations and never create server records. The production API, payment-provider verification, and account-based authorization must be configured and tested separately before a production release.
