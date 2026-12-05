# Flutter client source of truth

The supported Flutter application in this repository is:

`frontend/academiyat_app/`

The repository root is not a second Flutter or Android application. The old root-level `pubspec.yaml`, analysis options, and Gradle starter files had no matching root `lib/`, `assets/`, or Android project source tree. They were removed to prevent Flutter tooling and contributors from mistaking the legacy scaffold for the supported app.

## Commands

Run Flutter commands from the application directory:

```sh
cd frontend/academiyat_app
flutter pub get
flutter analyze
flutter test
flutter run
```

Legacy HTML prototypes and imported source material remain preserved separately. This cleanup does not delete their content.
