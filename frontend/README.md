# Flutter client

The Flutter application is in `academiyat_app/`. It provides responsive Arabic RTL navigation for basic, secondary, university and professional education.

## Implemented

- Connects to the ASP.NET Core API using `ACADEMIYAT_API_URL`.
- Loads the lightweight catalogue first.
- Opens one course document when a course is selected.
- Loads only the selected level JSON when a level is opened.
- Shows lesson text/code blocks and assessment summaries.
- Includes loading, connection-error and retry states.
- Includes email/password login, stores access tokens using platform secure storage, loads the signed-in profile and supports password change.
- Filters the course list by basic, secondary, university and professional education stage.

## Run

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --dart-define=ACADEMIYAT_API_URL=http://localhost:5000
```

Use the actual API URL for your environment. No Supabase client dependency is included. The client must never connect directly to tenant databases or object storage using privileged credentials.

## Still pending

Role-aware navigation and admin screens, student registration/approval UI, course/lesson/assessment editor UI (the first protected authoring APIs now exist), assessment taking and grading, protected media player, PDF viewer, Google Meet session UI, offline sync and production accessibility/performance testing.
