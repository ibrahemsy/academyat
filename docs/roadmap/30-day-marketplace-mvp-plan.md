# Academiyat 30-day marketplace MVP delivery plan

## Delivery target

Deliver a testable, controlled MVP in 30 calendar days on the existing Flutter + ASP.NET Core + PostgreSQL platform. The MVP supports independent educator workspaces, creator-owned course publishing, YouTube playlist-based learning collections with native assessments, Google Drive connection groundwork and selected-file import, platform-controlled subscription price governance, marketplace commission accounting, and a payment-provider adapter with sandbox integration.

This is a time-boxed MVP, not a claim that every country, payment provider, Google OAuth verification, YouTube API quota approval, tax regime or store-console workflow can be activated in 30 days.

## Product scope and release boundary

### Must work in the MVP
1. An educator can register using one account, choose independent tutor/trainer/lecturer/YouTube creator categories, and open a workspace without joining an institution.
2. The educator can create a course, levels, units, lessons, quizzes and questions; submit for review; publish after moderation; and view only their own enrolled students and earnings.
3. A YouTube creator can add a channel and playlist, organize videos into course modules/lessons, add Academiyat quizzes and assignments, and share a creator deep link/referral code. Video playback uses permitted YouTube embeds/deep links; no downloading or unauthorized rehosting.
4. An educator can connect Google Drive using OAuth, select individual files through a picker, and import approved content to private object storage. Credentials are encrypted and never sent to clients. If Google verification is pending, ship the feature behind a disabled flag and use a test OAuth project for internal QA.
5. The General Super Admin alone can create subscription tiers and manage canonical platform subscription prices with draft/review/publish lifecycle and audit. A store mapping and server-side receipt-validation path are present. Actual Play Console publishing is enabled only if the publisher account, API permissions and policies permit it.
6. A configurable commission policy is applied to new paid orders; gross, fees, platform share, creator net, refunds and payout references are recorded in a ledger.
7. Payment-provider abstraction supports sandbox checkout, verified webhooks, idempotency and reconciliation. One live local provider is selected only after a launch country, merchant account and compliance review are supplied.
8. Role/ownership tests ensure a creator cannot view another creator's drafts, students, assessments, payouts or private media; institutional data stays isolated.

### Explicitly out of MVP
- All countries and all local payment providers live at once.
- Guaranteed approval of Google OAuth verification or YouTube API quota.
- Automated worldwide tax, KYC/AML, sanctions and legal compliance.
- Full global CDN/transcoding/live-stream infrastructure.
- Automatic ownership or monetization rights for YouTube videos.
- Automatic Play Store price publishing without valid publisher credentials and verified API support.
- Production payout activation before provider onboarding and compliance approval.

## 30-day execution sequence

### Days 1-3 — Schema and security foundation
- Inventory existing course, assessment, enrollment, identity, audit and migration execution paths.
- Decide creator workspace ownership model independent of academy membership; preserve optional institution affiliation.
- Add migration-runner integration and additive schema for creator workspace, membership, external connections, channels/playlists, commission policy, ledger, payment provider capability, subscription products/price versions, store mappings and entitlements.
- Define global Super Admin permission and separate finance/content operations permissions.
- Add threat model and data classification for OAuth tokens, student records and financial records.
- Exit gate: migration applies to a clean test database and existing seeded data; authorization matrix approved by tests.

### Days 4-7 — Independent educator onboarding and studio
- Add educator onboarding/profile and creator workspace APIs.
- Add Flutter onboarding, workspace dashboard, profile and course authoring entry points.
- Permit course ownership by creator workspace without academy_id; maintain legacy academy-owned courses.
- Add creator-scoped course/lesson/assessment authorization and moderation workflow.
- Exit gate: an independent tutor can create a draft course without an institution; another creator cannot access it.

### Days 8-11 — YouTube creator learning collections
- Add channel link/verification state and playlist/video metadata models.
- Implement API adapter for permitted YouTube Data API operations, quota/error handling and manual URL fallback.
- Build Flutter playlist import, reorder, module grouping and lesson mapping.
- Reuse existing assessment engine for creator quizzes, question banks and assignments.
- Add creator deep links/referral attribution with consent, abuse controls and audit.
- Exit gate: a test creator can organize a playlist into lessons, attach a quiz, and share a working in-app route.

### Days 12-15 — Google Drive and private media
- Configure OAuth consent, callback, state/PKCE validation and minimal Drive scopes.
- Add encrypted token storage/secret references, disconnect/revocation and audit.
- Add file picker/selection, MIME/size/quota checks, malware scanning integration point and import jobs.
- Copy approved files to private object storage; deliver only short-lived authorized media URLs.
- Add resync/retry/deleted-file handling and creator storage limits.
- Exit gate: a test creator imports one selected file; another user cannot access it; disconnect prevents further sync.
- If external Google verification is pending, keep production connection disabled and document the test-only limitation.

### Days 16-19 — Marketplace pricing and ledger
- Add course offer/pricing model and server-side commission policy versions.
- Add order/payment lifecycle, immutable ledger entries, refunds/chargebacks and creator receivable calculations.
- Add creator earnings view and finance review queue.
- Add General Super Admin subscription product and price editor, country/currency preview, schedule and audit trail.
- Ensure completed transactions retain their original applied commission and price policy.
- Exit gate: test order creates correct gross/fee/commission/net entries; a non-super-admin cannot change platform subscription prices.

### Days 20-23 — Payment and store billing adapters
- Implement provider interface and sandbox adapter, hosted checkout, signed webhook verification, idempotency and reconciliation.
- Select and implement one live local provider only if launch country, merchant credentials and compliance approval are available; otherwise keep production payments disabled and ship the tested sandbox adapter.
- Implement Google Play product/base-plan mapping and server-side purchase-token verification/entitlement lifecycle.
- Add Play price publishing integration only where supported by authorized Play Developer API access; require preview, explicit confirmation, audit and provider-state reconciliation.
- Add a separate StoreKit/App Store Connect backlog if iOS is included in the launch.
- Exit gate: duplicate webhooks do not double-credit; invalid store receipts never grant entitlements; only Super Admin can initiate platform price changes.

### Days 24-26 — Security, policy and operational readiness
- Run cross-creator, cross-institution and cross-student authorization tests.
- Test OAuth token encryption, secret redaction, token revocation and callback CSRF/state checks.
- Test payment signatures, replay attacks, duplicate events, refunds, failed payments and reconciliation.
- Add copyright reporting/takedown, moderation and appeal minimum workflow.
- Verify minors' safeguards, privacy notices, creator terms, commission disclosure and country-specific launch checklist.
- Exit gate: no critical/high authorization or payment-security issue remains open.

### Days 27-30 — Release candidate and controlled pilot
- Complete Flutter screens, Arabic/English localization, accessibility, RTL/LTR and error/loading/empty states.
- Run backend, Python (where used), Flutter analyze/test/build, migration upgrade tests and end-to-end smoke tests.
- Deploy to staging, seed test creators and courses, and run a pilot with a small invited cohort.
- Produce operations runbook, backup/restore evidence, monitoring/alerts, support escalation and rollback instructions.
- Release only the capabilities that pass their gates; keep unapproved external integrations behind disabled feature flags.
- Exit gate: signed release checklist, known limitations, tested rollback and owner approval.

## Workstreams and parallelism

- Backend/data/security: schema, APIs, permissions, ledger and provider adapters.
- Flutter: creator onboarding/studio, YouTube collections, assessments, admin pricing and earnings.
- Integrations: Google OAuth/Drive, YouTube API, Play Billing, local payment provider.
- Product/legal/operations: launch-country choice, merchant account, creator terms, copyright, privacy, tax/KYC and store-console access.
- QA: migration, isolation, payment replay/idempotency, media access, mobile builds and end-to-end tests.

The external integration work must begin on day 1 because Google, YouTube, payment providers and store-console access can take longer than application code.

## Required external access and decisions

The development team needs:
- Google Cloud project, OAuth consent configuration, authorized redirect domains and approval path for Drive scopes.
- YouTube Data API project, API key/OAuth setup, quota and channel test accounts.
- Google Play Console publisher access and Developer API service account permissions for product/base-plan operations and billing test products.
- One chosen launch country, local merchant account and provider sandbox/live credentials.
- Private object-storage bucket and key management/secret manager.
- Creator commission policy, platform subscription tiers, launch currency, refund policy and creator payout terms.
- Legal review of launch-country tax, consumer, privacy, creator, copyright and child-safety requirements.

No secrets or private credentials should be committed to GitHub.

## Release acceptance checklist

- [ ] Independent educator can onboard and publish without an institution.
- [ ] YouTube creator can organize playlist videos into structured lessons and add Academiyat assessments.
- [ ] Creator deep link opens the correct creator/course and attribution is privacy-compliant.
- [ ] Drive connection uses minimum scopes, encrypted tokens, selected-file import and revocation.
- [ ] Student media and records are isolated by enrollment and creator ownership.
- [ ] General Super Admin alone can manage platform subscription price versions.
- [ ] Commission and creator net are calculated and recorded in an immutable ledger.
- [ ] Payment webhook verification and idempotency tests pass.
- [ ] Play purchases are verified server-side before entitlements are granted.
- [ ] Country/provider/store capabilities are not shown as active before real verification.
- [ ] Flutter and backend CI builds/tests pass; staging smoke test and rollback are documented.

## Schedule risk and honest commitment

Thirty days is achievable for a controlled MVP only with focused scope, prompt access to external accounts and credentials, a small team working in parallel, and a single launch-country payment integration. External approval delays must not block the core creator studio; integrations can remain feature-flagged until approved. If only one developer is available, expect the same work to take materially longer or reduce the 30-day release to independent educator + YouTube collections + sandbox marketplace first.


## Current implementation status — 2026-12-06

- Existing educator identity remains canonical in `educator_profiles`; the creator marketplace adds a separate `creator_workspaces` record keyed to that profile rather than creating a second user identity.
- An additive SQL foundation is present at `backend/Academiyat.Api/Migrations/20261206_z_creator_marketplace_billing.sql`. It defines creator workspaces/types, YouTube channel and playlist metadata, Drive connection/folder metadata, referral attribution, regional subscription prices and price audit, provider configuration, commission rules/entries, payment transactions and payout requests.
- The SQL stores secret-vault references, not OAuth refresh tokens or payment credentials.
- Static source checks confirmed the workspace reuses `educator_profiles`, payment idempotency keys are unique, commission shares balance to gross, and price-change audit rows are restricted to the `super_admin` actor role.
- The migration has **not** been applied to a live or test PostgreSQL database. The current API initializes portions of its schema inline; migration-runner integration and clean-database upgrade tests remain required before deployment.
- No Google OAuth/Drive or YouTube production connection, payment-provider checkout, Google Play price publishing, creator API endpoints, or Flutter creator/admin screens are claimed complete by this schema work.
- GitHub Actions was queued for the migration commit at the time of this status update; its result must be checked before treating CI as passed.

This status is intentionally conservative: a schema file and static checks are not an end-to-end marketplace implementation.


## Migration execution implementation update — 2026-12-06

- Added `SqlMigrationRunner` and wired it into `IdentityStore.InitializeAsync` immediately after the idempotent baseline schema is initialized.
- SQL migration files are copied to build and publish output. The runner discovers only versioned `yyyyMMdd_description.sql` files in ordinal order; `verify_*.sql` scripts are intentionally excluded from automatic execution.
- Added `academiyat_schema_migrations` history with SHA-256 checksums, checksum drift detection, and a PostgreSQL session advisory lock so multiple API instances do not apply the same migration concurrently.
- Migration files must contain explicit `BEGIN;` and `COMMIT;` boundaries. Line endings are normalized before checksumming so Windows and Linux calculate the same checksum.
- Added unit tests for ordering, verification-script exclusion, stable checksums, naming validation, transaction-boundary validation and empty files.
- Added a PostgreSQL-backed startup integration test that initializes the baseline schema, applies both versioned migrations, initializes a second time, and asserts that exactly two history rows exist and the educator/creator tables are present. CI now provisions PostgreSQL 16 for this test.
- The latest GitHub Actions push and pull-request runs both failed before any job step started; GitHub returned no step logs. Compilation and tests therefore remain **unverified**, not passed. No live database was contacted and no migration has been applied to a deployed database.
- Once a migration is applied, its SQL file must remain immutable; subsequent schema changes require a new versioned migration.
