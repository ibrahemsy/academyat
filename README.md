# أكاديميات | Academiyat

منصة تعليمية موحدة متعددة المراحل والمؤسسات، تجمع التعليم الأساسي والثانوي والجامعي والتدريب المهني في تجربة واحدة.

## الاتجاه التقني المعتمد
- Frontend: Flutter.
- Backend: C# / ASP.NET Core Web API على .NET 10.
- Content authoring/import: versioned JSON + JSON Schema.
- Operational data: relational database behind the .NET API; database-per-institution is the target isolation model.
- Media: private object storage, transcoding and signed playback.
- Live online sessions: Google Meet integration through an authorized Google Calendar/Meet connection.
- No Supabase SDK or direct Supabase database connection in the new Flutter client or .NET API.

## Project layout
- `frontend/academiyat_app/`: Flutter app foundation (responsive, Arabic RTL).
- `backend/Academiyat.Api/`: ASP.NET Core API foundation.
- `content/catalog/`: course catalogue and academic-stage taxonomy.
- `content/catalog/imported/`: imported curricula preserved as drafts with provenance.
- `content/schemas/`: JSON content contracts.
- `content/examples/`: sample course, live session and media manifest JSON.
- `docs/architecture/`: platform, content, media and tenant architecture.
- `docs/migration/`: safe legacy data export plan.

## Run the foundations

### Flutter
```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome
```

### .NET API
```sh
dotnet run --project backend/Academiyat.Api
```

The API currently exposes health endpoints and a public catalogue index only. Authentication, tenant routing, persistent database access, admin CRUD, assessments, media uploads and Google integration are not complete.

## Content editing rules
- Authorized platform admins can create global academies and courses.
- Institution admins manage their own institution catalogue.
- Trainers edit assigned courses, lessons and assessments.
- Lesson insertion uses a selected anchor lesson and a before/after operation handled atomically by the backend.
- Published content and exams are versioned; student attempts retain the exact assessment revision.
- JSON files contain educational text and metadata. Large video/PDF files stay in private object storage and are referenced by asset IDs.

## Supabase legacy note
Existing HTML pages and `supabase-config.js` are legacy code and still contain Supabase references. They are not part of the new Flutter/.NET runtime. They are being retained temporarily so existing content and workflows are not destroyed before their replacements and a verified data export exist. The old project must not be deleted or paused until migration is validated and separately approved.

The currently connected Supabase account exposes only project `cqqibuobtfgoxavskrjp`; it does not expose the previously identified Academy project `dgeohwxzleznygmfjfdq`. Do not export unrelated data.

## Status
This branch is a foundation, not a production-ready release. Imported courses remain drafts pending academic, editorial and rights review. CI was triggered but its jobs failed before any visible job steps; the failure reason could not be retrieved from the available GitHub logs. Local Flutter/.NET builds have not yet been run in this environment.

Development branch: `feature/platform-multitenant-foundation`.

Draft PR: https://github.com/ibrahemsy/academyat/pull/1
