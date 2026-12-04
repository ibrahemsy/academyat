# Backend

ASP.NET Core / C# API on .NET 10. The client has no direct database or privileged storage access and no Supabase SDK is used.

## Implemented API surface

- `GET /health/live` — process liveness.
- `GET /api/v1/health/ready` — API readiness.
- `GET /api/v1/catalog/courses` — lightweight academy/course catalogue. Only entries marked both `published` and `public` are returned.
- `GET /api/v1/academies/{academyId}/courses/{courseId}` — one public course document.
- `GET /api/v1/academies/{academyId}/courses/{courseId}/levels/{levelId}` — one published level document.

The content reader resolves documents beneath `content/academies`, validates path identifiers, parses JSON before returning it, and does not expose draft/private documents through public routes. Each course and level remains a separate file so clients can load only the selected document.

## Not production-complete yet

Authentication, tenant membership/authorization, database-backed learner progress, instructor CRUD, revision locking, upload signing, protected video/PDF delivery, assessment attempts, payment processing and Google Meet OAuth/session creation are not implemented. Do not expose authoring routes or private assets until identity and tenant authorization are in place.

## Local run

Terminal 1:
```sh
dotnet run --project backend/Academiyat.Api
```

Terminal 2:
```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --dart-define=ACADEMIYAT_API_URL=http://localhost:5000
```

For Flutter Web development, the API allows localhost origins only while running in Development. Production origins must be explicitly listed in `Cors:AllowedOrigins`.

Configure secrets through environment variables or a secret manager. Never commit passwords, signing keys, database connection strings or Google OAuth secrets.
