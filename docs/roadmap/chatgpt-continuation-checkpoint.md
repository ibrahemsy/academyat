# Academiyat — Continuation Checkpoint

Last reviewed: 2026-12-19

## Active integration target
- Repository: https://github.com/ibrahemsy/academyat
- Integration branch: `feature/platform-multitenant-foundation`
- The repository README identifies this as the branch containing the current platform work.
- The pull request to `main` is documented as Draft; do not merge or claim production readiness without validation.

## Verified architecture
- Flutter client: `frontend/academiyat_app/`
- ASP.NET Core API on .NET 10: `backend/Academiyat.Api/`
- PostgreSQL is accessed by the API, not directly by Flutter.
- Curriculum is stored as separate JSON course/level documents with schemas and validation tooling.
- No mandatory Supabase or Firebase dependency is documented for the new Flutter/.NET runtime.
- Python learning-intelligence service is optional and feature-flagged; it is not the system of record.

## Verified implementation highlights
- Multi-academy identity, roles, memberships, and academy-scoped authorization.
- Course/level/lesson/assessment authoring, review workflow, version conflicts, and audit events.
- Enrollment, lesson progress, server-side assessment grading.
- Private media upload/stream authorization with short-lived access tokens and HTTP Range.
- Flutter student/educator/admin flows and integrated video playback are described in the branch README.

## Release blockers recorded in the branch README
1. Validate Flutter player/media behavior on target devices and platforms.
2. Implement secure email verification, account recovery, and refresh-token rotation.
3. Implement payment collection, commissions, and reconciliation.
4. Harden media operations: malware scanning, video transcoding, watermarking, and production object storage/CDN.
5. Complete automated Google Meet creation via OAuth/Calendar API; current capability is scheduling educator-provided links.
6. Add operational monitoring, verified backups/restore, and load testing.
7. Run and record successful CI builds and tests; previous README explicitly says CI jobs did not start and no successful build should be assumed.
8. Reconcile all feature branches into the integration branch and update the Draft PR only after tests pass.

## Operating rules
- Preserve the no-Supabase/no-Firebase runtime constraint.
- Do not introduce runtime dependency downloads or hard-code secrets.
- Keep API authorization authoritative; never trust client-supplied roles, ownership, grading, or payment status.
- Make changes on a dedicated branch based on the integration branch; do not write directly to `main`.
- After each change: run relevant formatting, static analysis, unit/integration tests, and CI; report exact results.
- Do not label the application production-ready until release blockers and platform builds are verified.

## Current session result
This checkpoint records the verified state from the integration branch README, Flutter package manifest, Flutter entrypoint, and API project files. No build or test execution has been performed in this session yet.
