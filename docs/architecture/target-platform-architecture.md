# Target architecture — Academiyat

## Product boundary
One product and one Flutter client family for Android, iOS, Web/PWA, Windows, macOS and Linux. Backend is ASP.NET Core on supported .NET LTS, using C# APIs. The legacy HTML/JS pages are migration inputs, not separate products.

## Core services
- API Gateway / BFF: routing, rate limits, request IDs, tenant resolution.
- Identity & Access: email/password, email verification, password reset, sessions, role and institution membership. Roles are assigned by authorized administrators only.
- Institution Registry: institution, domain, subscription, database/storage routing metadata.
- Curriculum Catalog: global academic stages, disciplines, courses, levels, units, lessons, assessments and immutable content revisions.
- Learning Delivery: enrollment, lesson release, mastery, attempts and progress.
- Media Service: upload sessions, scanning/transcoding, metadata, signed playback and document viewing.
- Live Class Adapter: Google Meet integration, OAuth consent, Calendar event/Meet link creation, attendance metadata and provider webhooks where available.
- Assessment Service: question banks, versioned exams, randomization, grading and attempt history.
- Admin & Audit: moderation, approvals, audit events, content publishing and rollback.
- Notification and background jobs: email, push, scheduled work and retry queues.

## Content and data separation
- Git JSON is the authoring/import/export interchange format and version-controlled seed catalogue. It is not the live multi-user database.
- Relational database stores operational entities, access control, enrollments, attempts, progress, billing references and audit records.
- Object storage holds video renditions, PDFs, images and downloadable teacher source files. JSON stores stable asset IDs and metadata, never large binary payloads.
- Each institution can later be provisioned with its own database and object-storage namespace. A central registry contains only routing and subscription metadata. The backend resolves tenant context and never trusts a client-supplied database connection string.
- Keep global curriculum content separate from institution-specific copies/overrides. Forks retain source IDs and provenance.

## Scalability and speed
- Stateless API instances behind a load balancer; horizontal scale-out.
- CDN for public catalogue, thumbnails, static assets and approved media segments.
- Redis-compatible distributed cache for hot catalogue/configuration and short-lived authorization data; invalidate by content revision.
- Database indexes, keyset pagination, bounded query sizes, connection pooling, read replicas where supported, and tenant-aware partitioning only after measured need.
- Queue slow work: video transcoding, PDF inspection/OCR, notifications, exports and analytics.
- Adaptive bitrate video, generated thumbnails, lazy loading, pagination and local cache of safe public catalogue metadata.
- Avoid N+1 queries; set API response budgets; load tests and capacity tests are release gates.
- Observability: structured logs, traces, metrics, health/readiness endpoints, correlation IDs and alerting.

## Content authoring and ordering
- All lessons, levels and assessments are editable by authorized users through draft revisions.
- Trainer can insert a lesson before or after a selected lesson. Persist an anchor lesson ID plus before/after position; server validates that the anchor belongs to the same unit and performs an atomic reorder. Use a stable order key and a deterministic tie-breaker, not client array indexes.
- Preserve published revisions and student attempts. Editing a published exam creates a new version; historical attempts remain tied to the exact version attempted.
- Global admin can create and publish courses; trainers can edit only assigned courses/sections within their institution, unless granted broader permission.
- Audit every create/update/reorder/publish/archive action with actor, tenant, timestamp and revision.

## Video and documents
- Use private object storage, malware scanning, transcoding, segmented adaptive streaming, short-lived signed playback URLs, entitlement checks and optional per-user visible watermark.
- Do not expose original storage object URLs or storage credentials to clients.
- PDF viewing should use an authorized server-side viewer/streaming endpoint with short-lived access, watermarking and disabled download controls. Browser/mobile cannot guarantee prevention of screenshots, screen recording, or all extraction; communicate this limitation honestly.
- Google Meet is a live-session option, not an uploaded video. Create/join links through the official Google Calendar/Meet integration with organizer authorization and store meeting metadata securely. The link is visible only to enrolled users at the permitted time.

## Migration away from Supabase
- New client and backend must contain no Supabase SDK or runtime dependency.
- Do not delete, pause, revoke, or alter any existing Supabase project during migration.
- Export only the correct Academy project after its owner/credentials are connected; verify schema, rows, storage object inventory and checksums before converting to JSON.
- The currently connected Supabase account exposes project `cqqibuobtfgoxavskrjp`, which is not confirmed as the Academy project. The previously identified Academy project reference `dgeohwxzleznygmfjfdq` is not currently available through the connected Supabase account. Do not export unrelated project data.
- JSON exports must redact secrets and personal data unless there is a lawful, explicit need to migrate them. Separate curriculum assets from student records and authentication data.

## Delivery phases
1. Contract, JSON Schema, taxonomy and source inventory.
2. Export the correct Academy Supabase data and create validated JSON snapshots.
3. ASP.NET Core backend and relational schema/migrations.
4. Flutter app shell, authentication and role-aware navigation.
5. Curriculum editor, exam studio, lesson ordering and revision history.
6. Media pipeline, PDF viewer and Google Meet adapter.
7. Import pipeline, load/security tests, platform builds and staged rollout.
