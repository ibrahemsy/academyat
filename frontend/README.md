# Flutter client

The Flutter application is in `academiyat_app/`. It provides Arabic RTL navigation for basic, secondary, university and professional education.

## Implemented

- Loads a lightweight catalogue first, then only the selected course JSON and level JSON.
- Email/password login and academy student signup; access tokens use platform secure storage.
- Displays academy-scoped memberships and staff workspaces.
- SuperAdmin console: create academies, accounts, courses and levels; browse private and draft curriculum.
- Academy admin workspace: browse its own curriculum, create courses, assign instructors, add members and approve pending student memberships.
- Instructor workspace: only assigned courses are visible; lessons and assessments are editable using versioned JSON documents.
- Instructor course progress view can search learners by email, filter the loaded roster by enrollment status, certificate issuance, and derived learning stage (not started, in progress, or all tracked lessons completed), and sort by recent activity, progress, or email. Cohort counters summarize learning stages. The instructor can copy currently visible learner rows to UTF-8 CSV. The export includes enrollment, lesson progress, assessment summary and certificate status. CSV cells are quoted and formula-like values are neutralized; export scope is explicitly limited to the visible loaded roster.
- Course and level editors support publication status and review metadata.
- Lesson editor supports full lesson JSON, including content blocks and media references.
- Add lesson before an existing lesson, after it, or at the end of a unit.
- Assessment editor supports question and answer-key editing; student assessment UI supports course-level and level-level single-choice, multiple-choice and short-answer questions.
- Students can enrol in published courses, mark lessons complete and submit assessments for server-side grading.
- Upload MP4/WebM videos and PDF resources at course, level, unit and lesson scope; videos play through a two-hour short-lived protected stream URL and PDF files open in an external viewer.
- Loading, connection-error and retry states.
- A Flutter API diagnostics screen that checks `/api/v1/health/ready`, distinguishes API/network failures from database unavailability, and can be refreshed from the home toolbar.
- Instructor upload controls for MP4/WebM and PDF at course, level, unit and lesson scope.
- Students open authorized course files; videos play inside the app with a visible Academiyat watermark, while PDFs open through the device/browser handler.
- Student learning dashboard accepts a learning goal and optional interests, then displays ranked public-course suggestions from the protected .NET-to-Python recommendation flow. The feature remains disabled by default and requires published, public, approved catalogue entries.
- Independent creator marketplace: public educator/course catalogues, creator workspace course authoring, market-specific course prices, and a learner page for enrolled creator courses.
- Creator marketplace course pages can look up authoritative prices by country/currency and open sandbox checkout after login; paid lesson levels require an active server-side enrollment.
- Sandbox checkout does not collect real money or automatically issue a signed capture webhook; enrollment is granted only after a valid signed webhook is processed by the API.

## Run Web

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --web-port 8081 --dart-define=ACADEMIYAT_API_URL=http://localhost:8080 --dart-define=ACADEMIYAT_PAYMENT_RETURN_URL=https://YOUR_APP_HOST/
```

For `dotnet run` outside Docker, use the API URL printed by ASP.NET Core (typically `http://localhost:5000` or `https://localhost:7000`). Public signup remains disabled unless `Auth__AllowPublicRegistration=true` is configured on the API.

## Generate Android project files

The Android Gradle scaffold is generated reproducibly (it is not hand-maintained in this branch yet):

```sh
bash tools/flutter/prepare_android.sh
cd frontend/academiyat_app
flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://YOUR_API_HOST --dart-define=ACADEMIYAT_PAYMENT_RETURN_URL=https://YOUR_APP_HOST/
```

CI also generates the Android scaffold and publishes a debug QA APK when a GitHub Actions runner is available. The QA APK is for installation/testing, not Play Store publication; a release signing key and Play Console checks are still required.

No Supabase client dependency is included. The Flutter app never connects directly to tenant databases or privileged storage. Private PDF access currently opens the signed stream URL in the system/browser handler; it is not a hardened in-app PDF viewer, and users with access may still save or capture displayed content.

## Not implemented yet

Shared object storage/CDN migration, malware scanning/transcoding, PDF in-app viewer and watermarking, Google Meet OAuth and session provisioning, offline sync, live payment-provider integration, automatic sandbox webhook simulation, accessibility review and production performance testing.

The Flutter application and API have not yet completed a successful automated build in GitHub Actions. Do not treat the client as production-ready until Flutter analyze/build and device tests have passed.

- The independent creator marketplace learner course page opens a dedicated Arabic lesson reader for structured lesson content, renders text/quote/heading and selectable code blocks, displays lesson position within the unit, and provides previous/next lesson navigation. Widget tests cover localized content, code rendering, and end-of-unit navigation state.

- Marketplace lesson completion is persisted per active creator-course enrollment. The API only accepts completion for a currently published lesson in a currently published course, returns the learner's own progress, and stores the lesson content version so edited lessons must be completed again.

- Independent creator marketplace courses expose published course assessments to learners. Enrolled learners submit single-choice, multiple-choice, or short-answer responses to the authenticated API; the server grades against the approved course document's private answer key, persists attempt scores and answers, and rechecks that the same assessment version is still published before storing the attempt. Assessment-attempt records have RLS enabled and are read/written through the application API.

- Enrolled learners can retrieve their own creator-course assessment history (latest five attempts shown in the Flutter card); the history endpoint returns score, pass state, version and timestamp only, never the stored answer payload.

- The learner's creator-course enrollment list now shows a server-calculated progress bar and completed/total lesson count. Only currently published lessons count, and a completion is counted only when its saved content version still matches the published lesson version.

- SuperAdmin dashboard includes an administrative audit-log screen backed by `GET /api/v1/admin/audit-events`. It supports academy/action/resource-type filters, newest-first paging, event actor/resource details, and expandable event metadata. Academy-admin API access is restricted to their own academy; the current Flutter entry point is in the SuperAdmin dashboard.


- Administrative audit history can be narrowed to an optional ISO-8601 creation-time window. The start is inclusive, the end is exclusive, and the API limits a bounded window to 366 days.


- The administrative audit screen can filter events by the exact email address of the actor who performed the operation, in addition to academy, action, resource type, and time window.


- The administrative audit screen supports exporting the current filtered result set as CSV. The export is copied to the clipboard for pasting into spreadsheet software and is limited to 5,000 matching events per request.


- Authentication stores both the short-lived access token and the rotating refresh token in secure storage.
- When restoring a saved session, the app attempts one refresh after an expired/invalid access token, then retries loading the profile.
- Logout revokes the current refresh token where the API is reachable and always clears local credentials.


- The account profile links to a session-management screen showing active refresh sessions and their creation/expiry times.
- Users can revoke an individual session or revoke all other sessions while retaining the current one. Expired access tokens are refreshed before session-management actions.

- The account screen includes a session/device management page with active session dates, individual session revocation, and a control to end all other sessions while retaining the current one.


- The API validates the current access-token session against PostgreSQL. Revoking a device or changing the password invalidates its access token on the next protected request, not merely when its JWT expires.


- If a refresh token already consumed by rotation is replayed, the API invalidates the affected device's refresh-token family as a security response, leaving other device sessions intact; the user must sign in again.


### Account recovery screens
- The sign-in screen offers password recovery and email confirmation code requests.
- Recovery and confirmation codes are entered in-app; a successful password reset clears locally stored tokens because the backend revokes all sessions.
- Configure the backend email provider endpoint, API key, and sender identity before enabling mandatory email confirmation.


- SuperAdmin can open a paginated marketplace transaction ledger, filter by payment status, currency and a bounded ISO-8601 time window, and inspect learner email, creator workspace, provider transaction reference, gross/refunded amounts and timestamps. The current filtered result set can be exported as CSV (up to 5,000 rows) to the clipboard. This screen is a reporting view and does not itself initiate or confirm money transfers.


- The sign-in screen now supports email confirmation and password recovery through one-time codes delivered by the configured transactional email adapter. Mandatory email confirmation remains opt-in through `Auth:RequireEmailConfirmation`.
- The authentication backend rotates refresh tokens, tracks per-device session families, detects replay, and supports immediate access-token revocation. These changes are in the current stacked draft PR sequence and require CI validation before production use.


- Instructor learner-progress aggregation is scoped to the authenticated instructor's active course assignment and eligible active student enrollments before lesson and assessment summaries are calculated, avoiding course-wide aggregation for unrelated rosters.


- Academy administrators have an instructor assignment overview in the academy workspace. It summarizes instructor membership states and displays the number of assigned courses per instructor, with a refresh action. The data comes from an academy-scoped, administrator-authorized API and includes suspended/revoked membership records for operational visibility; inactive memberships do not grant course access.


- Academy administrators can copy the instructor assignment overview to the clipboard as UTF-8 CSV. The export includes instructor account ID/email, membership status, join timestamp, assigned-course count, and assigned course IDs; values are quoted and spreadsheet-formula prefixes are neutralized.
- The academy instructor assignment overview supports local email search, membership-status filtering (active, pending, suspended, revoked), and sorting by email, membership status, or descending assigned-course count. The CSV export follows the currently visible filtered and sorted instructor rows; the summary reports the total roster, visible rows, instructors with assignments, and total course assignments. The pure filtering/sorting function is covered by Flutter unit tests for case-insensitive search, membership filters, stable tie-breaking, combined filters, empty results, and source-list immutability.


- Academy administrators can manage the full non-admin membership lifecycle from the member directory: approve pending requests, activate suspended/revoked members, temporarily suspend access, or revoke academy membership. Suspension and revocation require explicit confirmation; revocation is distinct from temporary suspension and can be reversed by reactivating the membership. Academy-admin rows remain protected from these quick actions.


- The academy instructor roster cards can be expanded to inspect each assigned course by its localized title and course ID. Missing course metadata falls back to the stable course ID, and instructors with no assignments receive an explicit empty-state message.


- The course editor lets academy administrators assign each instructor as lead instructor, co-instructor, or teaching assistant. The backend validates the responsibility against an educator's active affiliation role and updates an existing assignment in place when the responsibility changes.

- Instructor assignment changes and their audit records are persisted in one database transaction; repeating an unchanged responsibility does not create a duplicate audit event.

- Role compatibility is enforced again on backend instructor access paths; changing an educator's affiliation role cannot leave an incompatible course responsibility active.

- Removing an instructor from a course and recording the removal audit event are committed atomically; the audit record retains the responsibility that was removed.


### Learning workflow feedback
- Assessment submission and lesson completion are only acknowledged after their records and audit events are committed together by the backend. Repeating completion for the same lesson version does not create duplicate audit history.


### Creator authoring feedback
- Course creation and editing, level and assessment authoring, submission for review, and market-specific price changes are acknowledged only after the backend commits the mutation and its audit event together.
- Audit persistence failures roll back the corresponding authoring change; endpoint-level duplicate audit writes have been removed.


### Creator playlist workflow feedback
- Playlist creation, video addition, reordering, submission, and administrator review are acknowledged only after the mutation and audit event commit together.
- Reordering to the current order is treated as a no-op rather than producing unnecessary history entries.


### Creator referral workflow feedback
- Referral-code creation, status changes, and first-touch attribution are acknowledged only after the corresponding database change and audit event commit together.
- Repeated first-touch attribution does not create duplicate attribution history.


### Educator and creator onboarding feedback
- Saving an educator profile, submitting it for review, adding credentials, creating a creator workspace, and linking a YouTube channel are acknowledged only after both the mutation and its audit event commit together.
- Audit metadata is minimized and does not duplicate biographies or credential evidence keys.
