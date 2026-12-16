# Academiyat Flutter — structured v2

Parallel client extracted from monolithic `lib/main.dart` for comparison and migration.

## Run

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -t lib/main_v2.dart --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

Release requires HTTPS API URL.

## Structure

```
lib/
  main.dart / main_v2.dart
  core/api_config.dart
  models/ services/
  screens/
    auth/
    catalogue/     # home, course, levels, level detail, video, pdf, assessment, live sessions
    student/       # learning dashboard, orders
    instructor/    # workspace, visual editor, JSON editor, student progress
    creator/       # workspace, earnings
    institution/   # institution workspace
    admin/         # academy tools, memberships, payment review, admin dashboard
```

## Working flows

- Auth + optional refresh token (`/api/v1/auth/refresh`)
- Catalogue search/filter → course detail → free enroll or manual payment
- Levels → lessons (video/PDF) → assessments → progress → certificates
- Instructor: course tools, visual level editor, student progress
- Academy admin: members, payment order review
- Super-admin style: create academy, free/paid course
- Creator workspace + commissions/payouts UI (when API live)
- Live sessions list + open Meet link

## Still incomplete (server or deep client work)

- In-app PDF renderer (currently external open)
- Drag-and-drop multi-block lesson designer
- Google Meet **creation** from app (Calendar integration on API)
- Full offline sync
- Electronic payment gateways (schema exists; endpoints partial)
- CI green builds for Windows/Web/Android/iOS packages

Keep `main.dart` for any screen not yet ported.
