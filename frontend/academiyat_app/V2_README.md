# Academiyat Flutter client — structured v2

Parallel cleaner structure extracted from the monolithic `lib/main.dart` for comparison and gradual migration.

## Run v2

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -t lib/main_v2.dart --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

Release builds require HTTPS:

```sh
flutter run -t lib/main_v2.dart --release --dart-define=ACADEMIYAT_API_URL=https://your-api-host
```

## Layout

```
lib/
  main.dart                 # original monolithic app (keep for comparison)
  main_v2.dart              # v2 entry point
  core/api_config.dart
  models/                   # academy, catalogue, pricing
  services/                 # auth, catalogue, checkout
  screens/
    auth/
    catalogue/              # home, course detail, levels, level detail, assessment
    student/                # learning dashboard
    instructor/             # workspace, content editor
    creator/                # creator workspace
    admin/                  # academy workspace, admin dashboard, payment orders
```

## Implemented flows (v2)

- Auth: login, student register, token storage, logout
- Catalogue: list, search, filter by stage/academy
- Course detail: free enroll or manual payment request (idempotent)
- Levels & lessons browser; mark lesson complete when enrolled
- Student dashboard: enrollments, progress, certificates
- Assessment: load questions, answer, submit
- Instructor workspace + level JSON editor
- Creator workspace (slug)
- Academy memberships + manual payment order review
- Super-admin style: create academy, create free course

## Not yet fully ported from main.dart

- Full lesson media player / PDF viewer parity
- Rich visual lesson block editor (beyond JSON)
- Live Google Meet provisioning UI
- Offline sync, refresh-token rotation UI
- Full CI green builds for all platforms

Use `main.dart` for any screen still only present in the monolith until it is extracted.
