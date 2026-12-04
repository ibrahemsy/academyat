# Flutter client

The unified Flutter client lives in `academiyat_app/`. It is a responsive starter shell with Arabic RTL navigation for basic, secondary, university and professional education.

## Current status
This is a UI foundation only. Authentication, API repository, course/lesson editor, assessments, media player, PDF viewer, Google Meet session UI and offline sync are not implemented yet.

## Run
```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome
```

No Supabase client dependency is included. The client must call the ASP.NET Core API; it must never connect directly to tenant databases or object storage using privileged credentials.
