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

## Follow-up fixes recorded on 2026-12-19
- Fixed Unicode tokenization in the learning recommendation service. The previous regular expression treated whitespace as part of a token and prevented meaningful Arabic/English term matching.
- Updated the curriculum importer to preserve curated catalog titles, descriptions, publication states, and academy stage when rebuilding the index.
- Stabilized existing catalog ordering so sorting source filenames does not reorder learner-facing course entries.
- The learning-intelligence CI job passed after the tokenization correction in workflow run 7112. The curriculum validation job still failed on that run because it was based on the earlier importer revision; the subsequent ordering correction is committed and requires a fresh CI run.

## Additional CI defects corrected on 2026-12-19
- Corrected the built-in runtime dependency audit so Dart callback type declarations such as `void Function()` are not misclassified as JavaScript's dynamic Function constructor. JavaScript-specific checks remain active for JavaScript/HTML sources.
- Removed the explicit `Microsoft.Extensions.Identity.Core` package reference from the .NET API project because ASP.NET Core already supplies the framework assembly and NuGet reported the redundant package as vulnerable (moderate and high severity advisories) with warnings treated as errors.
- These two corrections are committed; they still require a fresh CI run to confirm the Flutter audit and API build pass.
- Workflow run 7112 confirmed the learning-intelligence tests pass after the Unicode tokenizer fix. The run's Flutter audit and API build exposed the issues above. The curriculum index still had a stable-order difference; a subsequent importer fix now preserves prior catalog ordering and is included in the next queued run.

## Current session result
CI has been executed during this session. Workflow run 7123 (commit d39eacb) confirmed the runtime dependency audit passes and Learning AI tests pass, but exposed remaining Flutter compile/test failures, API compile errors, curriculum files missing from version control, and Windows/iOS release builds blocked by the unset ACADEMIYAT_API_URL repository variable.


## Latest CI triage and fixes — 2026-12-19
- Workflow run 7123 (run ID 50412775850) ran against commit d39eacb. The built-in runtime audit passed on Flutter, Windows, and iOS jobs; Learning AI tests passed.
- Corrected two invalid one-element C# tuple return types: `EducatorStore.SubmitForReviewAsync` and `CreatorWorkspaceStore.UpdateStatusAsync` now return `Task<string?>`, matching their actual string-or-null results. Commits: `68dda34c20e6dc86a2471cbc683369d0e0b5ed09` and `8da778cc5bfaf5c482457886b4f48cb9601607bf`.
- Run 7123 still reports Flutter source errors in `main.dart`: malformed/interleaved class and method sections, missing educator-page state references at the later build method, and a URI query-parameter map parse/constant-context error. These require structural source repair; do not mark Flutter as passing.
- Curriculum import produced 360 split documents and preserved 48 existing documents. The current workflow's committed-files gate fails because generated course/level JSON files are not all tracked. Validation itself passed before that gate. Decide whether to commit the generated documents or formally treat them as build artifacts; do not suppress the gate without preserving a deployable curriculum artifact.
- Windows and iOS jobs reached release build but stopped because the repository Actions variable `ACADEMIYAT_API_URL` is unset. Set it to the actual production HTTPS API origin before producing release binaries; never substitute a made-up URL.
- API compilation in run 7123 failed on the two one-element tuple signatures above. A new workflow run was triggered by the correction commits and must be checked before claiming the API build passes.
- No production build artifact or final release has been verified yet.
