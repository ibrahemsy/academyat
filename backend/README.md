# Academiyat API

ASP.NET Core / C# API on .NET 10. PostgreSQL is the operational store. Curriculum documents remain separate JSON files (one per course and one per level); the client never receives database credentials or privileged storage access.

## Implemented endpoints

### Public curriculum
- `GET /health/live` — process liveness.
- `GET /api/v1/health/ready` — readiness and database configuration state.
- `GET /api/v1/catalog/courses` — lightweight academy/course catalogue.
- `GET /api/v1/academies/{academyId}/courses/{courseId}` — one course document.
- `GET /api/v1/academies/{academyId}/courses/{courseId}/levels/{levelId}` — one level document.

Only published/public documents are returned outside Development. Development mode can preview drafts and private curriculum for local authoring.

### Accounts
- `POST /api/v1/auth/register` — creates a Student account and academy membership; public registration is disabled by default. Academy policies support direct activation, admin approval or invite-only.
- `POST /api/v1/auth/login` — verifies a password and issues a short-lived (30 minute) signed Bearer token.
- `GET /api/v1/auth/me` — authenticated account profile.
- `POST /api/v1/auth/change-password` — verifies the current password before changing it.
- `POST /api/v1/learning/enrollments` — enrols an active Student member in a published course.
- `PUT /api/v1/learning/enrollments/{enrollmentId}/progress` — saves progress only for that user's matching active enrolment.
- `POST /api/v1/learning/enrollments/{enrollmentId}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts` — grades a published level assessment server-side and stores the versioned attempt.
- `POST /api/v1/auth/change-password` — verifies the current password before changing it.
- `POST /api/v1/admin/academies` — creates an academy, stage and registration policy (SuperAdmin only).
- `POST /api/v1/admin/users` — provisions an account and academy-scoped role in one database transaction (SuperAdmin only).
- `PUT /api/v1/admin/academies/{academyId}/members` and `GET .../members` — assigns and lists academy memberships (SuperAdmin only).
- `POST /api/v1/admin/users` — creates a student account and academy membership in one transaction (SuperAdmin only).
- `POST /api/v1/admin/academies/{academyId}/courses` and `POST .../courses/{courseId}/levels` — creates draft curriculum documents.
- `PUT /api/v1/admin/academies/{academyId}/courses/{courseId}` and level/lesson/assessment routes — version-checked content editing.
- `POST .../levels/{levelId}/lessons` — inserts a lesson before/after an anchor or at the end of a unit.

Registration/login are rate-limited. Passwords are stored using ASP.NET Core's adaptive PasswordHasher, never as plain text. Repeated failed logins trigger a temporary account lock. Public registration cannot choose a role. Global roles are constrained to Student, Instructor, AcademyAdmin and SuperAdmin. The bootstrap SuperAdmin is created only from server environment variables and only if that email does not already exist.

### Operational PostgreSQL tables

The API initializes the first schema idempotently at startup:
- `academy_users` — global identity and role.
- `academies` and `academy_memberships` — tenant membership and scoped roles.
- `course_enrollments` — enrolments.
- `lesson_progress` — learner progress and playback position.
- `assessment_attempts` — versioned assessment attempts and submitted answers.
- `academy_audit_events` — records privileged academy and content changes.

Academy admins and instructors are authorized against active tenant memberships, not user-supplied role fields. Academy admins can manage their own academy members and create courses/levels; instructors can edit lessons and assessments in their own academy. SuperAdmin can access all academies. The membership foreign key prevents a learner enrolment from existing outside an academy membership. Assessment answers are graded on the server; correct-answer keys, reviewer notes and private meeting references are removed from public JSON responses. Privileged academy and content actions are written to `academy_audit_events`. Database backups and managed PostgreSQL availability remain deployment responsibilities.

## Configuration

Set environment variables; do not commit secrets:

```sh
ConnectionStrings__Academiyat="Host=localhost;Port=5432;Database=academiyat;Username=academiyat;Password=CHANGE_ME"
Auth__SigningKey="GENERATE_A_RANDOM_SECRET_AT_LEAST_32_BYTES"
Auth__Issuer="academiyat"
Auth__Audience="academiyat-clients"
Auth__AllowPublicRegistration="false"
BootstrapAdmin__Email="admin@example.org"
BootstrapAdmin__Password="USE_A_UNIQUE_PASSWORD_OF_AT_LEAST_12_CHARACTERS"
```

For a first local bootstrap, set `BootstrapAdmin__Email` and `BootstrapAdmin__Password` in the shell/secret store before starting the API. The bootstrap password is never committed. If an account with that email already exists, the API does not reset its password or elevate its role.

The signing key must be stable across API instances and restarts. Development generates an ephemeral key if none is configured, so development tokens are invalidated when the API restarts. Production refuses to start without a configured key.

Public registration remains disabled until email delivery, verification and abuse controls are configured. Enable only with `Auth__AllowPublicRegistration=true`. With registration enabled, an academy in `open` mode activates the student membership immediately, `approval` creates a pending membership, and `invite_only` rejects public sign-up. Pending students can authenticate but cannot enrol until an academy admin activates their membership.

## Run locally

1. Start PostgreSQL and create an empty database named `academiyat`.
2. Configure the environment variables above.
3. Convert the imported curriculum to the split file structure:

```sh
python tools/content/import_legacy_curriculum.py
```

4. Start the API:

```sh
dotnet run --project backend/Academiyat.Api
```

5. In another terminal, run Flutter:

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --dart-define=ACADEMIYAT_API_URL=http://localhost:5000
```

The local launch profile sets `ASPNETCORE_ENVIRONMENT=Development`, allowing draft preview only on the development API.

## Security and remaining work

The current identity foundation does not yet include email verification delivery, refresh-token rotation/revocation, password reset, per-academy authorization handlers for academy admins/instructors, audit log UI, protected media delivery, Google Meet OAuth/session provisioning, or payment processing. Content-file editing currently uses process-local locks and is suitable for a single API writer only; move authoring storage to a versioned shared object store or database transaction before running multiple API writers. Do not treat those features as implemented until their APIs and tests are merged. Never expose draft documents or private assets through a production endpoint.
