# Course and level JSON content architecture

## Decision

Course content is stored as small, independently versioned JSON documents. Each course has one course manifest and each level has its own JSON document. The catalogue is a lightweight discovery index only; it must not embed full lesson bodies, question banks, PDF metadata, or video metadata.

## Layout

```
content/
  catalog/
    courses.json                 # lightweight paginated discovery index
  courses/
    <course-id>/
      course.json                # course metadata + ordered level references
      levels/
        <level-id>.json          # one level's units, lessons, assessments and media refs
```

## Course document

Contains stable ID, localized title/description, academic stage, subject/specialty, delivery mode, publication state, level references, content version, timestamps, provenance, and licensing. The course document must remain small.

## Level document

Contains stable level ID and course ID, localized metadata, ordered units, ordered lessons, assessment references/content, video/PDF asset references, prerequisites, version and publication state. Keep lesson content and assessments editable by authorized instructors and administrators. Published changes create a new immutable version; never silently overwrite content already used in a graded attempt.

## Ordering and insertion

Every lesson has a stable ID and an integer `position` (sparse ordering, e.g. 1000, 2000, 3000). Instructor/editor API accepts:
- `beforeLessonId`
- `afterLessonId`
- or `append=true`

Exactly one placement instruction is accepted. The server validates the target belongs to the same level, assigns a position, and rebalances positions transactionally only when needed. Clients never write ordering directly. Concurrent edits use optimistic concurrency with `expectedVersion` / ETag; stale writes return HTTP 409 with the current version.

## Assessments

Question banks, questions, answer keys, scoring rules, pass thresholds, attempts and feedback are versioned. Instructors can edit drafts; published assessments require a new version. Correct answers and scoring secrets are never sent to the learner before submission. Server-side grading is authoritative.

## Media and live sessions

Video and PDF binaries are stored in private object storage/CDN, not embedded as base64 in JSON. JSON stores opaque asset IDs, checksums, MIME type, size, captions/metadata and access policy. The API issues short-lived signed playback/view URLs after authorization. Google Meet is represented as a scheduled live-session integration: store provider, meeting ID, schedule, host and a protected join flow; do not store a permanent public meeting URL in course JSON. Google Workspace/Meet API credentials stay server-side.

## PDF and video protection

Use private storage, short-lived signed URLs, authenticated playback, per-user authorization, watermarking where appropriate, rate limits and audit logs. Disable download controls and avoid exposing original storage URLs. Browser/mobile clients cannot guarantee prevention of screen recording, screenshots, external capture, or extraction by a sufficiently privileged user; describe protection as deterrence and access control, not absolute prevention.

## Academic structure

The taxonomy supports primary/basic education, secondary education, university education across specialties, and professional/independent courses. Keep stage, grade/year, subject, specialty, qualification level and jurisdiction as structured taxonomy fields rather than hard-coded UI sections. General director can create academies, categories, courses, curricula and assign owners; instructors create and edit only within granted scope.

## Platform architecture

- Flutter clients: Android, iOS, Web/PWA, Windows, macOS and Linux.
- ASP.NET Core (.NET) API: identity integration, authorization, content authoring, publishing, assessment, media authorization, tenant routing and audit.
- PostgreSQL per institution/tenant where isolation is required; shared control-plane database only for tenant registry, identity mapping and platform configuration.
- Object storage + CDN for media and PDFs.
- Redis/distributed cache for hot catalogue/course/level reads; CDN cache for immutable published JSON.
- Queue/background workers for media processing, PDF conversion/preview, notifications, imports and analytics.
- Observability: OpenTelemetry traces, metrics, structured logs, health checks, rate limits and capacity testing.
- Avoid one giant JSON response or one database query per lesson. Fetch catalogue, course manifest, then the selected level on demand. Cache immutable published versions by content hash.

## Supabase transition

Supabase is not a runtime dependency in the target architecture. Do not delete or modify the existing Supabase projects during migration. Export all accessible tables, rows, storage object metadata and auth mappings using authorized export procedures; preserve IDs, timestamps, relationships and provenance. Convert curriculum content into the canonical course/level JSON documents, validate counts and checksums, import into the new .NET/PostgreSQL and object-storage services, and reconcile before disabling old integrations. Password hashes are not assumed portable; plan a secure account re-verification/password-reset migration. Never commit secrets or private learner data to Git.

## Performance and global scale

Global population is not a capacity number. Define measurable SLOs and load profiles (concurrent users, read/write mix, peak geography, media bandwidth, tenant count). Use horizontal stateless API scaling, regional CDN, database connection pooling, read replicas where justified, tenant-aware partitioning, asynchronous jobs, backpressure and graceful degradation. Validate with load, soak, spike and failover tests before claiming global-scale readiness.

## Content lifecycle

Draft -> review -> approved -> published -> superseded/archived. Every change records author, reviewer, timestamps, source/license, version and audit event. Existing student attempts retain the exact assessment/content version they started with.
