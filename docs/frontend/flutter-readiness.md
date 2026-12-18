# Flutter frontend readiness audit

## Scope and entrypoint

- Production entrypoint: `lib/main.dart` delegates to `lib/main_v2.dart` (`AcademiyatAppV2`). The previous demo entrypoints are separate and are not the production entrypoint.
- The production app opens `AcademiyatHomePage`, which loads the public catalogue and resolves the current user's server-authoritative profile before exposing role workspaces.
- Inventory at this audit: 45 screen widgets across admin (16), auth (6), catalogue (10), creator (3), institution (2), instructor (6), and student (2).
- Test inventory after the video-player addition: 64 Flutter test files; each of the 45 listed screen widgets now has a directly named screen test file. This is file-level inventory only, not evidence that every screen state or playback path is covered or passing.

## Work completed in this pass

- Fixed workspace-drawer authentication navigation: after successful sign-in or leaving guest mode, the home page now reloads `/auth/me` and rebuilds role-specific navigation. Previously, sign-in launched from the drawer could leave the visible role links stale until a separate refresh action.
- Added an injectable auth-page builder and a widget regression test for the drawer sign-in -> role profile refresh flow.
- Added injectable HTTP/session dependencies to `EducatorAffiliationsPage` and widget tests for loading academy affiliations, submitting an affiliation request, and showing a retry state on API failure.
- A source-level pattern scan covered all 45 screen files and found no explicit TODO, FIXME, `UnimplementedError`, or exact empty `onPressed`/`onTap` handler patterns. This does not prove every callback is functionally correct; request/response behavior and end-to-end navigation still require execution.

## Screen inventory

### Admin
- `academy_course_instructors_page.dart`
- `academy_courses_page.dart`
- `academy_learners_page.dart`
- `academy_workspace_page.dart`
- `admin_dashboard_page.dart`
- `course_instructors_page.dart`
- `course_review_queue_page.dart`
- `create_level_page.dart`
- `creator_payout_requests_page.dart`
- `creator_review_queue_page.dart`
- `educator_affiliation_review_page.dart`
- `institution_directory_page.dart`
- `memberships_page.dart`
- `payment_orders_page.dart`
- `reports_page.dart`
- `subscription_plans_page.dart`

### Auth
- `accept_academy_invitation_page.dart`
- `auth_page.dart`
- `change_password_page.dart`
- `email_verification_page.dart`
- `forgot_password_page.dart`
- `profile_page.dart`

### Catalogue and learning
- `assessment_page.dart`
- `course_detail_page.dart`
- `course_levels_page.dart`
- `guest_workspace_preview_page.dart`
- `home_page.dart`
- `level_detail_page.dart`
- `live_sessions_page.dart`
- `pdf_viewer_page.dart`
- `platform_ui_catalog_page.dart`
- `video_player_page.dart`

### Creator
- `creator_finance_page.dart`
- `creator_workspace_page.dart`
- `earnings_page.dart`

### Institution
- `institution_finance_page.dart`
- `institution_workspace_page.dart`

### Instructor
- `content_editor_page.dart`
- `educator_affiliations_page.dart`
- `educator_credentials_page.dart`
- `instructor_workspace_page.dart`
- `student_progress_page.dart`
- `visual_level_editor_page.dart`

### Student
- `learning_dashboard_page.dart`
- `orders_page.dart`

## Remaining work before declaring the frontend ready

1. Run `dart format` on changed files, then `flutter analyze` and the complete `flutter test` suite.
2. Extend direct widget coverage from invalid video URL handling to successful playback/controller lifecycle; continue verifying navigation and responsive layouts, keyboard, focus, semantics, and long-content behavior.
3. Verify every screen's API request/response contract against the current backend and test loading, empty, unauthorized, validation, server-error, and retry states.
4. Verify role visibility for every role and direct deep-link/API denial for unauthorized roles; client-side hiding is not authorization.
5. Build and launch the production Windows app and the supported web/mobile targets; verify media playback, secure storage, file picking, and URL launching on each target.
6. Resolve any analyzer, test, runtime, or build failures before calling the frontend complete.

## Verification status

The new source and widget tests are committed, but **no Flutter formatter, analyzer, widget test suite, integration test, or platform build has been executed** for this pass. GitHub Actions runner startup has previously been blocked at account-level spending/runner provisioning before job steps. This document is an audit record, not a passing CI report or release certification.

## Additional lifecycle and API-contract review

- Verified the educator affiliation UI request/response contract against `EducatorCreatorEndpoints.cs` and `IdentityStore.ListActiveAcademiesAsync`: public academy items contain `id` and localized `displayName`; affiliation records expose `academyId`, `role`, and `status`; the create endpoint returns HTTP 201; both list and create routes require authorization.
- Updated the guest banner to use the same injectable authentication route as the drawer, retaining the post-auth profile refresh.
- Fixed a video-player lifecycle race: if media initialization completes after the page is disposed, playback is no longer started on the disposed controller.
- Added an educator-affiliation widget test for HTTP 401 session expiry and token cleanup.
- These are source changes and contract inspections only; no Flutter test, analyzer, formatter, or platform build has been executed.

## Lesson video player hardening

- The player now rejects empty, malformed, non-HTTP(S), and host-less stream URLs before creating a platform controller; it displays an inline Arabic validation error instead of allowing URI/controller construction to fail during widget initialization.
- Playback pause/resume now awaits the controller operation and reports platform failures in the player UI. The nullable controller lifecycle is guarded during initialization, playback, rendering, and disposal.
- Added standalone widget tests for empty URLs, non-HTTP schemes, and HTTP URLs without a host. This closes the previously identified gap: the video player was the only one of the 45 listed screen files without a directly named screen test.
- Execution status remains unchanged: these widget tests have been authored but not run in a Flutter SDK environment; analyzer, formatter, and platform builds remain outstanding.
## PDF viewer link validation

- Extended the live-session widget coverage to verify that HTTPS meeting URLs embedding username/password credentials are rejected before the meeting opener is called; the existing insecure-HTTP regression remains in place.

- Hardened the external PDF viewer so it accepts only absolute HTTPS URLs with a non-empty host and no embedded user-info; malformed, HTTP, and credential-bearing URLs are rejected before invoking the platform URL launcher.
- Guarded the post-frame auto-open callback and opening action against a disposed widget or duplicate in-flight open.
- Added widget regressions for HTTP and malformed host-less PDF URLs, including assertions that the injected external opener is never called.
- Reviewed the backend media access contract in \`Program.cs\`: PDF stream URLs intentionally carry a short-lived query capability for external viewers that cannot attach authorization headers; video streams use the authorization header. The Flutter PDF route therefore consumes the server-provided signed stream URL without moving the capability into a separate header that the external viewer cannot send.
- These tests are committed but have not been run. The PDF viewer hardening does not constitute a verified device-level external-app launch.

## Assessment submission result contract

- Matched the Flutter submission payload to the backend SubmitAssessmentRequest contract: the request body contains only the answers dictionary keyed by question ID, with each answer represented as a string array. Removed unrelated academy/course/level fields from the POST body; those identifiers are already carried by the route.
- The assessment result now displays earned score against maximum score and the backend pass/fail outcome, while remaining compatible with response variants that omit one of those optional fields.
- Added injectable submission handling and widget regressions for normalized answer serialization, successful pass results, unsuccessful results, and locking a successfully submitted attempt.
- Tests are committed but not executed; API integration and actual grading still require runtime verification.

- Content editor loading now checks widget mounting before touching text controllers or calling setState after an asynchronous load; added a regression for navigating away while the load is pending. This widget test is committed but unexecuted.


## Instructor workspace request deduplication

- The workspace now derives an ordered, unique list of academy IDs from active instructor and academy-admin memberships before requesting each academy catalogue. Multiple active memberships in one academy no longer trigger duplicate catalogue HTTP requests; academy-admin capability remains computed independently from the complete membership set.
- Added a unit regression for duplicate academy memberships, inactive memberships, whitespace normalization, and first-seen ordering.
- The regression is committed but **not executed**. Formatter, analyzer, full Flutter tests, and platform builds remain outstanding.


## Visual level editor lifecycle

- Moved the mounted check to immediately after asynchronous level retrieval and before assigning loaded data, disposing/replacing draft objects, or writing to text controllers. A delayed response can no longer mutate disposed editor state after navigation away.
- Added a widget regression that opens the editor with a pending load, navigates back, completes the load, and asserts that no framework exception occurs and the closed editor does not reappear.
- The regression is committed but **not executed**; no Flutter formatter, analyzer, full test suite, or platform build is claimed.


## Educator credential file-picker lifecycle

- The credential PDF picker now checks `mounted` immediately after the platform picker returns and before any `setState` or upload work. Its picker is injectable so the asynchronous return path can be exercised deterministically.
- Added a widget regression that opens the educator credentials page, starts a pending picker, navigates away, then returns a selected file and verifies that no disposed-widget exception occurs and no upload flow is started on the closed page.
- The test is committed but **not executed**. Flutter formatter, analyzer, full tests, and platform builds remain outstanding.


## Defensive rendering of instructor learner metrics

- Hardened learner progress rendering against inconsistent numeric fields: numeric JSON values and numeric strings are accepted; malformed or absent optional values fall back safely instead of throwing during list construction. Progress remains clamped to 0–100, and an invalid average score displays as unavailable.
- Added a widget regression covering numeric strings, out-of-range progress, and malformed optional metric values.
- The new regression is committed but **not executed**. Flutter formatter, analyzer, full tests, and platform builds remain outstanding.


## Learner identity field contract

- Compared the Flutter learner card with both instructor and academy-admin learner-progress response projections in the API. The server exposes `studentId`; the UI now uses it as the identity fallback when an email is absent, before falling back to legacy `userId` or enrollment ID fields.
- Added a widget regression for an API-shaped learner record without an email. Test is committed but **not executed**.

## Educator affiliation reload ordering

- Added a monotonically increasing load generation to the educator affiliations screen. When refreshes overlap, only the newest request may update academy/affiliation data, surface an error, or clear the loading state; a slower older response is ignored before processing its status or payload.
- Added a deterministic widget regression that starts two loads, completes the newer response first, then completes the older response and verifies that the older academy list cannot overwrite the latest data.
- The source and regression are committed but **not executed**. Flutter formatter, analyzer, complete widget tests, and platform builds remain outstanding.

## Educator affiliation submission protection

- The affiliation request action now returns immediately if a submission is already in progress or the widget has been disposed; it also checks `mounted` after asynchronously retrieving the access token before sending the POST. This prevents duplicate submissions and avoids starting a network write after the user has left the screen.
- Added a widget regression that holds the first POST open, attempts a second tap while the submit button is disabled, and verifies that only one request is sent.
- The source and regression are committed but **not executed**. Flutter formatter, analyzer, full widget tests, and platform builds remain outstanding.

## Educator credential submission lifecycle

- Added a per-credential in-flight guard so repeated taps cannot submit the same unsubmitted credential multiple times. The row action is disabled while its request is pending, and the guard is cleared when the operation completes.
- Added an injectable credential-submission action and a widget regression that holds the first request pending, attempts a second submission, and verifies that only one request is dispatched.
- Added `mounted` checks after asynchronous access-token retrieval and before starting profile-save, profile-create, credential-submit, and credential-save POST requests. This avoids beginning write requests after the user has navigated away.
- These source changes and the widget regression are committed but **not executed**. Flutter formatter, analyzer, full widget tests, and platform builds remain outstanding.

- Follow-up lifecycle hardening: after the profile-save, profile-submit, and credential-create POST requests return, the page now checks `mounted` before starting any subsequent workflow step or touching UI state. Profile save/submit HTTP 401 responses also clear the expired access token rather than leaving the user with a stale session.

## Content editor authentication lifecycle

- The content editor now checks `mounted` immediately after access-token retrieval in both level loading and level saving. If the user leaves the editor while authentication is pending, the page no longer starts a follow-up GET/PUT request after disposal.
- This is a source-level lifecycle guard; no dedicated delayed-token test was added because the current page does not expose an injectable token provider. Existing content-editor widget regressions remain committed but unexecuted.

## Administrator educator-affiliation review

- Hardened the review action against overlapping requests for the same affiliation, checks that the page is still mounted after access-token retrieval, and URL-encodes the affiliation ID as a single route segment before calling the review endpoint.
- Added an injectable review operation and a widget regression that holds approval pending, attempts the same decision again, and verifies that only one review action is dispatched before the queue refreshes.
- The new regression is committed but **not executed**. Flutter formatter, analyzer, full widget tests, and platform builds remain outstanding.

## Course instructor assignment lifecycle

- The course instructor screen now blocks duplicate assignment calls at the method boundary, even if the action is triggered outside the disabled button. It also checks widget mounting after token retrieval before starting catalogue, assignment, or removal HTTP requests, and prevents a removal confirmation opened during another save from starting a concurrent write.
- Added a widget regression that holds an assignment request pending, attempts a second assignment, and verifies that only one operation is dispatched.
- The regression is committed but **not executed**. Flutter formatter, analyzer, complete tests, and platform builds remain outstanding.

## Academy learner metrics compatibility

- `AcademyLearnersPage` now parses numeric JSON values and numeric strings defensively for progress and average assessment score. Malformed/non-finite optional values render safely, and progress is clamped to 0–100 before display.
- Added a widget regression covering numeric strings, malformed values, and out-of-range progress. The test is committed but **not executed**; Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Institution directory asynchronous lifecycle

- Institution ownership recovery now checks that the page is still mounted after asynchronously loading eligible owners and after the confirmation dialog returns. Institution status changes also stop after confirmation or token retrieval if the page has been disposed, preventing stale-context dialogs and writes after navigation.
- Added a widget regression that disposes the directory while recovery candidates are pending, then completes the future and verifies that no dialog or framework exception occurs. The regression is committed but **not executed**.

## Academy course creation lifecycle

- `AcademyCoursesPage` now prevents opening overlapping course-creation dialogs, disables the creation action while the dialog is active, stops before issuing the create request if the page was disposed during token retrieval, and clears an expired token on HTTP 401.
- Added a widget regression for invalid course identifiers and missing localized titles. The regression is committed but **not executed**.

## Creator payout queue request ordering and authentication

- `CreatorPayoutRequestsPage` now tags each queue load with a generation so stale responses/errors cannot overwrite a newer refresh/filter result. It checks mounting and generation after token retrieval and asynchronous loads, and clears expired credentials when a review POST returns HTTP 401.
- Source changes are committed; no Flutter tests or platform builds have been run.

## Course review queue lifecycle and authentication

- The course-review queue now stops loading after disposal during access-token retrieval. Review confirmation returns safely when the page has been disposed, and the review action checks mounting after token retrieval and after fetching the current course version. HTTP 401 from the detail GET now clears the expired token before reporting the session expiry.
- Source changes are committed; no Flutter tests or platform builds have been run.


## Academy membership and invitation lifecycle

- Fixed the invitation-section refresh action: it previously assigned the members loader to the invitations future; it now reloads invitations through `_loadInvitations()`.
- Added mounted checks after asynchronous access-token retrieval across membership loading and invitation/member write workflows, preventing follow-up requests after the page is disposed.
- Added a widget regression asserting that refreshing invitations increments only the invitation loader and does not reload members.
- The regression is committed but **not executed**. Flutter formatter, analyzer, full widget tests, and platform builds remain outstanding.

## Admin workspace authentication lifecycle

- `AcademyWorkspacePage` now checks mounting after access-token retrieval and before requesting `/api/v1/auth/me`, preventing a follow-up load after navigation away.
- Academy, institution, and course creation in `AdminDashboardPage` now check mounting after token retrieval and before their POST requests.
- These are source-level guards without new tests in this pass. Flutter formatting, analysis, tests, and platform builds remain unexecuted.

## Administrator reports bilingual search

- Reviewed the public catalogue contract: `CourseContentStore.ReadCatalogAsync` exposes only published, public, approved courses to the public catalogue endpoint.
- Fixed `AdminReportsPage` search so it indexes every available localized course title plus course ID, academy ID, and the academy's Arabic display name, rather than searching only the displayed Arabic title.
- Extended the widget regression to search by an English course title and an English academy name as well as Arabic. The test is committed but **not executed**; Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Level creation lifecycle and expired authentication

- `CreateLevelPage` now checks widget mounting after token retrieval and after the course-version GET, before continuing to the level-creation POST, and after the POST before processing its result. HTTP 401 from level creation clears the expired access token.
- Added a widget regression that holds the injected create action, navigates away, then completes it and verifies that no late navigation or framework exception occurs.
- The regression is committed but **not executed**. Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Manual payment review authentication lifecycle

- The academy payment-review screen now obtains its access token before dispatching the review operation and checks that it remains mounted. It passes that prevalidated token into `OrdersService.reviewOrder`, preventing a second asynchronous token lookup from starting a POST after the screen is disposed. It also avoids refreshing the queue after navigation away.
- `OrdersService.reviewOrder` accepts an optional prevalidated token and clears expired credentials on HTTP 401.
- Added service tests for prevalidated-token reuse and unauthorized-session cleanup. These tests are committed but **not executed**; Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Localized academy-name search correction

- Follow-up review found that the English academy-name regression added previously was not actually supported by the search index: the UI built the searchable academy map from `arabicTitle` only. The search index now joins all available localized academy title values, while the visible academy label remains Arabic. This aligns the implementation with the existing `Technology Academy` widget assertion.
- The correction is committed; the test remains **unexecuted**. Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Creator review queue disposal protection

- `CreatorReviewQueuePage` now stops after the review dialog if the page was disposed, and checks `mounted` immediately after access-token retrieval before starting the review POST. The review operation is injectable for deterministic lifecycle coverage.
- Added a widget regression that holds the review operation open, navigates away, then completes it and verifies that no late UI update or framework exception occurs. The test is committed but **not executed**; Flutter formatting, analysis, full tests, and platform builds remain outstanding.

## Subscription plan write lifecycle and session handling

- `SubscriptionPlansPage` now checks that the page is still mounted after access-token retrieval before starting a plan/price POST. A `401` response clears the expired access token and reports an explicit session-expired message.
- Added a widget regression that holds plan creation open, navigates away, then completes the injected submission and verifies there is no late UI update or framework exception. The test is committed but **not executed**; Flutter formatting, analysis, full tests, and platform builds remain outstanding.
- The same page also stops its initial plan-list request after token retrieval if the screen has already been disposed, avoiding an unnecessary post-disposal GET.

- Subscription price dialog validation text now correctly states that country code is optional. Added a widget test that verifies the optional-country path and the exact `AddPlatformPriceRequest` JSON fields/route (`currencyCode`, `provider`, `countryCode`, `providerProductId`, `amountMinor`, `reason`). Test committed, not executed.

## Subscription plan initial-load token lifecycle regression

- Made the subscription-plan screen's access-token loader injectable so its initial-load lifecycle can be tested without relying on a live authentication store.
- Added a widget regression that holds token retrieval, navigates away, then completes token retrieval and verifies the disposed page does not throw or reappear. This exercises the guard before the initial plan-list GET.
- The regression is committed but **not executed**. Flutter formatting, analysis, full tests, and platform builds remain outstanding.


## Creator payout review lifecycle and settlement reference

- Made the payout-review action and access-token loader injectable while retaining the production HTTP path and existing `SuperAdmin` endpoint contract.
- Added widget regressions for a review completing after navigation away (including disabled in-flight action controls), and for the `paid` transition requiring and forwarding a non-empty provider payout reference.
- Cross-checked the Flutter review route/body against `Program.cs`: `POST /api/v1/admin/creator-payout-requests/{requestId:guid}/review`, `ReviewCreatorPayoutRequest(Status, ProviderPayoutReference)`, and `204 No Content` on success. The endpoint requires `SuperAdmin` and an active reviewer.
- Tests are committed but **not executed**. Flutter formatting, analysis, full tests, backend tests, and platform builds remain outstanding.

## Course-review dialog concurrency guard

- The global course-review queue now allows only one confirmation dialog at a time. While a decision dialog is open, other approve/reject actions and manual refresh are disabled; the handler also rejects a second invocation defensively.
- Added a widget regression that opens an approval dialog, verifies competing review and refresh controls are locked, then cancels and verifies the controls are restored.
- The regression is committed but **not executed**. Flutter formatting, analysis, full tests, and platform builds remain outstanding.

- Follow-up review of the guard ordering: malformed course/academy identifiers are rejected before the dialog lock is acquired, so invalid queue rows cannot leave the review controls permanently disabled.

## Admin creation session handling and academy membership input validation

- Centralized the `401 Unauthorized` response handling for the three super-admin creation flows (academy, institution, and course). Each clears the expired access token and reports an explicit re-login message instead of leaving a stale session active.
- `AcademyWorkspacePage` now excludes active membership records whose `academyId` is absent or blank; such malformed rows cannot open a workspace with an empty tenant identifier.
- Added a widget regression covering blank and missing academy IDs alongside a valid active membership. The test is committed but **not executed**. Flutter formatting, analysis, full tests, and platform builds remain outstanding.


## Authentication transport testability follow-up (2026-12-19)

- `AuthService` now accepts an optional `http.Client` and routes its HTTP GET/POST operations through the injected client when supplied. Existing callers remain source-compatible and production defaults continue to use `package:http` top-level requests.
- Added `test/services/auth_service_test.dart` regressions for coalesced concurrent refreshes with rotating credentials, server-rejected refresh-token cleanup, logout waiting for an in-flight rotation and revoking the newest refresh token, and avoiding stale refresh-token reuse across account login.
- These tests are committed but have **not been executed**. Flutter format, analyzer, full test suite, and platform builds remain outstanding; this is testability/source coverage, not a passing validation claim.

- Additional logout-race hardening: `ensureAccessToken()` now captures a logout generation and refuses to return a token if logout begins while secure-storage reads or refresh work are pending. Added a delayed-read regression proving a stale access token cannot escape after logout. This additional test is committed but **not executed**.


## Manual checkout concurrency and session handling (2026-12-19)

- CheckoutService now coalesces identical in-flight manual payment submissions per academy/course, returning the same Future and preventing a second HTTP POST from being launched by repeated taps in the same service instance.
- A concurrent submission for the same course with a different payment method/evidence is rejected while the first request is unresolved.
- Added injectable HTTP and secure-storage read/write/delete adapters so checkout behavior can be tested without platform storage or network dependencies. Existing constructor call sites retain their defaults.
- A 401 response clears the local authentication session before response-body decoding, including malformed/non-JSON unauthorized responses.
- Added four focused tests: duplicate submission coalescing, conflicting in-flight payload rejection, idempotency-key reuse after an ambiguous 503 response, and 401 session clearing when the response body is malformed.
- The backend contract was cross-checked: /api/v1/learning/checkout/manual requires Idempotency-Key (8–128 chars), returns 201 for a new order and 200 for an idempotent replay, and emits the documented conflict/error codes.
- Tests are committed but **not executed**. No Flutter format/analyze/test or platform build success is claimed. The in-flight coalescing guard is per service instance; backend idempotency remains the cross-instance/server-side protection.

MediaService now accepts an optional HTTP client for deterministic tests. Both private credential uploads and media stream-access requests clear expired local credentials on HTTP 401 before parsing a response body. Added two tests using malformed unauthorized responses (upload and stream access). These tests are committed but **not executed**.


## Catalogue offline-cache reliability (2026-12-19)

- `CatalogueService` now accepts an optional HTTP client for deterministic network tests.
- A successful live catalogue response is returned even if persisting its offline snapshot fails; cache-write failure no longer incorrectly triggers stale-cache fallback in place of fresh server data.
- `CatalogueCache` accepts optional read/write adapters so secure-storage behavior can be tested without platform plugins.
- Added five service regressions: live-data preservation on cache-write failure, fallback after network failure, respecting `allowCacheFallback: false`, fallback on malformed server payload, and surfacing cache-read failures rather than fabricating an empty catalogue.
- Tests are committed but **not executed**. Flutter format/analyze/test and platform builds remain outstanding.
- Additional error-path correction: if reading the offline cache itself fails, `CatalogueService` now preserves and rethrows the original network/decoding error instead of masking it with a storage exception. The corresponding regression now asserts the original HTTP 503 failure is retained. This test is committed but **not executed**.


## Orders session-expiry handling (2026-12-19)

- Centralized expired-session handling for order GET requests. Learner order pages, full learner history pages, individual order detail, and academy pending-order queues now clear the stored access token on HTTP 401 and return an explicit Arabic expired-session error.
- Manual order review retains its existing 401 cleanup path.
- Added three service regressions for unauthorized learner page, order detail, and academy queue reads. Tests are committed but **not executed**.
