# Flutter frontend readiness audit

## Scope and entrypoint

- Production entrypoint: `lib/main.dart` delegates to `lib/main_v2.dart` (`AcademiyatAppV2`). The previous demo entrypoints are separate and are not the production entrypoint.
- The production app opens `AcademiyatHomePage`, which loads the public catalogue and resolves the current user's server-authoritative profile before exposing role workspaces.
- Inventory at this audit: 45 screen widgets across admin (16), auth (6), catalogue (10), creator (3), institution (2), instructor (6), and student (2).

## Work completed in this pass

- Fixed workspace-drawer authentication navigation: after successful sign-in or leaving guest mode, the home page now reloads `/auth/me` and rebuilds role-specific navigation. Previously, sign-in launched from the drawer could leave the visible role links stale until a separate refresh action.
- Added an injectable auth-page builder and a widget regression test for the drawer sign-in -> role profile refresh flow.
- Added injectable HTTP/session dependencies to `EducatorAffiliationsPage` and widget tests for loading academy affiliations, submitting an affiliation request, and showing a retry state on API failure.
- Source-level spot checks of the main production entrypoint, home navigation, auth, admin dashboard, instructor workspace, creator workspace, student learning dashboard, course/video/assessment/live-session/PDF screens found no explicit TODO, FIXME, `UnimplementedError`, or obvious empty `onPressed`/`onTap` handlers in the reviewed files. This was a targeted scan, not a complete semantic audit of every callback.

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
2. Add/verify direct widget coverage for video playback, navigation and responsive layouts; inspect keyboard, focus, semantics, and long-content behavior.
3. Verify every screen's API request/response contract against the current backend and test loading, empty, unauthorized, validation, server-error, and retry states.
4. Verify role visibility for every role and direct deep-link/API denial for unauthorized roles; client-side hiding is not authorization.
5. Build and launch the production Windows app and the supported web/mobile targets; verify media playback, secure storage, file picking, and URL launching on each target.
6. Resolve any analyzer, test, runtime, or build failures before calling the frontend complete.

## Verification status

The new source and widget tests are committed, but **no Flutter formatter, analyzer, widget test suite, integration test, or platform build has been executed** for this pass. GitHub Actions runner startup has previously been blocked at account-level spending/runner provisioning before job steps. This document is an audit record, not a passing CI report or release certification.
