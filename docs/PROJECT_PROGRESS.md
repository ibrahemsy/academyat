# Academiyat — Project Progress and Release Gate

Last reviewed: 2026-12-30  
Repository: `ibrahemsy/academyat`  
Working PR: [#327](https://github.com/ibrahemsy/academyat/pull/327)  
Branch: `feature/content-migration-admin-ui`  
Base: `feature/postgres-content-migration-preview`  
Reviewed head: `7a53a740d82c3b88ae58a65a912e9cfeb230e754`

## 1. Current release decision

**Not ready for final release.** The direct dependency chain from the existing base branch through PR #328 is still unmerged. All PRs in that direct chain are open and none is merged. The latest code and checks are available on the PR branches, not on the repository's default `main` branch. The dependency chain begins at #321.

Latest verification on 2026-12-30:
- PR #327 run `52750470206`: nine of ten jobs succeeded on the first attempt; `build-ios` was cancelled. A retry of that job was accepted and is queued as job `163275711247`. Do not mark the run green until the retry completes successfully.
- PR #323 run `52743054015`: nine of ten jobs succeeded; `build-ios` was cancelled. A retry was accepted and is queued as job `163276904522`.
- PRs #322, #324, #325 and #326 each have a recorded run with all ten jobs successful.
- No live PostgreSQL backfill has been run, no production deployment has been verified, and no signed Android/iOS release has been created.

## 2. Current technical architecture and data boundary

- Client: Flutter under `frontend/academiyat_app`.
- API: ASP.NET Core / C# under `backend/Academiyat.Api`.
- Database: PostgreSQL.
- Learning AI: separate optional Python service.
- Product: MY ACADEMY; developer label: ابراهيم زينب.
- The PostgreSQL content transition is staged, not complete. Imports persist PostgreSQL content documents/assets and create a JSON projection. Manual authoring and learner reads still use JSON files. Do not describe PostgreSQL as the authoritative source for every authoring and learner path yet.
- Supabase/Firebase are not part of the intended runtime architecture. The default `main` branch still contains legacy configuration files; their active runtime use has not been established and they require an explicit repository-wide audit before removal or release.

## 3. Verified PR stack and CI
### Direct dependency lineage checked on 2026-12-30

`fix/student-registration-display-name` → #292 → #293 → #294 → #295 → #296 → #297 → #300 → #301 → #303 → #305 → #306 → #307 → #308 → #309 → #310 → #316 → #317 → #319 → #321 → #322 → {#323, #324} → #325 → #326 → #327 → #328.

The root base branch `fix/student-registration-display-name` was verified as the base of #292; no corresponding PR number was returned for it in the inspected range. PR #302 and #304 are not pull requests in the inspected repository state (#304 is an open issue). The direct chain contains gaps in numbering; do not infer a missing PR from a number.

Side branches also exist and need separate review: #298 and #299 branch from the #297 base; #311–#315 form adjacent assessment/lesson-locale branches around #310; #318 is an alternative strict-language branch based on #317. PR #320 is already merged separately. Do not include these branches in the direct sequence without checking their changes and merge status.


| PR | Scope | Latest recorded CI evidence | Current status |
|---|---|---|---|
| [#321](https://github.com/ibrahemsy/academyat/pull/321) | Gate learner asset access on course publication | Run `52735195172`: 10/10 jobs successful | Draft / open / unmerged |
| [#322](https://github.com/ibrahemsy/academyat/pull/322) | Legacy learner media requires published course | Run `52735706334`: 10/10 jobs successful | Draft / open / unmerged |
| [#323](https://github.com/ibrahemsy/academyat/pull/323) | Lesson editor draft autosave | Run `52743054015`: 9 succeeded; iOS cancelled; retry queued | Draft / open / unmerged |
| [#324](https://github.com/ibrahemsy/academyat/pull/324) | Publication gates for imported level/lesson media | Run `52744049325`: 10/10 successful | Draft / open / unmerged |
| [#325](https://github.com/ibrahemsy/academyat/pull/325) | PostgreSQL content-authoring cutover plan | Run `52745163735`: 10/10 successful | Draft / open / unmerged |
| [#326](https://github.com/ibrahemsy/academyat/pull/326) | Content migration preview and guarded backfill API | Run `52748251694`: 10/10 successful | Draft / open / unmerged |
| [#327](https://github.com/ibrahemsy/academyat/pull/327) | Admin UI for content migration preview/backfill | Run `52750470206`: 9 succeeded; iOS cancelled; retry queued | Draft / open / unmerged |

PR #323 and #327 have independent iOS retries in the queue. Their initial run conclusions are not successful until those retries finish. Do not merge this stacked series without explicit owner approval and a fresh review of base/head relationships.

## 4. Content migration controls and limitations

PR #326 adds:
- Read-only preview endpoint: `GET /api/v1/admin/academies/{academyId}/content-documents/migration-preview`.
- Guarded backfill endpoint: `POST /api/v1/admin/academies/{academyId}/content-documents/backfill`.
- `apply:false` is the dry-run default; writes require explicit `apply:true`.
- Academy-admin authorization, per-academy advisory transaction locking, bounded document/size limits, conflict detection, parent validation, idempotent inserts, and a file fingerprint recheck before commit.
- Existing rows are not overwritten. Conflicting courses are skipped rather than partially forced into the database.

PR #327 adds the academy-admin workspace for preview, dry run, explicit apply confirmation, and result display.

Important limitations:
- No production or user database was inspected or migrated. Repository file counts are fixtures, not live database inventory.
- The repository content snapshot checked during development contained one `programming` academy with 77 course files and 385 level files (462 documents, about 18.88 MiB). This is below the configured backfill limits but does not prove database parity.
- The file-backed editor writer does not yet share the PostgreSQL advisory lock. The fingerprint recheck detects many stale-file cases, but it does not eliminate every possible concurrent file-writer race.
- The migration does not complete the PostgreSQL-primary write path for manual authoring or PostgreSQL-primary learner reads. Shadow reads, parity reporting, backup/restore validation, and a controlled cutover remain necessary.

## 5. QA artifacts from PR #327 run

The following artifacts were verified in run `52750470206`. They are QA artifacts from an unmerged Draft PR, not signed production releases:

- Windows installer QA, about 24.9 MB: [artifact 18241371945](https://api.github.com/repos/ibrahemsy/academyat/actions/artifacts/18241371945/zip). Expires 2027-01-29.
- Windows + Web local stack QA, about 24.7 MB: [artifact 18241535538](https://api.github.com/repos/ibrahemsy/academyat/actions/artifacts/18241535538/zip). Expires 2027-01-29.
- Android QA APK bundle, about 93.1 MB: [artifact 18241685958](https://api.github.com/repos/ibrahemsy/academyat/actions/artifacts/18241685958/zip). Android minimum API 23 was verified; this is not a signed Play Store release. Expires 2027-03-30.

Additional Windows, Web and API artifacts exist in the same run. Artifact availability is temporary and does not imply deployment or release readiness.

## 6. Default-branch reconciliation blocker

A read-only inspection of `main` on 2026-12-30 found:
- The root `README.md` identifies the project as **Turkishly**, not MY ACADEMY, and the root `pubspec.yaml` declares package name `turkishly`.
- `main` does not contain `frontend/academiyat_app/pubspec.yaml` or `backend/Academiyat.Api/Academiyat.Api.csproj`; both files are present on `feature/content-migration-admin-ui`. Thus the default branch does not currently expose the app/API build manifests at the paths used by the verified PR branch.
- The root contains legacy HTML pages and a `supabase-config.js` file with Supabase client configuration.
- It also contains `firebase.json`, `firestore.rules`, and `storage.rules`.
- The `backend` and `frontend/academiyat_app` directories exist, but PRs #322–#327 are still unmerged and therefore do not establish that the default branch has been reconciled with the latest application state.

This is a release-blocking repository consistency issue. Before promoting the PR stack, audit actual code references and deployment workflows, identify which legacy files are still used, then remove/replace obsolete material in a reviewed PR. Do not delete configuration blindly and do not claim that the presence of a config file alone proves runtime use.

## 7. Confirmed outstanding product issues

- [Issue #289](https://github.com/ibrahemsy/academyat/issues/289) remains open: secure end-to-end password recovery and email verification.
- [Issue #304](https://github.com/ibrahemsy/academyat/issues/304) remains open: institution-scoped finance ledger, transactions and reconciliation.

These are product gaps, not documentation-only tasks; each needs API, Flutter UI, security/tenant-isolation tests and live PostgreSQL integration coverage.

## 8. Required release gates

1. Complete both queued iOS retries and obtain successful full runs for PRs #323 and #327.
2. Audit the default `main` branch, reconcile the MY ACADEMY identity/architecture, and remove legacy Firebase/Supabase integration only after proving it is unused.
3. Review the PR dependency chain and merge only after explicit authorization; do not merge Draft PRs automatically.
4. Run the migration preview against a backed-up staging database, review every conflict/truncation result, then perform a dry run and verify the report. Do not execute `apply:true` against production as an experiment.
5. Implement PostgreSQL-primary manual authoring writes and outbox/projection consistency, then shadow learner reads and compare results before cutover.
6. Validate database backup/restore, tenant isolation, permissions, authorization and audit logs.
7. Complete Issues #289 and #304.
8. Execute Flutter, .NET, JSON, Python and PostgreSQL test suites; perform role-by-role end-to-end testing.
9. Produce signed release builds, verify Windows installation/uninstallation and data retention, and validate Web/Android/iOS distribution settings.
10. Only then prepare a final release and user guide. No production-readiness claim is permitted before these gates pass.

## Historical change log and prior continuation notes


- 2026-12-18: Rechecked PR #303 metadata, current workflow definition, run #6075, repository Actions artifacts, releases, and open issues #289/#304. Confirmed no artifacts/releases and no recorded workflow steps. Created this persistent progress record so subsequent project reviews can resume from verified state.


## 9. Latest continuation check — 2026-12-18 (new evidence)

The branch advanced after the prior entry. Current PR #303 head observed during this check:
`b0c4952009c40a96b6beb374d068c58acb256ac0`.

Two new CI runs were observed:
- Push run #6080, ID `50167242470`: completed / failure.
- Pull-request run #6081, ID `50167247092`: completed / failure.

For both runs, all six jobs failed. The job list exposes no execution steps; a direct step query for the `validate-json` job returned an empty list. The job-log download returned `BlobNotFound`. Both runs have zero artifacts. This again gives no evidence that application build/test commands executed.

The PR remains open, draft, and unmerged. The current workflow still targets standard GitHub-hosted runners (Ubuntu, Windows, macOS). The exact runner/service rejection reason remains unknown because annotations and job logs are not available through the current access path.

A separate repository-root file `PROJECT_CONTINUITY.md` also exists and contains a continuity summary. This `docs/PROJECT_PROGRESS.md` remains the detailed release-gate record; keep both records aligned when updating project status.

No application source code was changed in this continuation. No merge, deployment, or release was performed.


## 10. Latest continuation check — 2026-12-18 (run #6083)

The current PR #303 head was rechecked as `07b8e34501435e24d0972856fd8423f2d52daa15`. The associated pull-request workflow run is #6083, ID `50167401110`.

- Run #6083 completed with failure.
- All six jobs (`build-ios`, `build-windows`, `build-api`, `validate-json`, `analyze-flutter`, and `test-learning-ai`) report an empty `steps` array.
- The jobs show runner ID `0` and no runner name; this is consistent with the earlier pre-step startup failure pattern, but does not establish the underlying cause.
- No build/test command can be considered executed from this run. No artifact or release can be claimed from it.
- Issues #289 (password recovery/email verification) and #304 (institution finance ledger/reconciliation) remain open and represent unfinished product capabilities.
- PR #303 remains open, draft, and unmerged.

This entry updates the evidence only; no application source code, Actions settings, merge state, or release was changed.


## 11. Runner diagnostic smoke test added — 2026-12-18

Added `.github/workflows/smoke-test.yml` on the PR branch in commit `bccaabe26549fef8850a634beef7ffd37601665e`.

- The workflow is intentionally minimal: one Ubuntu hosted-runner job, one shell step that prints `RUNNER_SMOKE_TEST_OK`, runner name/OS, and `uname -a`.
- It is triggered by a push changing this workflow on `test/flutter-institution-role-access-matrix`, or manually by `workflow_dispatch`.
- This isolates hosted-runner allocation from Flutter, .NET, PostgreSQL, Python, and release configuration.
- Immediately after the commit, the GitHub workflow-runs lookup returned no run associated with this commit. Therefore the smoke test is **added but not yet observed running**; do not infer pass/fail from the absence of a run.
- The repository/account Billing and Actions settings remain inaccessible through the available GitHub integration. No spending limit, payment state, or Actions permission was read or changed.

Next diagnostic evidence required: whether this workflow appears under Actions and whether its single job reaches the first step. A successful run proves runner allocation works for this minimal workflow; a failure before steps confirms the issue is broader than the application build steps, but does not alone identify billing versus policy/service restrictions.


## 12. Runner smoke-test result — 2026-12-18

A subsequent GitHub Actions lookup for commit `bccaabe26549fef8850a634beef7ffd37601665e` found two runs:

- Runner Smoke Test, run #1, run ID `50168080794`: completed with conclusion `failure`.
- Academiyat CI, run #6088, run ID `50168080549`: completed with conclusion `failure`; all six jobs failed.
- The job metadata returned no step list (`steps: null`) for the smoke job or the six CI jobs.
- A request for the smoke job log (job ID `154708500887`) returned GitHub storage error `404 BlobNotFound`; no diagnostic log text was available.
- Therefore the smoke workflow did run, but it did not provide evidence that the runner reached its shell step. The failure is consistent with a pre-step job/runner failure, but the exact cause (account policy, billing/spending controls, runner availability, or another GitHub-side restriction) is **not established**.
- No source-code change, Actions setting, billing setting, merge, or release was made as part of this diagnosis.

Next required action: inspect the failed Runner Smoke Test run in the GitHub Actions UI and its run-level annotations/details, then inspect repository Actions permissions and account billing/spending controls in the owner's GitHub interface. Do not infer a specific billing cause without visible evidence. Once the runner issue is resolved, rerun the smoke test first, then the full CI.


## 13. Follow-up from repository Actions page — 2026-12-18

The repository owner supplied the Actions page listing showing the smoke workflow and repeated Academiyat CI failures. GitHub API follow-up confirms:

- Academiyat CI run #6090, run ID `50168122302`, associated with commit `fdc0f93c2118ae2c8ac299b3a06034b94e50c1ff`, completed with failure.
- Run #6090 contains six failed jobs: `build-ios`, `build-api`, `build-windows`, `analyze-flutter`, `validate-json`, and `test-learning-ai`. Every job returned `steps: null`.
- The Actions page supplied by the owner also shows PR-triggered run #6091 failed. The PR remains open and draft; no merge was performed.
- Log downloads for all six jobs in #6090 and for the smoke job again returned storage `404 BlobNotFound`. No actionable failure message is available through the current integration.
- Correction to section 11: the smoke workflow was subsequently observed as run #1 and failed; it is not merely pending. See section 12 for the result.
- Repeated CI runs have not reached observable build/test steps. Further code changes or repeated reruns are not a rational next diagnostic step until the GitHub-side startup error is exposed and resolved.

Owner action: open run #1, select the failed job, and provide the exact red error text shown in the job summary/run annotations (not just the overall red “failed” status). Also inspect repository Settings → Actions → General and account/org billing/spending controls. Do not share payment credentials or secrets.


## 14. Confirmed GitHub Actions startup blocker — 2026-12-18

The repository owner supplied the exact GitHub Actions annotation from the failed job:

> The job was not started because recent account payments have failed or your spending limit needs to be increased. Please check the 'Billing & plans' section in your settings.

This is the confirmed reason GitHub did not start the job. The block is account billing / spending-limit related, not an application compilation or test failure. The six CI jobs and Runner Smoke Test therefore provide no evidence about whether the source code builds or tests pass, because the runner jobs were not started.

Required owner action:
1. Open GitHub Settings → Billing & plans.
2. Review payment status and resolve any failed/overdue payment using GitHub's own billing interface, or review/increase the Actions spending limit if appropriate.
3. Check Actions usage/budget for the account or organization that owns the repository.
4. Do not share card details or billing credentials in chat.
5. Once GitHub confirms the restriction is cleared, rerun Runner Smoke Test first. Confirm the shell step prints `RUNNER_SMOKE_TEST_OK`; only then rerun Academiyat CI.

No billing settings were accessed or changed by the assistant. No application source code was changed in this diagnostic update. PR #303 remains open/draft/unmerged; no successful build, test run, artifact, Windows installer, or release is available yet.


## 15. إصلاح تعارض اختبار شاشة استعادة كلمة المرور — 2026-12-18

- راجعت ملفي الاختبار المرتبطين بشاشة Forgot Password.
- وجد اختبار قديم في `frontend/academiyat_app/test/screens/forgot_password_page_test.dart` يتوقع إكمال معاينة محلية من ثلاث خطوات، رغم أن الشاشة الحالية أزيل منها التدفق المحاكى وأصبحت تعرض حالة عدم توفر الاستعادة حتى تنفيذ API ومزود البريد.
- تم تحديث الاختبار ليؤكد رسالة عدم التوفر، وعدم عرض حقول رمز/كلمة مرور وهمية، وسلامة زر العودة. commit: `e1bac574a74a7cf57d64b92c28902cc7bb8c3683`.
- تم أيضاً تصحيح ترتيب Windows scaffolding وFlutter package resolution في سكربت التحقق المحلي ليطابق ترتيب CI. commit: `a1e83b558c1eb5fc00149fda543ef7d0fed0ba44`.
- **التحقق:** تغييرات المصدر والاختبار محفوظة في GitHub. لم تُشغّل الاختبارات بسبب منع Actions المتعلق بالفوترة، ولم تُنفذ على جهاز Windows. لا يوجد ادعاء نجاح build/test.
- Issue #289 ما زال مفتوحاً؛ هذه الخطوة تصلح اختباراً متقادماً ولا تكمل وظيفة استعادة كلمة المرور.



## 16. Identity and account-recovery source audit — 2026-12-18

Reviewed current branch source at PR head `4d496ea7e07b351a0f5a7d839cfde4a2650db2a0`:
- `backend/Academiyat.Api/Program.cs` blob `6ac05f3aad7b32e472ea2b4c59a7254ae2a49eaa`.
- `backend/Academiyat.Api/IdentityStore.cs` blob `0761e76b4d8d2deea1aab90d6beac29540bf442c`.
- `backend/Academiyat.Api/Academiyat.Api.csproj` blob `10d4d0595c89daa597e30e33dcb84f73246cd92d`.

Findings:
- API currently contains registration/login and refresh-session handling. Password hashing uses ASP.NET Core `PasswordHasher<AcademyUser>`.
- `ChangePasswordAsync` verifies the current password, updates the password hash, and revokes all active `auth_refresh_sessions` inside the same database transaction.
- `academy_users.email_confirmed` exists, but this review found no API endpoint for email verification challenge issuance/consumption or forgotten-password reset; no `forgot` or `reset-password` route was found in `Program.cs`.
- Issue #289 remains a real functional gap. The existing password-change and refresh-revocation implementation is a useful foundation, but does not substitute for a one-time recovery challenge, expiry, attempt limits, resend throttling, generic anti-enumeration response, atomic challenge consumption, and a configured real email provider.
- No placeholder reset endpoint or fake email delivery was added. No build, unit test, PostgreSQL integration test, or end-to-end test was executed during this source audit.
- The progress record's previous reviewed-head value was stale; this entry records the actual PR head at review time: `4d496ea7e07b351a0f5a7d839cfde4a2650db2a0`.

PR #303 remains open, draft, and unmerged. GitHub Actions execution remains blocked by the exact account billing/spending annotation already recorded above; therefore source inspection must not be represented as successful CI.


## 17. Documentation synchronization — 2026-12-18

- Updated `PROJECT_CONTINUITY.md` in commit `b61f3b17acbb9bf8309801ed839b4bf3484e1e6e` with the identity/account-recovery source audit.
- Updated this progress record in commit `fe1698018e3c22566bf9b8d7bc666336fecd5e7a` with the same findings and corrected the previously stale reviewed-head field.
- Current PR head after these documentation commits: `fe1698018e3c22566bf9b8d7bc666336fecd5e7a`.
- PR remains open/draft/unmerged. No code tests or builds were run by these documentation-only commits.


## 18. Institution finance gap verification — 2026-12-18

Reviewed source and SQL migration inventory for Issue #304 at PR head `20a4ec60b380b1bffadefbdb85644c7a2412fadc`:
- Institution API routes cover institution profile, invitation lifecycle, membership administration, ownership transfer/recovery, academy linking, and academic reports. No institution-scoped finance route was found.
- The institution foundation, invitation lifecycle, and reporting-index migrations create tenant membership/link/audit structures only; no institution ledger, financial account, invoice, settlement, or reconciliation schema is present.
- The Flutter institution workspace exposes `institution_finance` as an invitation role but has no institution finance ledger/transaction/invoice/reconciliation workspace in the reviewed page.
- Platform/creator billing is a separate domain and does not satisfy institution-level accounting or tenant-scoped access.
- Issue #304 remains open and unimplemented. No partial finance schema/API was added because attribution, currency/minor-unit semantics, manual-payment/refund linkage, idempotency, and authorization must be designed as one transactional domain.
- No database, API, Flutter, or integration tests were executed during this source-only audit.

PR #303 remains open/draft/unmerged. Current source review head: `20a4ec60b380b1bffadefbdb85644c7a2412fadc`.


Documentation synchronization: this audit is recorded in continuity commit `d635d3db41bcc0036cbef34d17a62377a383c531` and progress commit `7473349048ef29198b960b658fac9969122c9e40`. The current branch head after these commits is `7473349048ef29198b960b658fac9969122c9e40`.


## Transfer and build handover snapshot — 2026-12-18

- Current Flutter package: `frontend/academiyat_app`; root `pubspec.yaml` is a separate `turkishly` package and must not be used to build MY ACADEMY.
- Repository tree snapshot contains 43 Dart screen source files and 60 Dart test files under the MY ACADEMY Flutter package. These are file counts only, not proof of complete role coverage or passing tests.
- In the inspected tree, Web platform scaffolding is committed; Windows, Android and iOS platform directories are absent and generated by the relevant Flutter tooling/workflows.
- The root also contains legacy standalone HTML/Firebase/Supabase-related assets. They are not the current Flutter/.NET runtime entry point; preserve and audit them separately rather than treating them as the current application or deleting them without review.
- Added `docs/TRANSFER_TO_NEW_GITHUB_ACCOUNT.md` with Git-history-preserving mirror and branch-only transfer instructions, environment/secrets recreation, platform prerequisites, build commands, and release gates.
- Added `tools/prepare-github-transfer.ps1` to create a clean-branch source ZIP plus commit manifest. It requires a clean working tree, checks the expected branch and required files, and blocks tracked private `.env` files while allowing the committed `.env.example` template.
- The archive helper was source-reviewed only; it has not been executed in PowerShell. No build/test result is claimed.
- PR head at the start of this handover update: `f9de67421031ec37aadddcad16b9e74f0f17d2d0`.


Transfer handover synchronization: continuity sync commit `dd69f44fe0401a0c4abbc2f7e016179955551020`; progress record updated to reference that reviewed head. The transfer guide, UI inventory snapshot, and archive helper are now committed. Local PowerShell execution, builds, and tests remain unverified.


## 19. تصحيح ومزامنة سجل الاستمرارية — 2026-12-18

- تم تصحيح حقول عبارة القالب غير المستبدلة غير المستبدلة في سجل تدقيق الهوية إلى SHA الفعلي الذي تمت مراجعته: `4d496ea7e07b351a0f5a7d839cfde4a2650db2a0`.
- أُضيف التصحيح إلى `PROJECT_CONTINUITY.md` في commit `49ad6e86e1882f98867f21b79beda888d62e62a3`.
- رأس الفرع بعد تحديث سجل الاستمرارية: `49ad6e86e1882f98867f21b79beda888d62e62a3`.
- هذه مزامنة توثيقية فقط؛ لم تتغير ملفات التطبيق ولم تُشغّل اختبارات أو عمليات بناء.


## 20. تدقيق مصفوفة واجهة أدوار المؤسسة — 2026-12-18

- تمت مراجعة `HomeRoleAccess` و`InstitutionWorkspacePage` واختبار `home_role_access_test.dart` مع مسارات المؤسسة في `Program.cs` واستعلامات `InstitutionStore`.
- الأدوار الخمسة النشطة تفتح مساحة المؤسسة عند نشاط المؤسسة والعضوية ووجود `institutionId` صالح. الدعوات المعروضة من API مقتصرة على pending وغير المنتهية والمؤسسات النشطة؛ والقبول يعيد التحقق من هذه الشروط في SQL.
- المالك ومدير المؤسسة يديران الأعضاء؛ المدير الأكاديمي يستطيع إدارة ربط الأكاديميات مع المالك والمدير؛ المالية والمطّلع لا يحصلان على أدوات التعديل؛ نقل الملكية يظل للمالك فقط.
- شاشة المؤسسة تحتوي تقارير أكاديمية متعددة، لكنها لا توفر دفتر حسابات أو فواتير أو تسويات مؤسسية؛ Issue #304 ما زالت فجوة مفتوحة.
- اختبارات الدور مكتوبة لتغطية حالات الوصول والرفض، لكن لم يتم تشغيلها في هذه الجلسة. لا يوجد ادعاء نجاح Flutter/.NET/PostgreSQL build أو tests.
- تم توثيق النتائج في `PROJECT_CONTINUITY.md` في commit `5e2eb2ca3bc1c4f814d0cccc0792e50dd93a9569`.
- رأس الفرع بعد إضافة سجل التدقيق: `5e2eb2ca3bc1c4f814d0cccc0792e50dd93a9569`.


## 21. تدقيق تنقل الأدوار وإصلاح تحميل الصلاحيات — 2026-12-18

- راجعت `AcademiyatHomePage`, `AuthService.fetchCurrentUser()`, `/api/v1/auth/me`, `HomeRoleAccess` واختبارات صلاحيات الدور.
- وثّقت روابط المساحات بحسب أدوار الطالب والمدرس ومدير الأكاديمية والمؤسسة والمنشئ والمشرف العام في `PROJECT_CONTINUITY.md`.
- أصلحت تأخر ظهور روابط مساحات الأدوار: ملف الحساب والصلاحيات يُنشر الآن فور وصول `/auth/me`، بينما فحص مساحة المنشئ الاختياري يحدث لاحقاً ولا يحجب المساحات الأخرى.
- ملف التعديل: `frontend/academiyat_app/lib/screens/catalogue/home_page.dart`؛ commit الإصلاح `e9ca38adc29049c2c0d29573434f529bccfdb513`.
- توثيق المراجعة والإصلاح في `PROJECT_CONTINUITY.md` commit `e3b7d7def55004c74d7af28a64e78f32b5329f70`.
- لم تُشغّل اختبارات Flutter أو analyze أو build في هذه الجلسة؛ لا يُسجل نجاح تشغيل غير منفذ.


## 22. اختبار انحدار لتحميل مساحات الأدوار — 2026-12-18

- أضيف حقن اختياري لمحمّل ملف الحساب ومحمّل مساحة المنشئ في `AcademiyatHomePage` لتسهيل الاختبار الحتمي، مع الإبقاء على `AuthService` كمسار الإنتاج الافتراضي.
- أضيف اختبار widget يستخدم `Completer` لإثبات أن روابط الطالب تظهر قبل اكتمال فحص مساحة المنشئ، وأن رابط مالية المنشئ يظهر بعد نجاح ذلك الفحص.
- commits: `ef134049edad39f9dad5fceba6d3f096ac8288ea` (testability injection)، `584ce7d375b1890b8ca452ca7feeb7a354598b53` (regression test)، وتوثيق الاستمرارية `a1bdf966f1ccea031d60cd179d9f0e38b9357924`.
- لم يتم تشغيل الاختبار أو `flutter analyze` بعد؛ تمت مراجعة التعديلات ومراجع الملفات عبر GitHub فقط.


## 23. تشديد صلاحيات معرّف الأكاديمية — 2026-12-18

- إصلاح `HomeRoleAccess` لقبول معرّفات الأكاديميات غير الفارغة بعد `trim()` فقط، وتخزين القيمة بعد التطبيع؛ يمنع ذلك احتساب عضوية مدير أكاديمية ذات معرّف مسافات فقط كصلاحية واجهة.
- اختبار انحدار جديد يغطي `null` والسلسلة الفارغة والمسافات فقط، إضافة إلى المعرّف الصحيح المحاط بمسافات.
- commits: المصدر `9b87f3cd1e8a6c78a3b79b1e9df581d3d9dd9d85`؛ الاختبار `3584c4fb63bf335889cf7ed6e7054987013310d3`؛ سجل الاستمرارية `9f4f2e862c81994f1041aa8f62b287c203a07c6d`.
- التغيير دفاع إضافي في الواجهة ولا يحل محل التفويض الإلزامي في API/SQL.
- لم تُشغّل اختبارات Flutter أو `flutter analyze` أو build؛ لا يوجد إثبات نجاح تشغيل حتى الآن.


## 24. إصلاح دمج صلاحيات المدرّس ومدير الأكاديمية — 2026-12-18

- إصلاح حالة ترتيب العضويات في مساحة المدرّس: عضوية instructor قد تسبق عضوية academy_admin للأكاديمية نفسها، وكان إزالة تكرار الدورات يحتفظ بصلاحية أول عضوية فقط. أصبح تجميع الأكاديميات الإدارية النشطة مستقلاً عن ترتيب العضويات.
- تطبيع academyId ورفض القيم الفارغة، مع اختبار وحدات يغطي ترتيب العضويات، العضوية الإدارية الموقوفة، والمعرّف الفارغ.
- commits: 34460d75e45898b43b00e6e73417ab5da510e95e، 2772cb14852114b7685c103808df3aafe0f04f4e، 70c329037fa8fef70bd0c147c95df6f34af0f33c؛ توثيق الاستمرارية 132ffbd47d06bebc3b431acf87e685779a494912.
- لم يتم تشغيل Flutter tests أو flutter analyze أو build. يلزم التحقق التنفيذي قبل اعتبار الإصلاح ناجحاً.


## 25. حارس واجهة طلب سحب أرباح المنشئ — 2026-12-18

- مراجعة مصدرية لمسار creator finance وواجهات API وCreatorWorkspaceStore: طلب السحب يتطلب مساحة نشطة، والرصيد والتحفظات يحسبان ضمن معاملة مع قفل صف مساحة المنشئ؛ مراجعة طلبات السحب محمية بسياسة SuperAdmin.
- تحسين الشاشة لتعطيل زر طلب السحب عندما لا يوجد رصيد متاح برمز عملة صالح، وإظهار سبب واضح بدلاً من السماح بالنقر ثم إظهار تنبيه فقط.
- أضيف اختبار widget يثبت تعطيل الزر في حالة عدم وجود أرصدة.
- commits: 373e25db297d732f2f0888c9f91293237fe06f59 و eb50c160cc2e16ce1a090edbd5b67a5fc2caa1d8؛ توثيق الاستمرارية bee2e1d5e6f51db9302a7256211f0b1614081c98.
- لم يتم تشغيل الاختبارات أو flutter analyze أو build؛ يلزم التحقق التنفيذي.


## 26. اختبارات انتقال حالات طلبات سحب المنشئ — 2026-12-18

- عزل قواعد انتقال حالة طلب السحب في `CreatorPayoutTransitionPolicy` وربط `CreatorWorkspaceStore` بها بدلاً من إبقاء switch داخلي غير قابل للاختبار المباشر.
- أضيفت اختبارات لوثائق الانتقال الأربعة ومراحل الرفض، ومنع القفز بين الحالات، ومنع إعادة فتح الحالات النهائية، ورفض القيم الفارغة أو غير المعروفة.
- commits: `114d0dcf9736e29b644afe9a0346c477f178f3a5`، `9ceb75d2cd3d38aca9fa89b38f4f6d3595218568`، `6f90002daf6e664121677f219b5701ae6977c27c`؛ سجل الاستمرارية `e03567ff5808640136089b2aa96c6b066499996f`.
- لم يتم تشغيل `dotnet test` أو `dotnet build`؛ هذه تغطية اختبار مضافة وليست نتيجة تشغيل.


## 27. إصلاح شاشة مالية المنشئ وتحقق رموز العملات — 2026-12-18

- إصلاح ملف شاشة مالية المنشئ الذي كان يحتوي على Regex غير مكتمل وكتلة واجهة مكررة بعد إغلاق الصنف، وإزالة الجزء اليتيم لاستعادة بنية Dart سليمة.
- توحيد تطبيع رموز العملات إلى أحرف كبيرة مع قبول ثلاثة أحرف فقط؛ خيارات نافذة السحب تستبعد الرموز غير الصالحة وتزيل التكرار وترتب العملات.
- إضافة widget test يغطي رمزاً صغير الأحرف ورمزاً صحيحاً ورمزاً غير صالح.
- commits: اختبار `564f5a267bb7fd11ac8f3e9619d1a46abba0c204`؛ إصلاح المصدر `87acffc2ea8bd4bc4cdf3edfc92e3f19b9b6bb60`؛ استعادة `return ListView` وتنظيف المتغير غير المستخدم `255a94997101e50cea0e467a7f42b798dfa2300d` و`ddb6f4b9c741d4ebc43cfc87dd6ab1c53d6274b7`؛ تحديث الاستمرارية `c1f52ce76fe1846bc3b72eee0e4fd6d6c9fda916`.
- لم يتم تشغيل `flutter test` أو `flutter analyze` أو build؛ لا توجد نتيجة تنفيذ مؤكدة حتى الآن.


## 28. تشديد مسارات روابط قنوات YouTube — 2026-12-18

- إصلاح التحقق من رابط قناة YouTube لرفض مسارات handle ذات اللواحق مثل `/@academy/videos`، مع الإبقاء على صيغ القنوات المعروفة ذات المسارين.
- إضافة اختبارات انحدار للمسارات الفرعية والمتداخلة.
- commits: `9e94255e426ec6bfd5613209bb3073c5c354a828` (المصدر)، `b02ae0f49f69123d1a239a993ccde76f67ad8f5c` (الاختبارات)، `333ff66e7b21e01c377910448a607b2eeb1d5421` (الاستمرارية).
- لم يتم تشغيل `dotnet test` أو `dotnet build`؛ لا توجد نتيجة تنفيذ مؤكدة.


## 29. حدود وتطبيع مدخلات ملف المدرّس — 2026-12-18

- إضافة سياسة مستقلة للتحقق من رمز الدولة بصيغة حرفين ASCII، ووضع حدود للغات وأنماط التدريس والتصنيفات والمنطقة الزمنية.
- ربط السياسة بمخزن EducatorStore وإزالة القص الصامت للقوائم؛ توحيد country code وtimezone والتصنيفات قبل التخزين.
- إضافة اختبارات وحدات لرموز الدول، القيم Unicode غير المقبولة، والقوائم التي تتجاوز الحدود.
- commits: `88953b53f9f210000eb99b1f6b1c4f3d4521f5c5` (policy)، `f119e2b02cd3f1cf7cca3a4fab382f1f5bc26efc` (store)، `5b9bfa5236c40901e5ad39864bbf45ac511c6353` (tests)، `c7659cd68a9519cc0be5f96c511975186d45cfe3` (continuity).
- لم يتم تشغيل `dotnet test` أو `dotnet build`؛ لا توجد نتيجة تنفيذ مؤكدة.


## 30. إعادة تقديم طلب انتساب المدرّس — 2026-12-18

- السماح بإعادة تقديم طلب الانتساب بعد حالتي `rejected` و`ended` فقط، مع تصفير حقول الموافقة والتواريخ وإرجاع الحالة إلى `pending`.
- الطلبات المعلقة والنشطة والموقوفة لا تُفتح تلقائياً؛ عند التعارض لا يُرجع API نجاحاً بلا سجل.
- إضافة سياسة واختبارات حالات الانتساب.
- commits: `c6d798b72c856debdd557f923c988ba007bbdc82` (policy)، `d35bae0fe1aa5465d5597e3070bf92c607eee0c2` (store)، `e8321e70fb6dcbcc28c54f89fd77c263e8877da4` (tests)، `8e2fe536353c2e0c003c45f2b1fc27aec6eabea2` (continuity).
- لم يتم تشغيل `dotnet test` أو اختبارات PostgreSQL؛ يلزم التحقق التنفيذي.

## 31. تصحيح HTTP status عند تعطل تخزين المدرّس — 2026-12-18

- توحيد معالجة أخطاء واجهات الملف الشخصي، إرسال الملف للمراجعة، إضافة الشهادة، وطلب الانتساب.
- خطأ `database_unavailable` أصبح يرجع HTTP 503 بدلاً من 400، بينما أخطاء المدخلات تبقى 400.
- التغيير في `EducatorCreatorEndpoints.cs` عبر الدالة `ToEducatorStoreError`.
- commit: `6a5ad1a65b565cb5a433a8c6965c85a259b59a37`.
- لم يتم تشغيل `dotnet test` أو `dotnet build`.

## 32. توحيد رمز بلد إصدار الشهادة — 2026-12-18

- التحقق من `issuingCountry` في بيانات الشهادة المهنية باستخدام سياسة رمز الدولة ASCII ذات الحرفين.
- تطبيع القيمة بإزالة المسافات وتحويلها إلى uppercase قبل التخزين؛ القيم غير الصالحة تُرفض.
- إضافة اختبارات للقيم الصحيحة والاختيارية وUnicode والرموز غير المكتملة/الزائدة.
- commits: `9e8096f568180235d405eda0e9da24deac238e09` (المصدر)، `3632b4a2e2e595e42ce9d15a79e722e06628eecc` (الاختبارات).
- لم يتم تشغيل `dotnet test` أو `dotnet build`.


## متابعة 2026-12-18 — استعادة كلمة المرور وتغطية الترحيل

- تمت مراجعة تنفيذ استعادة كلمة المرور في API وFlutter والبريد والترحيل.
- أُضيف إلى `SqlMigrationIntegrationTests` التحقق من ترحيل `20261218_auth_password_reset_tokens` والجدول والفهرس، وصُحح العدد المتوقع للترحيلات من 21 إلى 22.
- أُضيف اختبار تكاملي PostgreSQL لدورة الرمز أحادي الاستخدام وإبطال الجلسات والتحقق من كلمة المرور الجديدة.
- commits: `2535b8015635ddb5c5b11f7fb237e5d07f40df30`, `12c8b869e239baa8cd650fee8b3b4cefffc1b527`, وتحديث سجل الاستمرارية `7a96508e41ebdd8834290694566555988fbc2b56`.
- تم تحديث وصف PR #303 ليطابق الحالة الفعلية. PR ما زال Draft/open/unmerged.
- **غير منفذ بعد:** الاختبارات لم تُشغّل، ولا يوجد artifact بناء جديد. عائق GitHub Actions هو منع بدء الوظائف بسبب مشكلة مدفوعات الحساب/حد الإنفاق كما ورد في annotation الفعلي.
- **العمل التالي:** تنفيذ دفتر مالي مستقل للمؤسسات، وليس إعادة استخدام دفتر أرباح المنشئين؛ يجب أن يراعي عزل المؤسسة والأكاديميات المرتبطة بها، القيود غير القابلة للتعديل، التسويات، الاسترداد، الصرف، idempotency والتدقيق.
- التحقق من البريد ما زال فجوة منفصلة.


## متابعة 2026-12-18 — تنفيذ الدفتر المالي المؤسسي

- إضافة ترحيل دفتر مالي مستقل للمؤسسات: قيود append-only، فهارس، مفاتيح idempotency، trigger لتسجيل إيراد الطلب عند انتقاله إلى paid، وسجل تدقيق.
- إضافة API لقراءة القيود مع pagination وفلاتر التاريخ/العملة، وتسجيل المصروفات والمدفوعات الخارجة والتسويات، وتسجيل الاستردادات التي نُفذت خارج المنصة.
- التحقق من صلاحيات `institution_owner`, `institution_admin`, `institution_finance` على الخادم؛ رفض `institution_academic_manager` و`institution_viewer` ومنع الوصول عبر المؤسسات.
- إضافة واجهة Flutter للدفتر المالي وربطها بصفحة المؤسسة فقط للأدوار المصرح لها، مع فلاتر العملة والتاريخ، والأرصدة المنفصلة، pagination، إضافة قيد، وتسجيل استرداد.
- إضافة اختبارات PostgreSQL وFlutter تغطي migration/trigger، صلاحيات الأدوار، عزل المستأجرين، idempotency، سقف الاسترداد، حالة الطلب، القيود غير القابلة للتعديل، والعملات والتاريخ.
- توثيق قواعد الدفتر في `docs/institutions/finance-ledger.md`.
- الإيرادات المسجلة هي إجمالي طلبات الشراء؛ لا توجد افتراضات لعمولة أو ضريبة أو صافي تسوية. الاسترداد يسجل عملية خارجية مكتملة ولا ينفذ تحويل أموال.
- لا توجد إعادة معالجة تاريخية تلقائية عند ربط أكاديمية بمؤسسة.
- **لم يتم تشغيل الاختبارات أو البناء بعد**؛ لا يثبت وجود نسخة قابلة للتثبيت. عائق بدء GitHub Actions ما زال بحاجة إلى إعادة تحقق على الرأس الحالي.


### متابعة 2026-12-18 — عكس القيود

- إضافة علاقة `reversal_of_entry_id` وفهرس unique يمنع وجود أكثر من قيد عكسي للقيد نفسه.
- إضافة View يحسب الحالة `posted` أو `reversed` من وجود قيد مقابل؛ لا يتم تحديث أو حذف السجل الأصلي.
- إضافة API وواجهة Flutter لعكس المصروفات وعمليات الصرف والتسويات اليدوية بقيد مقابل بنفس العملة والمبلغ والاتجاه المعاكس.
- لا يمكن عكس إيرادات الطلبات أو قيود الاسترداد بهذه العملية؛ لكل منها مسار تسوية منفصل.
- إضافة تغطية اختبارية للعكس الأحادي، idempotency، منع التكرار، حالة القيد والأرصدة. لم يتم تشغيل الاختبارات بعد.


### حسابات المؤسسة

- إضافة `institution_finance_accounts` وربط القيود بحساب مؤسسي محدد، مع إنشاء حسابات نظام تلقائياً حسب فئة القيد والعملة، وعدم مشاركة الحسابات بين المؤسسات.
- أنواع الحسابات الحالية: إيرادات الدورات، الاستردادات، المصروفات، الصرف، والتسويات.
- إضافة accountId/accountKey/accountName إلى سجلات API واختبار ربط إيراد الدورة بحسابه.


### تصدير كشف المالية

- إضافة نقطة API لتصدير CSV مع نفس تفويض المؤسسة وفلاتر العملة والتاريخ، وحد أقصى 10,000 قيد في الملف.
- إضافة زر تصدير في Flutter وحفظ عبر FilePicker.
- إضافة اختبار Widget لمسار التصدير. لم يتم تشغيل الاختبار أو اختبار الملف على Windows/Web بعد.


## متابعة 2026-12-18 — تأكيد البريد الإلكتروني

- إضافة جدول رموز تأكيد البريد مع token hash فقط، صلاحية 24 ساعة، إبطال الروابط القديمة، واستخدام أحادي.
- إضافة خدمة تخزين وإرسال عبر Resend، وواجهات طلب/إعادة إرسال الرابط وتأكيده.
- منع تسجيل الدخول قبل تأكيد البريد، وإرجاع 202 من التسجيل دون إصدار جلسة، وإبطال refresh للحسابات غير المؤكدة.
- إضافة شاشة Flutter لتأكيد البريد وإعادة الإرسال، وربط التسجيل وروابط الويب.
- إضافة اختبارات PostgreSQL وsender وFlutter، وتوثيق `docs/auth/email-verification.md`.
- لم يتم تشغيل الاختبارات أو البناء بعد؛ إعدادات Resend ورابط HTTPS لازمة قبل التشغيل الفعلي.

## 2026-12-18 — Finance idempotency concurrency hardening

- Static review identified a race between concurrent first-use requests sharing a tenant-scoped idempotency key.
- Added a PostgreSQL transaction advisory lock, scoped by institution ID and idempotency key, before idempotency lookups in manual entry, refund, and reversal operations.
- Added a PostgreSQL integration test that submits two identical manual-entry requests concurrently and asserts both return the same ledger entry ID.
- Commits: `966d4bc496c20839031951a27c1273ad66d2c3d4`, `da8bb2e0234a1c05d1a0df1f6d4ea2a06c86375b`.
- Tests/builds remain unexecuted; GitHub Actions has no run associated with the latest head yet. Do not treat this implementation or test addition as verified.

## 2026-12-18 — Multi-currency ledger isolation test

- Added PostgreSQL integration coverage that records USD revenue and a EUR expense for the same institution.
- The test verifies a USD ledger filter restricts displayed entries to USD while currency balances remain separately represented for USD and EUR; no cross-currency aggregation or FX conversion is introduced.
- Test commit: `a83a4dc5e8c2749938b2e03e9db888516f006170`; continuity note commit: `860797421e87bc54abd59ac11087fbf7ae3cdece`.
- Test is added but not executed; no runtime validation is claimed.


## 2026-12-18 — تدقيق صلاحيات المالية المؤسسية

- تمت مراجعة تطابق أدوار الوصول المالي في Flutter وAPI ومخزن PostgreSQL: المسموح owner/admin/finance فقط، مع تحقق خادمي من نشاط الحساب والعضوية والمؤسسة ونطاق المؤسسة.
- تمت إضافة سجل التدقيق التفصيلي إلى `PROJECT_CONTINUITY.md` (section 17).
- هذه مراجعة مصدر؛ لم تُشغّل اختبارات أو عمليات بناء، ولا يوجد Artifact إصدار مثبت.


## 2026-12-18 — حماية تقارير المؤسسة للحسابات النشطة

- إصلاح فحص التفويض في استعلامات تقارير المؤسسة الستة ليتطلب حساباً نشطاً إلى جانب عضوية ومؤسسة نشطتين.
- إضافة حالة انحدار PostgreSQL تعطل حساب عضو مؤسسي وتتحقق من رفض قراءة التقرير، ثم تعيد تفعيله لبقية الاختبار.
- لم يتم تشغيل الاختبار أو بناء .NET حتى الآن.


## 2026-12-18 — استكمال حماية عضويات المؤسسة

- فرض نشاط الحساب عند قراءة المؤسسات المرتبطة، وقائمة الأعضاء، وعرض الدعوات، وقبولها أو رفضها.
- إضافة اختبار انحدار لتعطيل حساب مالك والتحقق من منع قراءة مساحة المؤسسة، ثم إعادة تفعيله ضمن الاختبار.
- لم تُشغّل اختبارات التكامل أو عمليات البناء حتى الآن.


## 2026-12-18 — إغلاق مسارات الحسابات المعطلة المتبقية

- فرض نشاط الحساب في استعلامات الأكاديميات المرتبطة وتحديث ملف المؤسسة وإدارة العضويات والدعوات ونقل الملكية وربط الأكاديميات.
- إضافة تحقق في fallback لتقرير اتجاه التسجيل، واختبار تكاملي لمحاولات التعديل والربط من حساب مالك معطل.
- لم تُشغّل الاختبارات أو عمليات البناء بعد.


## 2026-12-18 — تدقيق حواجز الأدوار والتحقق المركزي

- مراجعة سياسات مصادقة واجهات المؤسسة وحماية عمليات الإدارة بسياسة SuperAdmin.
- تأكيد أن التحقق من JWT يعيد قراءة الدور العالمي الحالي ويتطلب حساباً نشطاً، وأن حواجز إدارة الأكاديمية والمقرر تفحص نشاط الحساب والأكاديمية وصلاحيات الخادم.
- تسجيل ملاحظة دفاعية: دوال إدارية في طبقة التخزين تعتمد حالياً على حواجز endpoint، ويستحسن تقوية التفويض داخل طبقة التخزين قبل إعادة استخدامها من مسارات داخلية أخرى.
- مراجعة مصدرية فقط؛ لم يتم تشغيل الاختبارات أو البناء.


## 2026-12-18 — توثيق مصفوفة صلاحيات المؤسسة

- إضافة مرجع موحد لصلاحيات أدوار المؤسسة الخمسة، مع فصل صلاحيات SuperAdmin عن صلاحيات أعضاء المؤسسة.
- مطابقة المصفوفة مع واجهة Flutter والحواجز الخادمية والاختبارات الموجودة؛ الاختبارات لم تُشغّل بعد.


## 2026-12-18 — تجهيز واجهة Flutter أولاً

- حصر 45 شاشة في تطبيق Flutter الإنتاجي وتوثيقها في `docs/frontend/flutter-readiness.md`.
- إصلاح تحديث صلاحيات التنقل بعد تسجيل الدخول من القائمة الجانبية وإضافة اختبار widget للتدفق.
- جعل شاشة انتساب المدرّس قابلة للاختبار بإدخال HTTP والجلسة، وإضافة اختبارات نجاح وفشل/إعادة المحاولة.
- لم يتم تشغيل Flutter analyze أو tests أو builds؛ الواجهة ليست معتمدة بعد للتسليم.


### استكمال فحص الواجهة

- فحص نمطي لجميع ملفات الشاشات الـ45: لا توجد مطابقات TODO/FIXME/UnimplementedError أو معالجات onPressed/onTap فارغة حرفياً.
- عدد ملفات الشاشات 45 وعدد ملفات الاختبار 63؛ لا يغني ذلك عن تشغيل الاختبارات أو اختبار تدفقات الاستخدام الحقيقية.


- مراجعة اختبار شاشة الانتساب: ضبط فحص حالة الانتساب ليتوافق مع النص المركّب في عنصر القائمة؛ لم يتم تشغيل الاختبار بعد.


### Flutter — متابعة دورة مراجعة إضافية

- تدقيق توافق API لشاشة انتساب المدرّس مع endpoint وخدمة الأكاديميات.
- توحيد auth route في شريط الزائر، وإصلاح بدء تشغيل الفيديو بعد التخلص من الصفحة.
- إضافة اختبار انتهاء جلسة HTTP 401 وتنظيف الرمز.
- لم يتم تشغيل Flutter tests/analyze/format أو بناء أي منصة.


### Flutter — مشغل الفيديو

- حماية تهيئة مشغل الدروس من الروابط الفارغة وغير المدعومة أو التي لا تحتوي مضيفاً صالحاً، ومعالجة أخطاء التشغيل والإيقاف المؤقت.
- إضافة اختبارات Widget مستقلة لحالات URL غير صالح، وإغلاق فجوة غياب اختبار مباشر لملف شاشة الفيديو ضمن جرد 45 شاشة.
- الاختبارات مضافة للمستودع ولم تُشغّل بعد؛ لا توجد نتيجة نجاح بناء أو تحليل.

- تحديث جرد اختبارات Flutter: 64 ملف اختبار، مع ملف اختبار شاشة مباشر لكل واحدة من الشاشات الـ45. التغطية الجديدة لمشغل الفيديو تختبر رفض الروابط غير الصالحة فقط؛ نجاح تشغيل الوسائط ودورة حياة المتحكم يحتاجان اختباراً تكاملياً إضافياً. لم يتم تشغيل الاختبارات.
### Flutter — حماية فتح ملفات PDF

- أضفت اختباراً إضافياً للجلسات المباشرة يرفض روابط HTTPS التي تتضمن اسم مستخدم أو كلمة مرور داخل الرابط، ويتأكد من عدم تمريرها إلى أداة فتح الاجتماع.

- قيدت عارض PDF على روابط HTTPS مطلقة ذات مضيف صالح، ورفضت روابط HTTP والروابط المشوهة أو التي تتضمن بيانات اعتماد ضمن الرابط قبل استدعاء عارض النظام.
- أضفت حراسة للفتح التلقائي بعد بناء الصفحة ولمنع تكرار عملية الفتح أثناء تنفيذها، مع اختبارات Widget للتحقق من رفض الروابط غير الآمنة وعدم تمريرها إلى أداة الفتح.
- راجعت عقد الوسائط في \`Program.cs\` وتأكدت أن رابط PDF الصادر من الخادم يحمل صلاحية قصيرة العمر في query لأن العارض الخارجي لا يرسل Authorization headers، بينما يبقى فيديو الدرس على ترويسة Authorization.
- الاختبارات مضافة ولم تُشغّل؛ لم يتم بعد اختبار فتح PDF فعلياً على Windows أو Android أو iOS.

### Flutter — تسليم الاختبارات وإظهار النتيجة

- طابقت جسم طلب تسليم الاختبار مع عقد الخادم SubmitAssessmentRequest؛ أصبح الطلب يرسل قاموس answers فقط، بمفاتيح معرّفات الأسئلة وقيم نصية على شكل قوائم، بينما تبقى معرفات الأكاديمية والدورة والمستوى ضمن المسار.
- حسّنت النتيجة لتعرض الدرجة المحصلة من الدرجة القصوى وحالة الاجتياز/عدم الاجتياز وفق حقول الخادم، دون افتراض وجود حقل الحالة في كل استجابة.
- أضفت حقن عملية التسليم واختبارات تغطي تحويل الإجابات، والنجاح، وعدم الاجتياز، ومنع إعادة التسليم بعد النجاح.
- الاختبارات لم تُشغّل بعد؛ لم يتم التحقق من اتصال API أو التصحيح الفعلي أثناء التشغيل.

- عالجت احتمال استدعاء setState أو تحديث TextEditingController بعد إغلاق محرر المحتوى أثناء تحميل المستوى؛ أضيف فحص mounted قبل استخدام البيانات، واختبار رجعي لإغلاق الصفحة قبل اكتمال التحميل. لم يتم تشغيل الاختبار بعد.


## 2026-12-18 — تقييد إعادة إرسال رسائل التحقق واستعادة كلمة المرور

- راجعت مساري إصدار رموز البريد في `EmailVerificationStore.CreateTokenAsync` و`IdentityStore.CreatePasswordResetTokenAsync`. كان كل طلب جديد يستطيع إبطال الرمز السابق وإصدار رمز آخر دون حد زمني خاص بالحساب؛ محدد الطلبات حسب IP وحده لا يمنع إعادة الإرسال عبر عناوين مختلفة.
- أضفت قفل صف المستخدم الموجود مسبقاً لتسلسل طلبات الحساب نفسه، ثم فرضت مهلة دقيقة واحدة بين الإصدارات وحداً أقصى خمسة رموز خلال نافذة متحركة مدتها ساعة لكل حساب.
- عند بلوغ الحد، تعيد طبقة التخزين نتيجة محايدة بلا رمز أو بريد؛ تبقى استجابة HTTP العامة غير كاشفة لوجود الحساب.
- وسّعت اختبارات PostgreSQL القائمة لتغطي الرفض الفوري، السماح بعد انتهاء المهلة، تدوير الرمز، رفض الرمز السابق، والحد الخامس خلال الساعة لكل من التحقق والاستعادة.
- commits: `fec525842ef36681e8da4ee801a57bd42d73877b` (التحقق)، `9efe0942f663e0a7730806ab4bc8540adbdbf74b` (استعادة)، `88cf7cd6dc66ee48353ae7fa70ca130d42658881` و`b77ee39bbbd1e7ad76792fc2e9903beb8585042d` و`3e08a00dc33fe413cddacd68f6e8b694c2e8b9ad` (اختبارات PostgreSQL).
- **حالة التحقق:** تمت مراجعة الشيفرة وتحديث الاختبارات فقط. لم يتم تشغيل .NET build أو PostgreSQL integration tests أو Flutter tests؛ GitHub Actions ما زال يحتاج إزالة قيد الحساب قبل إثبات التنفيذ. لا تعتبر هذه الخطوة اجتيازاً لاختبارات الأمان أو جاهزية إنتاجية.
- **الخطوة التالية:** تشغيل اختبارات PostgreSQL على قاعدة اختبار نظيفة، ثم .NET build/test وFlutter format/analyze/test، ومعالجة أي نتائج فعلية قبل إغلاق Issue #289 أو اعتماد الإصدار.


## 2026-12-18 — إصلاح واختبار واجهة استعادة كلمة المرور

- اكتشفت في `ForgotPasswordPage` وجود تسلسلات `\\n` حرفية داخل قائمة عناصر Flutter عند عرض حالة نجاح إعادة التعيين؛ كانت تجعل ملف Dart غير صالح للتحليل. استبدلتها بفواصل أسطر فعلية وأعدت فحص المقطع المصدر.
- أضفت حقن `AuthService` عبر المُنشئ بدلاً من إنشاء الخدمة داخل State مباشرة، بما يسمح باختبار مسارات الطلب والتأكيد دون اتصال شبكي أو تخزين حقيقي.
- أضفت اختبارات Widget لتأكيد إرسال البريد عبر الخدمة، وعرض رسالة عامة لا تكشف وجود الحساب، وتأكيد الرمز وكلمة المرور، وعرض خطأ الرمز غير الصالح.
- حالة التنفيذ: التعديل والاختبارات محفوظة في GitHub؛ لم يتم تشغيل `dart format` أو `flutter analyze` أو اختبارات Flutter بسبب عدم توفر بيئة المستودع محلياً في هذه الجلسة، ولا تزال GitHub Actions تفشل قبل بدء أي خطوة. لا تعتبر الاختبارات ناجحة حتى تشغيلها.


## 2026-12-18 — توسيع اختبارات استعادة كلمة المرور

- أضيف اختبار Widget لمحاكاة تعطل خدمة إرسال البريد، والتحقق من عرض رسالة الخطأ ثم نجاح إعادة المحاولة عند عودة الخدمة.
- أضيف اختبار تحقق محلي يرفض كلمة المرور الأقصر من 12 محرفاً قبل استدعاء API.
- أصبح ملف اختبارات شاشة الاستعادة يحتوي ثمانية سيناريوهات Widget (شاشة الطلب، رابط الاستعادة، الطلب الناجح، فشل التسليم وإعادة المحاولة، كلمة مرور قصيرة، تأكيد ناجح، رمز مرفوض، والعودة).
- هذه تغطية مصدرية فقط؛ لم يتم تشغيل Flutter test أو analyze بسبب فشل تخصيص Runner قبل بدء الخطوات.


## 2026-12-18 — تصحيح اختبارات دفتر مالية المؤسسات

- راجعت تسلسل القيود في اختبار PostgreSQL لدفتر مالية المؤسسة، ووجدت أن توقعات العدد والرصيد وتصدير CSV لم تكن تحتسب قيود المصروف الإضافي، ومفتاح منع التكرار، والطلبين المتزامنين اللذين ينتجان قيداً واحداً.
- صححت التوقعات إلى 9 قيود إجمالاً، وصافي رصيد USD بمقدار -425 وحدة صغرى، و7 قيود في تصدير USD؛ الحساب يجمع كل عمليات الإنشاء الفعلية، بما فيها قيد العكس.
- أضفت اختبار إعادة إرسال استرداد بالمفتاح نفسه بحيث يعيد معرّف القيد السابق، واختبار تعارض المفتاح نفسه عند تغيير المبلغ دون إنشاء قيد إضافي.
- لم يتغير كود دفتر الأستاذ أو حركة الأموال؛ التغييرات في اختبارات التكامل فقط.
- لم يتم تشغيل PostgreSQL integration tests بعد، لذلك هذه مراجعة وتصحيح للتوقعات في المصدر وليست نتيجة تنفيذ ناجح.


## 10. مراجعة متابعة — 2026-12-18

- تمت مراجعة PR #303 والفرع مباشرة عند الرأس `7ceac43b21233c1678ddfaaf787826cf407dd9e4`. PR مفتوح وغير مدمج.
- أحدث تشغيل Academiyat CI تمت مراجعته: run ID `50335469156` / run number 6702؛ انتهى بالفشل في الوظائف الست، وكلها تعرض `steps: null`. لا توجد نتائج بناء أو اختبار قابلة للاستنتاج من هذا التشغيل. commit status ما زال pending بلا statuses.
- مراجعة مصدرية لاختبار دفتر مالية المؤسسات أكدت اتساق توقعات القيود الحالية: 9 قيود إجمالية، USD = -425 minor units، GBP = 1000 minor units، وتصدير USD يحتوي 7 قيود. اختبار إعادة الاسترداد بالمفتاح نفسه وتعارض المبلغ موجود.
- تمت مراجعة migration واختبارات Flutter المالية. الاختبارات تغطي role denial، أرصدة العملات المنفصلة، المصروفات، الاستردادات الخارجية المكتملة، الفلترة، العكس، والتصدير. لم يتم تشغيل أي منها في هذه المراجعة.
- لا يوجد تعديل برمجي أو artifact في هذه الدفعة. لا يزال قيد GitHub Actions المرتبط بمدفوعات الحساب/حد الإنفاق عائقاً مؤكداً سابقاً من Annotation رسمي أرسله مالك الحساب.
- قرار التسليم: غير جاهز. بعد معالجة Billing/spending يجب تشغيل Smoke Test ثم CI الكامل، ومعالجة أي أخطاء فعلية تظهر في سجلات التنفيذ.



## 11. مصفوفة صلاحيات مطّلع المؤسسة — 2026-12-18

- تمت إضافة اختبارات تكامل لدور `institution_viewer`: يسمح بالقراءة في الأعضاء والأكاديميات والتقرير العام، ويرفض تعديل الملف ودعوة الأعضاء وتغيير ارتباط الأكاديميات.
- التعديل في الاختبارات فقط، ولم يتم تشغيلها لعدم توفر تشغيل CI فعلي مع خطوات.
- أحدث CI قبل هذا التغيير فشل في الوظائف الست مع `steps: null`؛ لا توجد نتائج تنفيذ شيفرة لتقييمها.


### متابعة CI بعد commit مصفوفة المطّلع

- run 6710: فشل Windows وiOS دون تسجيل خطوات، بينما أربع وظائف كانت queued وقت الفحص.
- run 6709: فشلت أربع وظائف دون تسجيل خطوات، وبقيت وظيفتا API وFlutter queued وقت الفحص.
- الحالة مختلطة وغير نهائية؛ لا توجد سجلات خطوات تسمح بتشخيص خطأ برمجي. يلزم إعادة الفحص عند اكتمال الوظائف.


### تصحيح اختبار نقل ملكية المؤسسة

- صححت تعارضاً بين اختبار التكامل وشرط الإنتاج: نقل الملكية لا يقبل `institution_viewer`؛ يجب أن يكون المستلم عضواً نشطاً بدور `institution_admin`.
- الاختبار يتحقق الآن من رفض viewer، ثم سحب عضويته وإعادة دعوته كمدير وقبول الدعوة قبل إتمام النقل. أضيف تحقق `same_owner`.
- تعديل اختباري فقط؛ لم يتم تشغيله لعدم توفر تنفيذ CI فعلي.


### متابعة CI ومراجعة مصفوفة واجهة المؤسسة

- CI على commit تصحيح الملكية فشل في الوظائف الست دون خطوات مسجلة (steps: null).
- تشغيل PR/Push الأحدث على الرأس الحالي لم يكن مكتملاً وقت المراجعة؛ حالات queued وفشل بلا خطوات، لذلك لا توجد نتيجة تنفيذ قابلة للتحليل.
- راجعت تغطية مصفوفة Flutter الحالية للأدوار الخمسة، ولم أجد فجوة مؤكدة تستدعي تعديل الواجهة في هذه الدفعة.


### تدقيق نقل ملكية المؤسسة وتشغيلات CI الأخيرة — 2026-12-18

- طابقت تنفيذ `TransferOwnershipAsync` مع اختبار PostgreSQL ومسار API. رموز `same_owner` و`new_owner_must_be_active_member` و`institution_owner_required` متسقة مع التنفيذ وتحويل HTTP.
- التحقق من المستلم يشترط عضوية نشطة بدور `institution_admin` وحساباً نشطاً. يجري تحديث دور المالك السابق إلى مدير ثم ترقية المستلم إلى مالك ضمن معاملة واحدة، مع قفل صف المؤسسة وكتابة سجل التدقيق.
- migration تفرض مالكاً نشطاً واحداً عبر فهرس فريد جزئي؛ ترتيب تحديث الأدوار متوافق مع القيد.
- لم يظهر تناقض إضافي يستدعي تعديل المصدر. هذه مراجعة ثابتة للشيفرة وSQL وليست اختباراً منفذاً.
- run 6721 و6720 انتهيا بالفشل؛ وظائف run 6721 الست تعرض `steps: null`، أي لا توجد خطوات build/test مسجلة. run 6719 أُلغي. لا توجد نتيجة CI خضراء.
- PR #303 ما زال مفتوحاً بوضع Draft وغير مدمج. لا توجد حزمة إصدار مؤكدة.


### إصلاحات CI من السجلات التفصيلية — 2026-12-18

- سجل تشغيل PR كشف 77 ملف مقرر فعلياً مقابل 68 مقرراً في كتالوج البرمجة؛ الزيادة بسبب 9 ملفات قديمة محفوظة وغير مرتبطة بالكتالوج. تم تعديل خطوة CI لعدّ المقررات والمستويات التي يشير إليها الكتالوج فعلياً، دون حذف المحتوى القديم.
- أصلحنا خطأ تعبير تقسيم الكلمات في محرك توصية الدورات، الذي كان يمنع مطابقة الكلمات الإنجليزية والعربية؛ النمط أصبح يفصل الكلمات بدلاً من التقاط الجملة كلها.
- فشل استعادة API بسبب NU1510 وNU1902 وNU1903 على `Microsoft.Extensions.Identity.Core 10.0.0`. أزيل مرجع الحزمة الزائد ورُقي JwtBearer إلى 10.0.16 لتجنب إصدار Identity Core المتأثر.
- commits: `a2f777c`, `d8268d7`, `d3d6355`.
- لم تُنفذ بعد إعادة الاختبارات على هذه التغييرات؛ ننتظر CI الجديد. لا تزال PR #303 مفتوحة Draft وغير مدمجة.


### إصلاحات متابعة CI — Flutter audit وNuGet

- اختبارات خدمة التوصيات نجحت في تشغيل PR 6731 بعد تصحيح tokenizer.
- أصلحنا false positive في ماسح الاعتماديات الذي كان يخلط بين callback type في Dart ومنشئ JavaScript Function، بتقييد الفحوصات حسب امتداد اللغة وإضافة اختبارات ذاتية.
- كشف تحديث JwtBearer إلى 10.0.16 تبعية Tokens.Jwt قديمة 8.14.0 وحزمة Microsoft.Bcl.Cryptography 10.0.2 المتأثرة بثغرة؛ تم تحديثها إلى 8.19.2 و10.0.16.
- ما زال فحص التزام ملفات المناهج المولّدة يفشل لأن المستورد ينشئ ملفات split ويغير فهرس المقررات داخل Runner. لا يتم تجاوز هذا الفحص أو حذف المقررات القديمة دون استراتيجية تحفظ المحتوى.
- commits: `3f2ed72`, `83bc104`. لا توجد حتى الآن نتيجة CI خضراء نهائية على هذه التغييرات.


### حماية المقررات القديمة في مستورد المناهج — 2026-12-18

- أصلحنا سلوك المستورد الذي كان يستبدل قائمة البرمجة بالكامل ويزيل 9 مقررات قديمة من فهرس المحتوى. أصبح يحافظ على المقررات غير الداخلة في دفعة الاستيراد ويضيف/يحدّث المقررات المستوردة فقط.
- عدادات التحقق أصبحت تقيس مجموعة المصدر المستورد (68 مقرراً و340 مستوى) تحديداً، مع بقاء المقررات القديمة في الكتالوج. أضيف اختبار انحدار لحماية المقررات القديمة وحالة نشر المقرر الموجود.
- commits: `bef5c31`, `5c14615`, `ca22bc7`, `acd98ba`. انتظار تحقق CI على الرأس الجديد.


### CI: حفظ مخرجات المنهج المولّدة

- سبب فشل guard كان وجود 68 ملف course و340 ملف level مولّدة داخل Runner وغير محفوظة في Git، إضافة إلى تحديث فهرس المقررات. هذه الملفات مطلوبة لتشغيل المحتوى.
- أضيف مسار CI على أحداث push لإيداع المخرجات الحتمية آلياً عند وجود تغييرات، ثم إطلاق تحقق جديد على commit الناتج. أحداث PR وworkflow_dispatch تبقى قراءة فقط ولا تكتب إلى الفرع.
- صلاحيات workflow أصبحت `contents: write` و`actions: write`، والكتابة محصورة بشرط حدث push. commit: `e336fbe`.
- ينتظر هذا التعديل تحقق GitHub Actions وصلاحيات حماية الفرع؛ لم يثبت نجاحه بعد.


### متابعة Flutter — تقليل طلبات مساحة المدرّس — 2026-12-18

- عالجت تكرار طلب فهرس الدورات عندما يملك الحساب أكثر من انتساب نشط في الأكاديمية نفسها. أصبحت مساحة المدرّس تجمع معرّفات الأكاديميات النشطة الفريدة وتحافظ على ترتيب أول ظهور قبل إرسال طلب HTTP، مع استمرار حساب صلاحية مدير الأكاديمية بصورة مستقلة.
- أضيف اختبار لوظيفة استخراج المعرّفات يغطي التكرار، العضويات غير النشطة، المسافات، وترتيب النتائج.
- التغيير المصدر والاختبار محفوظان في فرع PR #303. لم يتم تشغيل Flutter formatter أو analyzer أو الاختبارات؛ لا يُعد ذلك تحققاً ناجحاً.


### متابعة Flutter — دورة حياة محرر المستوى المرئي — 2026-12-18

- اكتشفت أن محرر المستوى المرئي كان ينتظر تحميل البيانات ثم يحدّث `_raw` والقوائم وTextEditingController قبل فحص `mounted`. إذا أغلق المستخدم المحرر أثناء بطء الشبكة، فقد يكتب الرد المتأخر إلى عناصر تم التخلص منها.
- نقلت فحص `mounted` إلى ما بعد اكتمال جلب المستوى مباشرة وقبل أي تعديل للمتحكمات أو مسودات الوحدات والدروس.
- أضفت اختباراً يفتح المحرر بتحميل مؤجل، ثم يغادره ويكمل Future بعد الإغلاق، ويتحقق من عدم ظهور استثناء أو إعادة عرض المحرر.
- الاختبار محفوظ ولم يُشغّل؛ لا توجد نتيجة Flutter تنفيذية في هذه الجولة.


### متابعة Flutter — دورة حياة اختيار مستند اعتماد المدرّس — 2026-12-18

- عالجت حالة إغلاق صفحة الاعتمادات أثناء انتظار نافذة اختيار ملف PDF. كانت النتيجة المتأخرة قد تصل ثم يستدعي الكود `setState` قبل التحقق من `mounted`.
- أضيف فحص `mounted` قبل أي تحديث للواجهة أو بدء رفع الملف، وأصبحت دالة اختيار الملف قابلة للحقن للاختبار الحتمي.
- أضيف اختبار Widget يؤجل نتيجة منتقي الملفات، يغادر الصفحة، ثم يعيد ملفاً بعد التخلص من الصفحة ويتحقق من عدم وقوع استثناء أو بدء تدفق الرفع.
- الاختبار محفوظ ولم يُنفذ بعد؛ لا ندعي نجاح Flutter tests أو analyzer.


### متابعة Flutter — تحمل اختلاف تنسيق مؤشرات تقدم الطلاب — 2026-12-18

- عالجت تعطل قائمة تقدم الطلاب عند وصول بعض المؤشرات الرقمية كنصوص أو قيم غير صالحة. أصبحت الشاشة تقبل الأرقام والنصوص الرقمية، وتتعامل بأمان مع القيم الاختيارية المشوهة بدلاً من إسقاط عرض قائمة الطلاب كلها.
- بقيت نسبة الإنجاز محصورة بين 0 و100، وتظهر العلامة غير المتاحة بشرطة بدلاً من استثناء.
- أضيف اختبار Widget يغطي النصوص الرقمية والقيم خارج النطاق والمؤشرات الاختيارية غير الصالحة. الاختبار محفوظ ولم يُنفذ بعد؛ لا ندعي نجاح Flutter tests أو analyzer.


### متابعة Flutter — مطابقة معرّف الطالب مع عقد API — 2026-12-18

- عند مراجعة مساري API لتقدم الطلاب (المدرّس ومدير الأكاديمية)، تأكدت أن الاستجابة تسمي معرّف الحساب `studentId`، بينما بطاقة Flutter لم تكن تستخدم هذا الحقل عند غياب البريد الإلكتروني.
- أضفت `studentId` إلى ترتيب الحقول الاحتياطية لاسم الطالب، مع الإبقاء على التوافق مع `userId` القديم ومعرّف التسجيل.
- أضيف اختبار Widget لسجل طالب مطابق لعقد API دون بريد إلكتروني. الاختبار محفوظ ولم يُشغّل بعد.

### متابعة Flutter — منع تكرار طلب انتساب المدرّس — 2026-12-19

- أضفت حارساً يمنع بدء طلب انتساب جديد إذا كان طلب سابق قيد الإرسال، مع فحص بقاء الصفحة بعد استرجاع رمز الدخول وقبل تنفيذ POST.
- أضفت اختبار Widget يؤخر استجابة POST، ويحاول إرسال الطلب مرة ثانية أثناء الانشغال، ويتحقق من عدم إرسال أكثر من طلب واحد.
- في الجولة السابقة أضيف أيضاً ترتيب أجيال التحميل لمنع استجابة تحديث قديمة من الكتابة فوق أحدث قائمة أكاديميات.
- التغييرات محفوظة في فرع PR #303، لكن الاختبارات لم تُشغّل بعد؛ لا ندعي نجاح Flutter formatter أو analyzer أو الاختبارات.

### متابعة Flutter — منع تكرار إرسال اعتماد المدرّس — 2026-12-19

- أضفت مجموعة لحفظ معرّفات الاعتمادات الجاري إرسالها للمراجعة؛ يمنع ذلك النقر المتكرر على الاعتماد نفسه، ويعطّل زر الإرسال حتى انتهاء الطلب.
- أضفت حقن عملية الإرسال واختبار Widget يؤخر الاستجابة ثم يحاول إرسال الاعتماد مرة ثانية، ويتحقق من تنفيذ طلب واحد فقط.
- أضفت فحوص `mounted` بعد انتظار رمز الدخول وقبل بدء عمليات POST في حفظ/إنشاء الملف المهني وحفظ/إرسال الاعتماد، لتجنب بدء كتابة شبكية بعد مغادرة الصفحة.
- الاختبار محفوظ في فرع PR #303 ولم يُشغّل بعد؛ لا توجد نتيجة Flutter formatter أو analyzer أو اختبار ناجحة مدعاة.

- متابعة إضافية: أضفت فحص `mounted` بعد استجابات حفظ الملف المهني وإرساله وإنشاء الاعتماد، حتى لا يبدأ الجزء التالي من العملية بعد إغلاق الصفحة. كما أصبح مسارا حفظ/إرسال الملف المهني يعالجان HTTP 401 بتنظيف رمز الدخول المنتهي.

- متابعة محرر المحتوى: أضفت فحص `mounted` بعد استرجاع رمز الدخول في مساري تحميل المستوى وحفظه؛ إذا غادر المستخدم المحرر أثناء انتظار المصادقة فلن يبدأ طلب GET/PUT بعد التخلص من الصفحة. لم أضف اختباراً منفصلاً لرمز دخول مؤجل لأن الشاشة لا توفر حالياً منفذ حقن لمصدر الرمز.

### متابعة Flutter — حماية مراجعة انتساب المدرّسين في لوحة الإدارة — 2026-12-19

- حصّنت قرار مراجعة الانتساب لمنع تكرار تنفيذ الموافقة/الرفض للطلب نفسه أثناء وجود عملية معلقة، وأضفت فحص `mounted` بعد جلب رمز الدخول قبل إرسال الطلب.
- أصبح معرّف الانتساب مشفراً كجزء مسار مستقل، وأضيف منفذ حقن لعملية المراجعة واختبار Widget يتحقق من عدم إرسال قرار موافقة مكرر.
- الاختبار محفوظ في فرع PR #303 ولم يُشغّل بعد.

### متابعة Flutter — حماية إسناد المدرّسين إلى الدورات — 2026-12-19

- أضفت حارساً يمنع استدعاء إسناد المدرّس أكثر من مرة أثناء وجود عملية حفظ، حتى على مستوى الدالة وليس الزر فقط. ومنعت بدء GET/PUT/DELETE بعد التخلص من الشاشة أثناء انتظار رمز الدخول، ومنعت تأكيد إزالة إسناد بالتزامن مع عملية أخرى.
- أضيف اختبار Widget يؤخر عملية الإسناد ثم يحاول إرسال طلب ثانٍ، ويتحقق من تنفيذ عملية واحدة فقط.
- الاختبار محفوظ في فرع PR #303 ولم يُشغّل بعد.

### متابعة Flutter — تحمّل بيانات تقدم الطلاب القديمة — 2026-12-19

- عالجت `AcademyLearnersPage` التحويل المباشر لقيمة التقدم إلى `num`؛ أصبحت تقبل الأرقام والسلاسل الرقمية، وتتجاهل القيم غير الرقمية/غير المنتهية بأمان، وتحصر النسبة المعروضة بين 0 و100.
- أصبحت نتيجة متوسط الاختبارات غير الصالحة تعرض «—» بدلاً من إظهار قيمة غير مفهومة. أضيف اختبار Widget يغطي السلاسل الرقمية والقيم التالفة والنسبة الخارجة عن النطاق.
- الاختبار محفوظ في PR #303 ولم يُشغّل بعد؛ لا أدّعي نجاح formatter أو analyzer أو مجموعة الاختبارات.

### متابعة Flutter — حماية دورة حياة إدارة المؤسسات — 2026-12-19

- أضفت فحص `mounted` بعد تحميل مرشحي استعادة الملكية وقبل فتح نافذة التأكيد، وبعد عودة النافذة. كما أوقفت طلب تغيير حالة المؤسسة إذا غادر المستخدم الشاشة أثناء التأكيد أو انتظار رمز الدخول.
- أضيف اختبار Widget يؤخر تحميل المرشحين، ثم يغلق شاشة المؤسسات قبل اكتماله، ويتحقق من عدم فتح نافذة حوار أو ظهور استثناء بعد التخلص من الشاشة.
- الاختبار محفوظ في PR #303 ولم يُشغّل بعد.

### متابعة Flutter — حماية إنشاء دورات الأكاديمية — 2026-12-19

- منعت فتح نوافذ إنشاء دورات متداخلة، وعطّلت زر الإنشاء طوال فترة الحوار. أضيف فحص `mounted` بعد انتظار رمز الدخول وقبل POST، مع تنظيف الرمز المنتهي عند HTTP 401.
- أضيف اختبار Widget يتحقق من رفض رمز الدورة غير الصالح قبل الإرسال ومن اشتراط العنوانين العربي والإنجليزي.
- الاختبار محفوظ في PR #303 ولم يُشغّل بعد.

### متابعة Flutter — ترتيب تحميل طلبات سحب الأرباح والمصادقة — 2026-12-19

- أضفت رقم جيل لكل تحميل في `CreatorPayoutRequestsPage`؛ لا تستطيع استجابة أو رسالة خطأ من طلب قديم استبدال نتائج تحميل أحدث. أضيفت حواجز `mounted` بعد انتظار رمز الدخول وبعد التحميل غير المتزامن.
- مراجعة طلب السحب تنظف رمز الدخول عند HTTP 401، ولا تبدأ POST إذا غادر المدير الصفحة أثناء انتظار رمز الدخول.
- التعديل محفوظ في PR #303؛ لم تُشغّل اختبارات Flutter أو formatter/analyzer.

### متابعة Flutter — دورة حياة مراجعة الدورات — 2026-12-19

- أضفت حواجز `mounted` في تحميل قائمة مراجعة الدورات بعد انتظار رمز الدخول، وبعد عودة نافذة التأكيد، وبعد جلب تفاصيل الدورة وقبل متابعة المراجعة.
- أصبح HTTP 401 في طلب تفاصيل الدورة ينظف رمز الدخول المنتهي بدلاً من عرضه كخطأ عام.
- التعديل محفوظ في PR #303؛ لم تُشغّل اختبارات Flutter أو formatter/analyzer.


## 2026-12-19 — Academy memberships and invitation refresh

- راجعت `AcademyMembershipsPage` واكتشفت أن زر تحديث قسم الدعوات كان يعيّن `_invitations` إلى `_load()`، أي يعيد تحميل الأعضاء بدلاً من الدعوات. صححت الاستدعاء إلى `_loadInvitations()`.
- أضفت فحوص `mounted` بعد استرجاع رمز الدخول في عمليات تحميل القوائم وإنشاء/إعادة إصدار/إلغاء الدعوات وإضافة/تحديث العضويات، لمنع بدء طلب أو متابعة تحديث بعد التخلص من الصفحة.
- أضيف اختبار Widget يقيس عدد مرات استدعاء كل loader ويتأكد أن تحديث الدعوات لا يعيد تحميل الأعضاء.
- التغييرات محفوظة في PR #303. الاختبار لم يُشغّل؛ Flutter formatter/analyzer وبقية الاختبارات والبناء ما زالت غير مؤكدة. لا يوجد إصدار نهائي أو artifact مثبت.

## 2026-12-19 — Admin workspace asynchronous authentication guards

- أضيف فحص `mounted` بعد استرجاع رمز الدخول في `AcademyWorkspacePage` قبل بدء طلب `/auth/me`؛ إذا غادر المستخدم الشاشة أثناء انتظار المصادقة فلن يبدأ طلب التحميل بعدها.
- أضيفت فحوص مماثلة في عمليات إنشاء الأكاديمية والمؤسسة والدورة في `AdminDashboardPage` قبل بدء طلبات POST.
- التعديلات مصدرية ولم تضف اختبارات جديدة، ولم تُشغّل اختبارات Flutter أو formatter/analyzer أو بناء المنصات.

## 2026-12-19 — Bilingual search in administrator reports

- راجعت عقد `/api/v1/catalog/courses` في `CourseContentStore`: الفهرس العام يعرض الدورات المنشورة والعامة والمعتمدة فقط، وحقول الأكاديمية/الدورة تتضمن عناوين متعددة اللغات.
- اكتشفت أن بحث `AdminReportsPage` كان يبحث في العنوان العربي المعروض فقط، وبالتالي لا يعثر على الدورات عند كتابة عنوانها الإنجليزي. أضفت نص بحث موحداً يشمل جميع قيم عنوان الدورة، ومعرّف الدورة، ومعرّف الأكاديمية، والاسم العربي للأكاديمية؛ اختبار Widget أصبح يغطي البحث بالعنوان الإنجليزي واسم الأكاديمية الإنجليزي.
- الاختبار مضاف ولم يُشغّل بعد؛ لم تُنفذ أدوات Flutter أو البناء.

## 2026-12-19 — Level creation navigation lifecycle

- في `CreateLevelPage` أضيف فحص `mounted` بعد استرجاع رمز الدخول وقبل GET للدورة، وبعد استجابة GET وقبل متابعة تجهيز POST. كما يتحقق المسار بعد POST قبل معالجة النتيجة، ويزيل رمز الدخول المنتهي عند HTTP 401.
- أضيف اختبار Widget يؤخر عملية الإنشاء، ثم يغادر المستخدم الشاشة قبل اكتمالها؛ يتحقق الاختبار من أن الإكمال المتأخر لا ينفذ تنقلاً أو يسبب استثناءً.
- الاختبار محفوظ ولم يُشغّل بعد؛ لا توجد نتائج formatter/analyzer أو بناء.

## 2026-12-19 — Manual payment review session lifecycle

- في `AcademyPaymentOrdersPage` أصبح إجراء مراجعة الدفع يجلب رمز الدخول أولاً ثم يتحقق من بقاء الصفحة قبل إرسال قرار الاعتماد/الرفض. يمرر الرمز المتحقق منه إلى `OrdersService` كي لا يبدأ انتظار مصادقة ثانٍ داخل الخدمة بعد مغادرة الشاشة. كما لا يعيد تحميل قائمة الطلبات بعد اكتمال المراجعة إذا كانت الصفحة قد أُغلقت.
- `OrdersService.reviewOrder` يقبل رمزاً مُمرراً اختيارياً، ويمسح رموز الجلسة عند HTTP 401. أضيف اختباران للخدمة: تمرير رمز مسبق دون إعادة استدعاء المصادقة، وتنظيف الجلسة عند 401.
- الاختبارات مضافة ولم تُشغّل بعد؛ لا توجد نتائج Flutter formatter/analyzer أو بناء.

## 2026-12-19 — Correct localized academy-name search

- أظهرت مراجعة اختبار التقارير أن التنفيذ السابق لم يكن يحقق اختبار `Technology Academy`: خريطة البحث كانت تعتمد `arabicTitle` فقط رغم وجود جميع ترجمات الاسم في نموذج Academy. أصبح فهرس البحث يجمع كل قيم `academy.title` المترجمة، مع إبقاء الاسم العربي للعرض.
- الإصلاح محفوظ في الفرع؛ الاختبار لم يُشغّل بعد، ولا توجد نتيجة formatter/analyzer أو بناء.

## 2026-12-19 — Creator review queue lifecycle

- أضيفت حواجز دورة حياة في `CreatorReviewQueuePage`: لا يبدأ قرار المراجعة بعد إغلاق الصفحة أثناء الحوار، ولا يبدأ POST إذا اكتمل انتظار رمز الدخول بعد التخلص من الصفحة.
- أصبحت عملية المراجعة قابلة للحقن، وأضيف اختبار Widget يؤخرها ثم يغادر المستخدم الشاشة قبل إكمالها للتحقق من عدم تحديث واجهة متخلصة.
- الاختبار محفوظ ولم يُشغّل بعد؛ لا توجد نتيجة Flutter formatter/analyzer أو بناء.

## 2026-12-19 — Subscription plan write lifecycle

- أضيف فحص `mounted` بعد استرجاع رمز الدخول وقبل إرسال طلب إنشاء الخطة أو السعر، مع مسح الجلسة عند استجابة HTTP 401 وإظهار رسالة انتهاء الجلسة.
- أضيف اختبار Widget يؤخر إرسال إنشاء الخطة، ثم يغادر المستخدم الصفحة قبل اكتمال العملية؛ يتحقق من عدم تنفيذ تحديث متأخر للواجهة.
- الاختبار محفوظ ولم يُشغّل بعد؛ لم يتم تشغيل Flutter formatter/analyzer أو بناء المنصات.
- كما يتوقف تحميل قائمة الخطط عن بدء GET إذا اكتمل استرجاع الرمز بعد التخلص من الشاشة.

## 2026-12-19 — اختبار عقد إضافة سعر الاشتراك

- صححت رسالة التحقق لتوضح أن رمز الدولة اختياري فعلاً.
- أضيف اختبار Widget لمسار إضافة سعر دون تحديد دولة، ويتحقق من مسار API وحقول الطلب المطابقة لـ `AddPlatformPriceRequest` بما فيها العملة والمزود والسعر والسبب. الاختبار لم يُشغّل بعد.

## 2026-12-19 — اختبار تأخر رمز الدخول في تحميل خطط الاشتراك

- جعلت مزود رمز الدخول في `SubscriptionPlansPage` قابلاً للحقن، حتى يمكن اختبار دورة حياة التحميل الأولي دون الاعتماد على مخزن مصادقة حي.
- أضيف اختبار Widget يؤخر استرجاع الرمز، ثم يغادر المستخدم الصفحة ويكمل الاسترجاع بعد التخلص منها؛ يتحقق من عدم ظهور استثناء أو إعادة فتح الصفحة، ومنع بدء GET بعد التخلص.
- الاختبار محفوظ ولم يُشغّل بعد؛ لا توجد نتائج Flutter formatter/analyzer أو بناء.


## 2026-12-19 — حماية مراجعة طلبات سحب أرباح المنشئين

- جعلت إجراء المراجعة ومزود access token قابلين للحقن في `CreatorPayoutRequestsPage` للاختبار، مع الإبقاء على مسار HTTP الافتراضي.
- أضيف اختبار Widget يؤخر مراجعة الطلب ثم يغادر المستخدم الشاشة قبل اكتمالها، ويتحقق من عدم تحديث واجهة متخلصة ومن تعطيل أزرار القرار أثناء وجود عملية جارية.
- أضيف اختبار يثبت أن تحويل حالة الطلب إلى `paid` يتطلب مرجع تحويل غير فارغ، ثم يمرر المرجع إلى عملية المراجعة.
- طابقت العقد مع `Program.cs`: المسار `POST /api/v1/admin/creator-payout-requests/{requestId:guid}/review` والجسم `ReviewCreatorPayoutRequest(Status, ProviderPayoutReference)` والاستجابة الناجحة `204`، مع اشتراط صلاحية `SuperAdmin` وحساب نشط.
- الاختبارات محفوظة ولم تُشغّل بعد؛ لا توجد نتائج Flutter formatter/analyzer أو اختبارات backend أو بناء منصات.

## 2026-12-19 — منع تداخل نوافذ مراجعة الدورات

- أضيف قفل يمنع فتح أكثر من نافذة قرار مراجعة في الوقت نفسه داخل طابور اعتماد الدورات.
- أثناء فتح النافذة، تتعطل أزرار اعتماد/رفض الدورات الأخرى وزر التحديث، مع فحص دفاعي إضافي داخل معالج المراجعة.
- أضيف اختبار Widget يفتح نافذة الاعتماد ويتحقق من تعطيل القرارات الأخرى والتحديث، ثم يلغي النافذة ويتحقق من عودة الأزرار.
- الاختبار محفوظ ولم يُشغّل بعد؛ لا توجد نتائج Flutter formatter/analyzer أو بناء منصات.

- مراجعة ترتيب الحارس: يجري التحقق من `academyId` و`courseId` قبل تفعيل قفل الحوار؛ لذلك لا يمكن لصف بيانات غير صالح أن يترك أزرار المراجعة معطلة بصورة دائمة.

## 2026-12-19 — معالجة انتهاء الجلسة والتحقق من عضويات مساحة الأكاديمية

- وحّدت معالجة HTTP 401 في عمليات إنشاء الأكاديمية والمؤسسة والدورة بلوحة الإدارة العامة؛ تُمسح جلسة الدخول المنتهية وتظهر رسالة تطلب تسجيل الدخول مجدداً.
- أصبحت `AcademyWorkspacePage` تستبعد العضويات النشطة التي لا تحتوي `academyId` صالحاً غير فارغ، لمنع فتح مساحة عمل بمعرّف مستأجر فارغ.
- أضيف اختبار Widget لصفوف العضوية ذات المعرّف المفقود أو الفارغ مع صف صالح. الاختبار محفوظ ولم يُشغّل بعد؛ لم تُنفذ أدوات Flutter أو الاختبارات أو بناء المنصات.


## 2026-12-19 continuation — AuthService transport and session regressions

- Added optional `http.Client` injection to `AuthService` without changing existing construction call sites or the default production transport.
- Added four focused service tests covering refresh request coalescing and token rotation, 401 refresh rejection cleanup, logout/refresh race ordering, and stale refresh-token isolation after a new-account login.
- Source and tests are committed on `test/flutter-institution-role-access-matrix`; tests are **not executed**. No formatter, analyzer, full Flutter suite, backend suite, or platform build success is claimed.
- PR #303 remains Draft/open/unmerged. GitHub Actions execution remains subject to the previously recorded runner-startup restriction; do not claim a green workflow or release artifact.

- Follow-up security correction: added a logout-generation guard to `ensureAccessToken()` so a token read that began before logout cannot return stale credentials after logout has started or completed. Added a fifth AuthService regression using a delayed token read. The test remains **unexecuted**.


## 2026-12-19 continuation — manual checkout reliability

- Added per-service in-flight coalescing for identical manual checkout submissions; same-course submissions with changed method/evidence are blocked until the first result resolves.
- Added injectable HTTP and secure-storage accessors to CheckoutService for deterministic service tests.
- Checkout now clears the auth session on HTTP 401 before parsing the response body, so malformed unauthorized payloads cannot bypass session cleanup.
- Added four service regressions for duplicate POST prevention, conflicting payload protection, persisted idempotency-key reuse after ambiguous 503, and malformed 401 session cleanup.
- Cross-checked the endpoint contract in Program.cs: Idempotency-Key is mandatory and bounded; successful new orders return 201 and replayed orders return 200. Server-side idempotency remains the protection across app instances.
- These tests are committed but **not executed**. PR #303 remains Draft/open/unmerged; no green CI, build, or release artifact is claimed.

- Media session follow-up: MediaService now supports an injectable HTTP client; credential upload and media stream-access HTTP 401 responses clear the local session before parsing potentially malformed bodies. Added two focused tests. They are committed but **not executed**.


## 2026-12-19 continuation — catalogue offline cache

- Made catalogue HTTP transport and secure-cache read/write adapters injectable for isolated tests.
- Corrected a freshness bug: if the server returns a valid catalogue but local cache persistence fails, the service now returns the live server result instead of entering the catch path and potentially returning stale cached data.
- Added five tests for live/cache behavior, fallback control, malformed server payload, and cache read failure propagation. Tests are committed but **not executed**.
- Error-diagnostics follow-up: cache-read failure during offline fallback no longer masks the original catalogue network/decoding exception; updated regression asserts the original HTTP 503 remains visible. Not executed.


## 2026-12-19 continuation — order-service authentication consistency

- Standardized HTTP 401 handling across all order read paths: clear the expired session before reporting the error for learner order pagination/history, individual order detail, and academy pending-order queue. Manual review already had this behavior.
- Added three regression tests asserting token cleanup for the three read categories. Tests are committed but **not executed**.

- Extended the 401 regression coverage to the full learner-order-history aggregation path as well; all four read paths are now explicitly covered. Test remains unexecuted.


## Next PostgreSQL milestone — content document head and projection outbox

Branch: `feature/content-document-projection-outbox`  
Planned PR: #329, stacked on #328.  
CI: not yet evaluated at the time this entry was written.

- Added migration `20261230_content_document_projection_outbox.sql`.
- Adds one current-version head per academy/document type/document key, with seed of existing rows using the highest version.
- Adds an outbox event for every newly inserted content-document snapshot in the same transaction via a database trigger. Lower historical versions do not move the head backwards.
- Adds lease/status fields for a future JSON projector and uniqueness per document/event.
- Added PostgreSQL integration test `ContentDocumentProjectionOutboxTests` for latest-head selection, academy isolation, pending events per version, and atomic rollback of document/head/outbox.
- Added Arabic architecture contract `CONTENT_DOCUMENT_PROJECTION_OUTBOX_AR.md`.

**Not implemented yet:** no outbox worker consumes the events; no manual authoring endpoint has been switched to PostgreSQL; learner reads still use JSON files. Do not claim the migration is the new content write/read source of truth. The PostgreSQL integration test needs a successful CI run against PostgreSQL 16 before this milestone is considered validated.

## تحديث متابعة عامل إسقاط المحتوى — 2026-12-30

- PR #329 (رؤوس مستندات المحتوى وTransactional Outbox) أصبح تشغيل CI الخاص به `52757025029` ناجحاً 10/10، بما في ذلك iOS Simulator QA. خطوات إصدار Android وWindows وiOS الموقعة/النهائية لم تُنفّذ في ذلك التشغيل.
- أُنشئ PR #330 كمسودة فوق فرع #329: https://github.com/ibrahemsy/academyat/pull/330.
- أضيف عامل إسقاط مستضاف يستهلك أحداث outbox لنوعي `course` و`level` فقط، مع leases، وحماية من الإسقاط القديم، وكتابة ملفات ذرية، والتحقق من مسارات المحتوى، وإعادة محاولة محدودة.
- أضيف اختبار PostgreSQL يؤكد أن أحدث إصدار للدورة وحده يظهر في ملف JSON وأن الإصدار السابق يصبح `superseded`.
- تشغيل PR #330 الحالي هو `52766906790`. آخر حالة مسجلة عند تحديث هذا السجل: JSON وLearning AI ناجحتان؛ API وFlutter وWindows وWeb كانت قيد التنفيذ؛ iOS في الانتظار. لا تعتبر PR ناجحاً قبل اكتمال جميع الفحوص.
- النطاق غير المكتمل: لا توجد إسقاطات عاملية حتى الآن لأنواع الوحدات والدروس والتقييمات وبنوك الأسئلة وأوراق العمل والقوالب وحزم الدروس. ما زال التأليف اليدوي والقراءة التعليمية يعتمدان على JSON؛ لا يوجد انتقال كامل إلى PostgreSQL-primary ولا ترحيل بيانات حية.
- PR #330 لم يدمج، ولم يُنشر إصدار إنتاجي. حزم #329 مخرجات محلية/QA وليست إصدارات متجر موقعة.

### نتيجة فحوص عامل الإسقاط — 2026-12-30

- على commit الشيفرة `fe8154d7574b8e39c38ccbe55a12f83ff0b160ac`، نجح بناء API ونجحت **589/589** من اختبارات .NET مع PostgreSQL 16.16، دون إخفاق أو تخطٍ.
- نجحت مهام JSON وLearning AI في run `52766906790`. بقية مهام Windows وiOS وFlutter/Web وAndroid والتغليف أُلغيت؛ التشغيل الإجمالي ملغى ولا يمثل CI أخضر كاملاً.
- رأس PR #330 الحالي بعد تحديثات التوثيق هو `2ded06b96d1ea2166f9741530439af69adb61db6`، ولم يُسجل عليه تشغيل CI كامل حتى الآن. لذلك تظل الموافقة والدمج معلقين.
- لا تزال حدود المنتج كما هي: عامل إسقاط مبدئي لنوعي الدورة والمستوى، لا تحويل شامل لمحرر التأليف أو قارئ المتعلم إلى PostgreSQL-primary، ولا إصدار نهائي موقع.
