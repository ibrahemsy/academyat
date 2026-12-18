

## Transfer-readiness snapshot — 2026-12-18

- Current package path is `frontend/academiyat_app`; the repository-root `pubspec.yaml` describes a separate `turkishly` package and is not the MY ACADEMY Flutter app.
- Source-tree inventory: 43 Dart screen source files and 60 Dart test files in the Flutter package. Counts do not establish complete role coverage or successful execution.
- Web platform files are committed; Windows/Android/iOS platform folders are not committed in this snapshot and are generated during builds.
- A transfer guide and source-snapshot PowerShell helper were added. The helper has not yet been executed on Windows.
- Root legacy HTML and Firebase/Supabase-related assets remain separate from the current Flutter/.NET runtime; preserve pending explicit migration/removal review.
## Build-script and test-inventory audit — 2026-12-15

- Corrected the README heading so its line breaks render as actual Markdown lines instead of literal backslash-n text.
- Updated both PowerShell demo builders to run the complete Flutter package suite (`flutter test`) and package-wide static analysis (`flutter analyze`) before producing Windows or Android builds.
- Updated the build guide to match those commands and the `-SkipTests` behavior.
- Audited the repository tree: the Flutter package currently contains 54 Dart test files (41 under `test/screens` and 13 at the package root or service-level paths). The previously recorded 155 cases across 42 UI-focused test files are a separate widget-test inventory, not the total number of all package test cases.
- The newest Actions runs were triggered, but every job again failed before any steps were reported; no artifacts were produced. Local Flutter, Dart, and .NET SDKs are not installed in this execution environment, so no local build or test pass is claimed.

## Parent teacher-contact navigation fix — 2026-12-15

- Fixed a routing gap in the no-login parent workspace: the `التواصل مع المدرسين` section was excluded from generic records because its label contains `مدرس`, but it did not match the narrower `مدرسون` people-list condition. It now displays the synthetic teacher/contact list.
- Added a widget regression test that opens the parent role, navigates to teacher contacts, and verifies teacher records render without a Flutter exception.
- Authored test inventory is now 155 tests across 42 files (154 previously documented plus this regression test). This is source-level coverage only; no passing test run is claimed.
- Renamed the standalone demo workflow steps to accurately describe package-wide `flutter test` and `flutter analyze` execution.

## Complete Flutter CI coverage — 2026-12-15

- Replaced the manually maintained demo test/analyze file lists with package-wide `flutter test` and `flutter analyze` commands.
- The previous test command enumerated the 41 screen widget-test files but omitted the 11 package-root test files (API/configuration, core logic, policy, URI and progress tests). The full test command now discovers both root and screen tests automatically, including future additions.
- The previous analyze command selected a subset of application and test files; the package-wide analyze command now checks the complete Flutter package.
- This improves CI coverage but is not evidence of a passing run. The latest GitHub Actions jobs still fail before any runner steps are reported; no artifacts are available yet.

## Course instructor assignment screen — 2026-12-15

- Added injectable list/assign/remove operations to the course instructor assignment screen so UI behavior can be verified without a live API or credentials; production HTTP/authentication remains the default when no test loader is supplied.
- Added widget coverage for email validation, successful assignment/list refresh, and the confirmation/cancellation path for removing a course assignment (without removing academy membership).
- Added the new test and screen to the standalone demo workflow's targeted Flutter test/analyze commands.
- Authored widget-test inventory is now 154 tests across 42 test files (152 previously documented plus the two new cases). These tests have not run successfully because the latest Actions jobs were not assigned runners.

## Role catalogue audit — 2026-12-15

- Audited all 19 role definitions and their non-dashboard navigation sections against the preview renderer.
- Added 43 named section-specific record sets; every non-dashboard section now maps to a dedicated sample set or a relevant course/people/payment/report view instead of silently falling through to the generic list.
- Corrected the guest `الدورات` route so it opens the course catalogue and does not also render the generic fallback list.
- Current authored test inventory remains 152 widget tests across 41 files; CI execution and packaged build artifacts remain unverified while GitHub Actions jobs are failing before runner steps appear.

## Remaining role-section coverage — 2026-12-15

- Added dedicated preview records for platform/academy listings, course catalogue, settings, certificates and issuance, messaging, student orders and payments, role permissions, partnership beneficiaries and budgets, academic visits, staff development, and review approvals.
- Fixed guest navigation so the exact `الدورات` section opens the demo course list; academy lists also surface the course cards.
- Added regression tests for guest course discovery/opening and the student's certificate/payment sections.
- Authored widget-test inventory is now 154 tests across 42 test files. This is a source inventory count, not a claim that CI has executed successfully.

## Role-specific demo workspace records — 2026-12-15

- Replaced several generic sample lists with role/section-specific demo records for admissions, subscriptions and commissions, pricing offers, assignments, exams, appointments, creator channels, parent communication, academic quality, student documents, finance, support, question banks, certificates, and partner programs.
- Added a widget regression test that opens the global-admin admissions queue and exam-supervisor question bank and verifies their distinct sample records.
- All entries remain synthetic and local to the no-login preview; no backend writes or real financial transactions are performed.
- Authored widget-test inventory is now 154 tests across 42 test files; CI execution is still required.

## Demo lesson detail content coverage — 2026-12-15

- Added a learner widget test for the demo lesson detail's learning objectives, explanatory lesson text, quiz heading, and explicitly labelled non-streaming video placeholder.
- The test checks that the lesson content is visible without a Flutter exception; it does not claim that video playback or remote learning services are implemented.
- Authored widget-test inventory is now 150 tests across 41 test files; successful CI execution is still required.

## Lesson-specific quiz state reset — 2026-12-15

- Fixed the demo lesson quiz retaining its selected answer/feedback when the learner navigates from one lesson to another.
- The quiz widget now receives a lesson-specific key, so its local answer and checked state are recreated for each lesson.
- Added a widget regression test that submits an incorrect answer in one course, opens another course, and verifies the prior selection and feedback are cleared.
- Authored widget-test inventory is now 149 tests across 41 test files; CI execution is still required to verify the change.

## Learner course-to-lesson return flow — 2026-12-15

- Added a widget test that opens a course, verifies its mapped lesson content, returns to the course list, and opens a second course.
- Checks that the lesson detail and return navigation complete without a Flutter exception.
- Authored widget-test inventory is now 148 tests across 41 test files; execution remains unverified until CI runners are available.

## Demo quiz feedback validation — 2026-12-15

- Added a learner lesson-flow widget test that submits an incorrect answer, changes the selection, and submits the correct answer.
- Verifies that feedback resets when the selected answer changes and that the correct-answer state is shown after checking.
- Authored widget-test inventory is now 147 tests across 41 test files; execution remains unverified until CI runners are available.

## Mobile catalogue preview coverage — 2026-12-15

- Added a narrow-screen widget test for the catalogue, module preview, records panel, and add-record dialog.
- Checks for layout/runtime exceptions while opening the preview and its dialog at a mobile viewport size.
- Authored widget-test inventory is now 146 tests across 41 test files; this is not a claim that CI executed them successfully.

## Full 33-module catalogue navigation — 2026-12-15

- Added a widget test that opens every module card and verifies its preview form and sample-record panel render without Flutter exceptions.
- The test returns to the catalogue between modules to exercise the complete open/close route cycle.
- Authored widget-test inventory is now 145 tests across 41 test files; execution is pending a functioning GitHub Actions runner.

## Full role-section navigation coverage — 2026-12-15

- Added a widget test that enters all 19 demo roles and opens every listed navigation section.
- The test checks for Flutter exceptions after each section transition and returns to the role selector between roles.
- This extends role coverage beyond the role-picker smoke test; execution is pending a functioning GitHub Actions runner.

## Complete demo role-switch navigation — 2026-12-15

- Added a widget test that opens and switches through all 19 demo roles from the no-login role selector.
- Verifies each role's preview banner and return-to-role-selector path, with a final Flutter test exception check.
- Authored widget-test inventory is now 144 tests across 41 test files. This is written coverage only; execution still requires a successful CI runner.

# MY ACADEMY — UI-first delivery inventory

## Instructor content editor save workflow — 2026-12-15

- Added an injectable save action while retaining the authenticated, versioned admin API as the production default.
- Added three widget tests for invalid JSON rejection before persistence, successful version-aware saving, and recovery/retry after a temporary save failure.
- The editor now updates its local document/version only after a successful save and retains the user's edits when saving fails.
- Authored widget-test inventory is now 142 tests across 41 test files. These are authored tests, not a passing-test claim; GitHub Actions execution is still required.

## Academy membership administration — 2026-12-15

- Added injectable member and invitation list loaders; authenticated API requests remain the production defaults.
- Added three widget tests covering empty lists, rendering member/invitation records, and filtering members by search text.
- Included the membership screen and its tests in the demo Flutter test and analysis commands.

## Educator affiliation review queue — 2026-12-15

- Added an injectable queue loader while preserving the authenticated admin API as the production default.
- Added three widget tests for empty state, pending affiliation details and retry after a temporary load failure.
- Included the review screen and its test in the standalone demo test and analysis commands.

## Visual level editor — 2026-12-15

- Added an injectable level-document loader while preserving the authenticated admin API as the production default.
- Added two widget tests for localized level/unit/lesson rendering and recovery after a temporary loading failure.
- Included the visual editor and its test in the standalone demo Flutter test and analysis commands.
- Authored widget-test inventory is now 141 tests across 41 test files. This is authored coverage only; execution remains unverified because the latest GitHub Actions jobs fail before exposing steps or logs.


## Creator workspace and channel catalogue — 2026-12-15

- Added injectable creator-workspace and linked-channel loaders; the authenticated API remains the production default.
- Added three widget tests covering approved workspace/channel rendering, the no-workspace creation state, and retry after a temporary loading failure.
- Included the creator workspace screen and tests in the standalone demo Flutter test and analysis commands.
- Authored widget-test inventory is now 129 tests across 38 test files. This is authored coverage only; CI execution is currently failing before job steps and no passing result is claimed.

## Instructor content editor loading — 2026-12-15

- Added an injectable level-document loader while retaining the authenticated admin/educator API as the production default.
- Added two widget tests for localized level/JSON rendering and recovery after a temporary load failure.
- Included the instructor content editor screen and tests in the standalone demo Flutter test and analysis commands.
- Authored widget-test inventory after this change was 126 tests across 37 test files. Tests are authored, not confirmed passing.


## Academy payment review queue — 2026-12-15

- Added three widget tests for rendering learner/course/payment evidence, empty queue and disabled pagination, and retry after a temporary failure.
- Included the payment review screen test in the standalone demo Flutter test and analysis commands.
- Corrected the workflow test command to keep its screen-test list unique.
- Authored widget-test inventory is now 124 tests across 36 test files. This is authored coverage only; no passing result is claimed until CI executes successfully.

## PDF viewer launch and recovery states — 2026-12-15

- Added an injectable PDF-opening action while retaining the platform external-application launcher as the production default.
- Added three widget tests for automatic/manual opening, an unavailable external viewer, and a thrown platform-launch error.
- Included the PDF viewer screen and its tests in the standalone demo's targeted Flutter analysis and test commands.
- Authored widget-test inventory is now 121 tests across 35 test files. This is authored coverage only; the workflow must execute successfully before tests are reported as passing.


## Academy learner progress and filtering — 2026-12-15

- Added injectable course and learner loaders while preserving the authenticated API as the default runtime path.
- Added four widget tests for learner progress/certificate metrics, empty state, email search/clear, and retry after a temporary learner-load failure.
- Included the screen and test in the standalone demo's targeted Flutter analysis and test commands.
- Authored widget-test inventory is now 118 tests across 34 test files. Successful CI execution is still required before these tests can be reported as passing.


## Academy course-to-instructor assignment catalogue — 2026-12-15

- Added an injectable course catalogue loader to the academy-level instructor assignment screen; the authenticated API remains the default.
- Added three widget tests for localized course selection, the empty catalogue state, and retry after a temporary load failure.
- Included the screen and test in the standalone demo's targeted Flutter analysis and test commands.
- Authored widget-test inventory is now 114 tests across 33 test files. These tests are authored coverage only; CI must execute them successfully before they can be reported as passing.


## Creator payout administration queue — 2026-12-15

- Added an injectable payout-request loader parameterized by the selected status; the authenticated administrator API remains the default.
- Added three widget tests for payout details and allowed next actions, the empty filtered state, and retry after a temporary failure.
- Added the payout administration screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 111 tests across 32 test files. CI has not yet reported a successful run for this coverage.

## Creator finance and payout summary — 2026-12-15

- Added an injectable finance snapshot loader while preserving the authenticated finance API as the default.
- Added three widget tests for balances/commission/payout display, empty financial history, and retry after a temporary failure.
- Added the creator finance screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 108 tests across 31 test files. This is not a passing-test claim; CI execution is still required.

## Creator workspace review queue — 2026-12-15

- Added an injectable creator review-queue loader; authenticated administrator API loading remains the default.
- Added three widget tests for creator identity/status details and review actions, the empty queue, and retry after a temporary error.
- Added the review queue screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 105 tests across 30 test files. These are authored tests only until a successful CI run verifies them.

## Global course review queue — 2026-12-15

- Added an injectable review-queue loader; the authenticated admin catalog request remains the default.
- Added three widget tests for localized course review cards and available decisions, the empty queue, and retry after a temporary error.
- Added the review queue screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 102 tests across 29 test files. These tests are not verified passing until CI returns successful execution.

## Global admin dashboard form validation — 2026-12-15

- Added widget tests for required academy identity and Arabic/English names, and required course identity and bilingual titles.
- Added the admin dashboard screen and tests to the targeted Flutter analysis/test workflow.
- Authored widget-test inventory is now 99 tests across 28 test files. CI has not yet supplied a successful execution result.

## Academy membership workspace — 2026-12-15

- Added an injectable membership loader to the academy workspace; the authenticated `/api/v1/auth/me` request remains the default.
- Added three widget tests for active membership navigation and role tools, the empty-membership state, and retry after a temporary failure.
- Added the academy workspace screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 97 tests across 27 test files. CI must execute these tests successfully before they can be reported as passing.

## Learning level detail and lesson content — 2026-12-15

- Added an injectable level-content loader to the lesson learning screen; authenticated API loading remains the default.
- Added three widget tests for localized units/lessons/assessments, empty level content, and retry after a temporary failure.
- Added the level-detail screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 94 tests across 26 test files. These tests still require successful CI execution before being called passing.

## Creator earnings and payout history — 2026-12-15

- Added an injectable earnings data loader while preserving authenticated API loading as the default.
- Hardened asynchronous state updates against a disposed screen.
- Added three widget tests covering commissions/payout display, empty records, and retry after a temporary load failure.
- Added the creator earnings screen and tests to targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 91 tests across 25 test files. CI execution is still required to verify they pass.

## Main catalogue and discovery screen — 2026-12-15

- Added an injectable catalogue loader to the main MY ACADEMY home screen; the existing network/cache service remains the default.
- Added four widget tests for catalogue rendering, search/clear behavior, guest-mode banner/login entry, and retry after a catalogue-load failure.
- Added the home screen and tests to the standalone demo's targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 88 tests across 24 test files. This is written coverage only; successful execution still depends on a runner reporting passing results.

## Course-detail presentation coverage — 2026-12-15

- Added three widget tests for localized course information, free-course presentation, discounted paid pricing, and malformed pricing warnings.
- Included the course-detail screen and tests in the standalone demo's targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 84 tests across 23 test files. The tests are not considered passing until CI executes them successfully.

## Level-creation form testability — 2026-12-15

- Added an injectable create-level action while preserving the authenticated API workflow as the default.
- Added three widget tests covering required-field validation, successful submission/navigation, and visible failure with form values retained.
- Added the create-level screen and tests to the standalone demo's targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 81 tests across 22 test files. These are authored tests, not verified passing tests.

## Course-level catalogue testability — 2026-12-15

- Added an injectable level-list loader to the course-level screen; authenticated/public API loading remains the default when no loader is supplied.
- Added three widget tests for localized curriculum rendering/order, the no-levels state, and retry after a temporary HTTP 503-style failure.
- Added the screen and test to the standalone demo workflow's targeted Flutter analysis/test commands.
- Authored widget-test inventory is now 78 tests across 21 test files. Tests remain authored coverage until a successful CI run executes them.

## Authentication screen testability — 2026-12-15

- Added an injectable `AuthService` boundary to the sign-in/register screen; the real authenticated service remains the default.
- Added four widget tests covering successful login/navigation, visible login failure, registration required-field validation, and guest-mode entry.
- Added the auth-screen test to the standalone demo workflow's targeted Flutter test and analysis commands.
- Authored widget-test inventory is now 75 tests across 20 test files. This is authored coverage only; it is not a passing test result. The GitHub Actions runner has not yet provided a successful execution result.

## Academy payment-review screen testability — 2026-12-15

- Added an injectable paged loader to the academy payment-review screen while preserving the authenticated API path as the default.
- Added three widget tests for rendering pending manual-payment details, the empty queue, and retry after a temporary service failure.
- Included the screen and its tests in the standalone demo's targeted analysis and widget-test commands.
- Authored widget-test inventory increased to 71 tests across 19 test files; execution is still pending a functioning GitHub Actions runner.


## Academy course screen source cleanup — 2026-12-15

- Removed accumulated duplicate fragments from `academy_courses_page.dart` and restored one complete `AcademyCoursesPage` implementation (single widget class and single `build` method).
- Preserved course creation validation, Arabic/English titles, pricing fields, instructor management navigation and level-management navigation.
- Retained the injectable loader and the three deterministic widget tests introduced in the same UI quality pass.
- Static source inspection confirms the file is now 203 lines with one screen class and one `build` method. This is a source-structure check, not a Flutter compile/test result.


## Academy course-management screen testability — 2026-12-15

- Added an injectable course-list loader to the academy course-management screen. The normal authenticated API path remains the default; the seam allows deterministic preview and widget tests without credentials or network access.
- Added three widget tests covering populated course rows/statuses, the empty academy catalogue, and retry after an HTTP 503-style failure.
- Included the new screen test in the standalone demo test command and the screen/test in targeted Flutter analysis.
- Authored widget-test inventory increased to 68 tests across 18 test files. These tests have not yet been executed by a successful Flutter runner.


## Latest UI-only implementation log — 2026-12-15

- The guest preview includes a role selector for 19 demo roles and sample course/lesson/assessment content.
- A shared searchable catalogue of 33 UI modules is available from the guest preview navigation and the main application navigation.
- Module previews now include sample records, local search, add/edit/delete actions, required-field validation and local-save feedback. These actions are in-memory demo interactions only.
- Widget tests were extended for catalogue navigation, module form validation, and local record search/add/delete.
- These additions are progress toward the UI acceptance gate; they do **not** mark the full UI phase complete. The checklist below remains the authoritative acceptance list and must be verified screen-by-screen on a running Flutter build.
- Current authored widget-test inventory: 111 widget tests across 32 test files; this count is authored coverage, not a passing test result.

## Dedicated UI catalogue interaction pass — 2026-12-14

- The standalone catalogue screen now exposes 33 searchable modules across eight functional groups; the guest role-preview opens this same shared screen rather than maintaining a separate duplicate catalogue.
- Each module preview now provides three synthetic sample records, local record search, validated add/edit dialogs, delete-from-preview action and visible local-operation feedback.
- Added dedicated widget tests for guest-to-catalogue navigation, catalogue filtering/module navigation, and local record validation/add/delete. These tests are authored but remain unexecuted until a working Flutter test runner is available.
- All module data remains in-memory demo data. No API calls, authentication, remote writes, or persistent database writes were added in this UI-only pass.

## Identity UI follow-up — 2026-12-14

- Added a dedicated password-recovery screen with email-format validation, responsive constrained layout, clear local-preview messaging, and a return path to sign-in.
- Linked the recovery screen from the sign-in form (login mode only).
- Added a widget test for empty/invalid/valid email states and explicit confirmation that no recovery email is sent in preview mode.
- Included the new screen and test in the standalone Web/Android/Windows demo analysis and test commands.
- The recovery request remains a UI-only preview until the authentication API contract is connected.
- The module catalogue is shared by the guest preview and main home navigation; the home page imports the dedicated catalogue screen directly.
- The three focused test files currently contain 14 authored widget tests in total (10 guest-preview, 3 catalogue and 1 password-recovery test). They remain unexecuted until a Flutter test runner is available.

## Delivery order

This project is being completed in two deliberately separate stages:

1. **UI completion first:** every user-facing screen, navigation path, empty/loading/error/success state, form layout and responsive behavior is built and reviewed with local/demo data.
2. **Integration second:** connect the finished screens to authentication, API endpoints, persistence, uploads, notifications, payment providers and authorization rules.

A screen being present in the repository does not by itself mean its visual design, states, validation or interactions are complete. Each item below must be checked against the running app.

## Global shell and public experience

- [ ] Brand/splash and app startup experience
- [ ] Guest entry and public home/catalogue
- [ ] Academy and department browsing
- [ ] Search, filters, sorting and catalogue empty state
- [ ] Course details, curriculum, levels and lesson preview
- [ ] Public instructor/academy profile presentation
- [ ] About, help, contact, terms and privacy screens
- [ ] Responsive navigation: phone, tablet and desktop
- [ ] Consistent Arabic RTL, typography, spacing, icons and theme

## Identity and account screens

- [ ] Sign in
- [ ] Registration and academy-specific registration mode
- [ ] Email verification / pending approval
- [ ] Forgot/reset password
- [ ] Change password
- [ ] Profile and personal settings
- [ ] Invitation acceptance
- [ ] Session expired / unauthorized / access denied

## Learner screens

- [ ] Learner dashboard and learning overview
- [ ] My courses and enrollment details
- [ ] Course learning path and level list
- [ ] Lesson player: text, video, attachments and resources
- [ ] PDF/document viewer
- [ ] Quiz, exam, result and review
- [ ] Progress, completion and certificates
- [ ] Live sessions and meeting details
- [ ] Orders, payment history, receipts and refunds/status

## Instructor and private tutor screens

- [ ] Instructor workspace/dashboard
- [ ] Educator profile and public profile preview
- [ ] Qualifications, evidence and affiliations
- [ ] Course list and course creation/editing
- [ ] Course outline, levels and lesson editor
- [ ] Visual lesson/level editor and content preview
- [ ] Question bank, quiz and assessment authoring
- [ ] Learner list and individual progress
- [ ] Live session scheduling and session list
- [ ] Instructor/tutor availability and service presentation
- [ ] Earnings and payout request presentation

## Academy and institution screens

- [ ] Academy workspace and academy profile
- [ ] Institution workspace/profile
- [ ] Academy departments, programmes and courses
- [ ] Members, invitations, roles and permissions
- [ ] Learners and instructors directory
- [ ] Course instructor assignments
- [ ] Enrollment and admission review
- [ ] Institution reports and activity views

## Creator marketplace screens

- [ ] Creator onboarding and workspace
- [ ] Creator profile and public storefront
- [ ] Course submission and review status
- [ ] External channel/playlist presentation
- [ ] Media/evidence asset management
- [ ] Sales, commissions and earnings
- [ ] Payout requests and payout history

## Administration screens

- [ ] General admin dashboard
- [ ] Academy management
- [ ] User/member management
- [ ] Role and permission management
- [ ] Course review queue
- [ ] Creator review queue
- [ ] Educator affiliation/evidence review
- [ ] Payment order review and manual-payment evidence
- [ ] Subscription plans and platform billing
- [ ] Reports, analytics and audit history
- [ ] Support cases and system notifications
- [ ] Platform settings, countries and currencies

## Shared interface states and quality

- [ ] Every list: loading, populated, empty, filtered-empty and failure states
- [ ] Every form: required fields, validation, disabled/saving and success/failure feedback
- [ ] Destructive actions: confirmation and clear outcome
- [ ] No dead-end buttons or misleading controls
- [ ] Keyboard navigation and desktop form usability
- [ ] Small-screen layouts without clipped or inaccessible controls
- [ ] Consistent reusable components and design tokens
- [ ] Accessibility: contrast, labels, focus and scalable text
- [ ] Demo mode is visibly labelled and never implies real server-side changes

## Existing screen files discovered in the current Flutter client

The repository already contains screen modules under:

- `lib/screens/auth/`
- `lib/screens/catalogue/`
- `lib/screens/student/`
- `lib/screens/instructor/`
- `lib/screens/creator/`
- `lib/screens/institution/`
- `lib/screens/admin/`

It also contains a guest workspace preview with role-based sample workspaces. These are the starting point for the UI-first pass, not a declaration that every item above is complete.

## UI acceptance gate before integration

Do not begin the broad API-wiring phase until:
1. Every applicable checklist item has a real screen or an explicitly documented out-of-scope decision.
2. All navigation routes can be reached through the UI.
3. Demo interactions have coherent local outcomes and clear demo labels.
4. Responsive layouts are checked at phone and desktop widths.
5. Form and screen widget tests cover the critical navigation and validation paths.

Only after this gate should the integration phase map each screen action to an API contract and test authenticated/unauthenticated behavior.


## Standalone demo entry-point coverage
- Added `frontend/academiyat_app/test/main_demo_test.dart` to launch `MyAcademyDemoApp` itself, verify direct no-login role selection and synthetic-data boundary messaging, then enter the guest workspace.
- Included the entry-point test in the standalone demo workflow's test and analyze commands. This adds a real application-root smoke test rather than testing only the nested preview screen.
- Test is authored but remains unexecuted until a successful Flutter runner is available.

## Responsive role-selection smoke coverage
- Extended `test/main_demo_test.dart` with a narrow mobile viewport (390×844), scroll-to-last-role navigation, opening the partner/sponsor workspace, and Flutter exception checks before and after navigation.
- This complements the desktop root-entry smoke test and guards against a demo that works only at wide desktop sizes. The test is authored; it has not been reported as passing until a runner executes it.

## Instructor learner-progress screen hardening
- Replaced the ambiguous empty message (which mixed 'no learners' with 'interface unavailable') with a dedicated empty state and explicit refresh action.
- Server/permission errors now offer retry; the login action appears only for authentication-related errors, rather than sending users to sign-in for HTTP 403/503 failures.
- Added an injectable learner loader for deterministic widget tests and three tests covering empty state/refresh, server error, and authentication error states.
- Included the new screen and tests in the demo workflow's targeted analyze/test commands. Tests are authored but not yet verified as passing by a runner.

- Added a fourth learner-progress widget test that verifies a populated learner row, progress percentage, completed/total lessons, assessment attempts and score, certificate status, and enrollment status.

## Admin reporting dashboard expansion
- Replaced the two-count report stub with a responsive catalogue report: academy/course metrics, course counts by education stage, searchable published-course rows, and academy labels.
- Reused the catalogue service so the page benefits from the existing cached-catalogue fallback; added a retryable error state and a useful zero-content state.
- Added three widget tests for populated reports/search, empty catalogue, and retry after a server error. Included the page and tests in the demo workflow's targeted analysis/test commands. These tests are authored, not yet verified as passing.


## Account profile screen resilience — 2026-12-14

- Added an injectable profile data source for deterministic widget tests and embedded previews.
- Added a dedicated retryable profile-load error state; login is shown only for authentication-related errors instead of every server failure.
- Kept the signed-out state distinct from server errors and added responsive wrapping for retry/login actions.
- Added four widget tests covering populated identity and memberships, signed-out navigation affordance, retry after HTTP 503, and authentication-specific actions.
- Added the profile screen and test to the standalone demo's targeted analysis/test commands. Tests are authored but remain unexecuted until a working Flutter runner is available.


## Institution workspace states and membership navigation — 2026-12-14

- Added an injectable membership loader for deterministic preview and widget-test coverage.
- Separated the empty institution-membership state from server and authentication failures; retry is always available, while sign-in is shown only for authentication errors.
- Added a clear route to the academy workspace when the account has no institution-admin memberships, plus a visible refresh action.
- Added five widget tests for populated memberships, empty state, server failure, authentication failure, and refresh behavior.
- Included the institution workspace and its tests in the standalone demo's targeted analysis/test commands. Tests are authored but remain unexecuted until a working Flutter runner is available.


## Subscription plan management testability and validation — 2026-12-14

- Added injectable plan loading and submission hooks while preserving the authenticated API path as the default runtime behavior.
- Added widget coverage for plan/price rendering, empty state, retry after a server error, and validated plan creation through the injected submit path.
- Included the subscription-plan screen and its widget tests in the standalone demo's targeted analyze/test commands. Tests are authored but not yet executed by a working Flutter runner.


## Learner order history and status refresh — 2026-12-14

- Added injectable paged-order and order-status loaders while retaining the authenticated OrdersService as the default.
- Server failures now expose retry without incorrectly forcing sign-in; sign-in is only offered for expired/missing authentication.
- Added widget tests for the empty order history, order details and verified status refresh, retry after HTTP 503, and authentication-specific sign-in affordance.
- Included the learner order screen and tests in the standalone demo's targeted analysis/test commands. Tests are authored but remain unexecuted pending a functioning Flutter runner.


## Educator credential screen lifecycle and retry — 2026-12-14

- Fixed a missing initialization hook: the educator credential page now checks the educator profile on entry instead of remaining indefinitely on its loading indicator.
- Added injectable profile and credential loaders for deterministic previews and tests while preserving authenticated API calls as the default behavior.
- Distinguished a missing profile from a failed profile request; server/auth failures now show a retry action instead of presenting a misleading profile-creation form.
- Added four widget tests for profile/credential loading, missing-profile creation, profile-request retry, and credential-list refresh after a server error.
- Included the screen and tests in the standalone demo's targeted analyze/test commands. Tests are authored but remain unexecuted until a working Flutter runner is available.


## Live session screen retry and safe joining — 2026-12-15

- Added an injectable session loader and meeting opener so the screen can be previewed and tested without live credentials or external meeting launches.
- Added explicit retry states for failed loads and refresh controls for empty results.
- Rejected malformed session rows instead of silently dropping them; meeting links must use HTTPS and cannot embed user credentials.
- Added four widget tests for empty/refresh, server retry, successful session joining, and rejection of insecure meeting URLs.
- Included the live-session tests in the standalone demo workflow. Tests are authored but remain unexecuted until a Flutter runner completes them.


## Identity password-change screen quality pass — 2026-12-15

- Added an injectable password-change action so the screen can be exercised in deterministic widget tests without calling the live API.
- Added an explicit current-password required check, confirmation matching and minimum-length validation; added password autofill hints.
- Guarded asynchronous success/error UI updates after disposal to prevent setState-after-dispose failures.
- Added four widget tests for missing current password, mismatched confirmation, too-short new password, and successful submission/field clearing.
- Included the password-change screen and its tests in the standalone demo workflow's analyze/test commands. The tests are authored, not yet executed or claimed passing.
- Updated authored coverage inventory to 52 tests across 13 files (12 screen-level files plus the standalone demo entry-point test).


## Academy invitation acceptance UI quality pass — 2026-12-15

- Extracted the invitation acceptance operation behind an injectable action, preserving the authenticated API implementation as the default.
- Kept the invitation token on failure for correction/retry, clear it only after successful acceptance, and retain the academy identifier confirmation when returned.
- Preserved duplicate-submit protection and guarded all asynchronous UI updates after disposal.
- Added four widget tests covering required token validation, trimmed token submission/success, actionable failure with token retention, and disabled duplicate submission while pending.
- Included the invitation screen and tests in the standalone demo workflow's targeted analysis/test commands.
- Updated authored widget-test inventory to 56 tests across 14 files (13 screen-level files plus the standalone demo entry-point test). Tests are authored, not yet executed or claimed passing.


## Instructor workspace recovery and coverage — 2026-12-15

- Added an injectable course loader to the instructor workspace so the screen can be previewed and tested without a live API or credentials.
- Server failures now provide a retry action without incorrectly forcing sign-in; sign-in is shown only for signed-out or expired-session messages.
- Clarified the empty state so an empty course assignment list is not presented as an unverified server-feature outage.
- Added four widget tests covering assigned-course navigation, empty state, retry after HTTP 503, and refresh behavior.
- Added the instructor workspace screen and test to the standalone demo workflow's targeted analyze/test commands.
- The four tests are authored but have not yet been executed by a successful Flutter runner. The global UI acceptance checklist remains open.


## Assessment-taking screen recovery and demo coverage — 2026-12-15

- Added an injectable assessment loader while preserving the authenticated API request as the normal runtime path.
- Assessment load failures now show a clear retry action instead of a dead-end error message.
- Submission is disabled when the assessment contains no questions, while preserving duplicate-submit protection and the existing enrollment requirement.
- Added three widget tests for injected assessment content, retry after a failed load, and disabled submission for an empty assessment.
- Included the assessment screen and test in the standalone demo workflow's targeted analyze/test commands. These tests are authored but have not been executed by a successful Flutter runner.


## Learner dashboard retry and independent recovery — 2026-12-15

- Added injectable enrollment and certificate loaders to make the learner dashboard deterministic in demo/widget tests while retaining authenticated API loading as the default.
- Enrollment-list server failures now expose a dedicated retry action without incorrectly forcing sign-in; certificate-list failures can be retried independently without reloading enrollments.
- Added two widget tests for retrying a failed enrollment list and retrying certificate loading independently.
- Included the learner dashboard screen and tests in the standalone demo workflow's targeted analysis/test commands. The tests are authored, not yet executed by a successful Flutter runner.


## Academy course-creation validation repair — 2026-12-15

- Repaired a malformed course-ID validation expression in the academy course administration screen that prevented Dart parsing.
- Course creation now validates the identifier format and requires Arabic and English course titles before allowing submission.
- Added the academy course administration screen to the standalone demo's targeted Flutter analysis list so this class of syntax issue is checked by CI.


## Guest workspace full role-section navigation audit — 2026-12-15

- Added a comprehensive widget test that enters all 19 guest-preview roles and opens every declared navigation section (approximately 110 role/section combinations).
- Each section is checked for successful rendering and absence of Flutter framework exceptions; the existing dedicated parent teacher-contact regression test remains in place.
- This expands navigation coverage beyond checking role entry buttons alone. It does not imply that every preview is a production workflow: demo records remain synthetic and local.
- The test is committed as 2c0c3a026847e4ab2ca2be93cc3766e8b9a25406. GitHub Actions runs 49437936861 (demo builds) and 49437936804 (CI) failed before any job steps were reported; no artifacts were produced. Flutter tests and analysis therefore remain unexecuted.


## Guest catalogue record-edit coverage — 2026-12-15

- Added a widget test for editing one of the catalogue preview's synthetic records, validating the edit dialog fields and confirming the updated values appear in the local list.
- Together with the add/delete/search test, this now covers the local preview record-management loop; these actions remain in-memory and do not persist to an account or backend.
- Latest branch head at this audit: 478cc37dee50b781af2b7a114717c624cf372a65. CI runs 49438060974 and 49438060984 again failed with no reported job steps and no artifacts. Runtime verification remains blocked.


## Navigation test hardening and mobile layout — 2026-12-15

- Corrected the all-role navigation test so it interpolates each role's actual Arabic label instead of searching for a literal placeholder string. This was a test defect found during source audit, not a confirmed app runtime defect.
- Added a compact 390×844 widget test for the student's horizontal section-chip navigation and certificate preview.
- Latest test source contains 20 widget tests in this file. These tests are committed but not yet executed because the hosted jobs are failing before runner allocation.
- Retried the latest failed CI and demo-build workflow runs. Both retry attempts again completed in approximately four seconds with runner_id=0 and an empty steps array for every job. This confirms no runner executed checkout, Flutter, .NET, Python or other build/test commands; it does not identify the underlying GitHub Actions service/account cause.
- No APK, EXE, Web archive, API artifact or iOS bundle was generated. Do not treat the source tests as passing until a runner actually executes them.


## Latest CI confirmation — 2026-12-15

- Branch HEAD: 147dabd88987621cb34b87640116375dfc94b363.
- Pull-request runs 49443753430 (Academiyat CI) and 49443753437 (MY ACADEMY Demo Builds) failed across all jobs. Raw GitHub job records show runner_id=0 and steps=[] for every job, with jobs ending within seconds.
- The repeated failure is upstream of the workflow commands. The available records do not identify whether this is an account, repository, or GitHub-hosted runner service restriction; no root cause is asserted.
- The branch remains unmerged. No release artifacts exist, and the 20 guest-workspace widget tests remain unexecuted.

## Mobile guest role-picker regression coverage — 2026-12-15

- Added a 390×844 viewport widget test that scrolls the no-login role selector, opens the student workspace, and asserts no Flutter framework exception/overflow is reported by the test binding.
- The guest workspace test file now contains 21 widget tests. This is authored source coverage only; the test has not been executed because the latest GitHub Actions jobs failed before runner steps were reported.
- Latest observed Actions runs for the current branch: 49443839356 (Academiyat CI) and 49443838271 (MY ACADEMY Demo Builds). Their jobs completed as failures with no step summaries/logs available; no successful build/test or release artifact is claimed.
- Latest code commit: 7046ca192a7679261521ab9564a6fc94c0113ea5.
## Standalone demo run instructions — 2026-12-15

- Expanded `frontend/academiyat_app/tools/BUILD-DEMO.md` with direct Chrome and Windows `flutter run` commands, the static Web output location, and an explicit warning that the iOS workflow output is unsigned and is not an App Store-ready IPA.
- This documentation change does not alter the demo application or claim that any platform build has succeeded.
- Latest code/test commit: `7046ca192a7679261521ab9564a6fc94c0113ea5`; the current documentation revision is tracked by the branch head and PR #272.

## Standalone demo entry-point smoke test — 2026-12-15
- Added a widget smoke test that boots the actual `MyAcademyDemoApp` root at a 390×844 viewport and verifies it opens directly into the guest role selector, exposes the student entry, has no login action on the initial screen, and reports no Flutter framework exception.
- Guest preview test source now contains 22 widget tests. These are authored regression checks only; they are not reported as passing until CI executes them.
- The demo workflow and CI workflow both trigger for changes to the Flutter test path through the PR target branch; latest run evidence is recorded after the new commit is observed.

## Latest Actions verification — 2026-12-15 02:43 UTC
- The new `MyAcademyDemoApp` smoke test and its documentation triggered fresh pull-request runs: `49449002837` (MY ACADEMY Demo Builds) and `49449002827` (Academiyat CI).
- Both runs completed with failure. The returned job records contain no step summaries (`steps: null`), and attempts to retrieve job logs returned GitHub `BlobNotFound`; both runs have zero artifacts. This does not establish a source-code failure or prove a particular runner/billing cause; it means no test/build output is available to validate.
- The guest-preview test source contains 22 widget tests, including the root-app smoke test. None is represented as executed or passing.
- Latest code/test commit: `2d5ad49e6096a61d7f8317fffb2466d1411ddd72`; latest documentation commit: `b6a7d7ee7cdfc30b67595314088d3f14d7e3418a`.

## Learner course-progress duplicate-list fix — 2026-12-15
- Static review found that the `دوراتي` learner section matched both the general course-list condition and the progress-list condition, rendering duplicate course lists.
- Updated the guest workspace section selection so progress-oriented sections render only the progress list.
- Added a widget regression test asserting exactly one `متابعة التعلم` heading and no general `الدورات والبرامج التجريبية` heading in the learner's `دوراتي` section.
- Guest-preview test source now contains 23 widget tests. This is source-level coverage only; no test pass is claimed because the latest Actions jobs failed before runner allocation (`runner_id=0`, `steps=[]`).
- Fix commit: `483e3d2e1cd497aab0a0d89d483d38826ffa222b`; regression test commit: `125b5bab34311be9fa144cf9ab4c9b5c13701bf4`.
## Follow-up verification after learner progress fix — 2026-12-15 02:46 UTC
- New code commits: `483e3d2e1cd497aab0a0d89d483d38826ffa222b` (remove duplicate learner course list) and `125b5bab34311be9fa144cf9ab4c9b5c13701bf4` (regression test); documentation commit `a13992a240f1974ffe3347aa6196009a4aefe74c`.
- The guest preview suite now contains 23 widget tests. The new test checks that the learner's `دوراتي` section displays one progress list and does not display the generic course-list heading. Source was inspected; test execution remains unverified.
- Fresh Actions runs for this commit: `49449435035` (Academiyat CI) and `49449435054` (MY ACADEMY Demo Builds). Both failed; their job records have no step summaries and both runs produced zero artifacts. Earlier direct job records on this repository show `runner_id=0`; current failure evidence still contains no compiler/test output, so no code-level failure or specific infrastructure cause is inferred.
- No APK, EXE, Web bundle, API publish, or iOS package was generated. PR #272 remains open and unmerged.

