# Role and Access Verification Matrix

This document separates client-side navigation tests from server-side authorization. A hidden or disabled Flutter action is not an authorization boundary; every protected API operation must independently validate the authenticated user, active membership, tenant scope, and resource ownership/assignment.

## Verified source inventory

The current branch contains these test files:

- Flutter: 60 test files under `frontend/academiyat_app/test/`.
- ASP.NET Core: 34 test files under `backend/Academiyat.Api.Tests/`.
- Learning-AI: 2 pytest files under `services/learning-ai/tests/`.

These are file counts, not test-case counts or pass results. The repository's CI run was previously blocked before jobs started by an account-level GitHub Actions billing/runner restriction. No claim of successful execution is made here.

## Client navigation and screen coverage

| Area | Existing evidence | What it proves | What it does not prove |
|---|---|---|---|
| Academy workspace | `test/screens/admin/academy_workspace_role_gate_test.dart` | Academy tools are shown to `academy_admin` and hidden for listed generic/institution/instructor/student roles. | API rejects unauthorized direct requests. |
| Profile-derived capabilities | `test/services/home_role_access_test.dart` | Active academy memberships and institution membership states influence navigation capabilities; malformed IDs fail closed in tested cases. | The API's database-backed authorization is correct for every operation. |
| Institution workspace | `test/screens/institution_workspace_page_test.dart` | UI behavior and a tested institution-role action matrix, including reports and invitation workflows. | Cross-tenant isolation at the HTTP/database boundary for every route. |
| Instructor workspace | `test/screens/instructor_workspace_page_test.dart` | Assigned-course workspace, empty/error/retry/refresh states. | Direct API access by an unassigned instructor is rejected for every route. |
| Student learning | `test/screens/student_learning_dashboard_page_test.dart` | Enrollment and certificate display, independent retry states. | Enrollment ownership and progress mutation are protected under all forged-ID cases. |

## Server-side authorization observed in route handlers

The following checks are present in `backend/Academiyat.Api/Program.cs`:

| Operation | Server-side check observed |
|---|---|
| Read own profile | Authenticated principal; user is reloaded by subject ID; profile includes persisted memberships, institutions, and invitations. |
| Institution reports | Authenticated principal plus institution-scoped report lookup; inaccessible overview returns forbidden/not found depending on route. |
| Institution member list | Authenticated principal plus `InstitutionStore.ListMembersAsync(userId, institutionId)`; null result is forbidden. |
| Link/unlink academy | Authenticated principal plus store-level institution authorization. |
| Academy course creation | `CanManageAcademyAsync` restricted to `academy_admin`. |
| Educator course editing | Active user, active academy, active teaching affiliation, and course creator ownership. |
| Instructor learner progress | `IsInstructorAssignedAsync(userId, academyId, courseId)`. |
| Academy learner progress | Active user and active `academy_admin` membership for the requested academy. |
| Course review | Super-admin policy and persisted active-user/active-academy checks. |
| Level content review/update | Academy-scoped admin or content-edit policy checks. |

This is a source inspection summary, not an HTTP integration-test result.

## HTTP test-host audit — 2026-12-18

A focused inspection of the test project and its files confirmed the following:

- `Academiyat.Api.Tests.csproj` targets `net10.0`, references the API project and ASP.NET Core shared framework, but has no `Microsoft.AspNetCore.Mvc.Testing` or `Microsoft.AspNetCore.TestHost` package reference.
- The directory contains 34 C# test files. There is no test factory, HTTP client fixture, or route-level authorization test class in that directory.
- `SqlMigrationIntegrationTests.cs` is a PostgreSQL-backed store/migration integration suite: it constructs `IdentityStore` directly and uses Npgsql to seed/query data. It does not exercise API middleware, JWT bearer authentication, endpoint routing, or HTTP status codes.
- `CourseSecurityTests.cs` invokes services such as `AssessmentGradingService` and `ContentAuthoringStore` directly against temporary content files; it is not an HTTP test.
- `Program.cs` performs database initialization during startup and JWT validation reloads the persisted active role. A realistic HTTP test host must therefore use PostgreSQL migrations, persisted identities, and production JWT validation rather than a test-only role-claim shortcut.

A detailed phased implementation design, route shortlist, and exit criteria are recorded in [API HTTP Authorization Integration Test Plan](api-http-integration-test-plan.md). No HTTP test host has been implemented or executed yet.

## Priority gaps to close

1. **Route-level authorization integration tests.** Add authenticated HTTP tests using a real test host and PostgreSQL fixtures. For each protected route, assert allowed and forbidden responses for super-admin, academy-admin, assigned instructor, unassigned instructor, student, institution roles, inactive user, and anonymous caller as applicable.
2. **Tenant isolation.** Create two academies and two institutions. Prove that a valid role in tenant A cannot read or mutate tenant B by changing route IDs.
3. **Resource ownership.** Prove instructors cannot edit another creator's course and cannot read learner data for courses they are not assigned to.
4. **Institution role matrix.** Verify owner/admin/academic-manager/finance/viewer permissions independently for reports, member management, academy linking, ownership transfer, invitations, and sensitive mutations.
5. **Revocation and stale tokens.** Prove suspended/revoked membership and changed global roles take effect even when the client still holds an otherwise valid JWT.
6. **Negative mutation tests.** For every forbidden write, verify the database and audit log remain unchanged.
7. **End-to-end client/API contract tests.** Replace mocked-only screen paths with a smaller set of real HTTP contract tests for login, profile hydration, invitation acceptance, course assignment, enrollment, progress, assessment, and certificate issuance.

## Important distinction

The existing Flutter role helper explicitly describes itself as a presentation filter. Treat it only as navigation UX. The security boundary must remain in the API and persisted data store. Do not expand client-visible capabilities as a substitute for server authorization tests.


## First real HTTP authorization test slice — 2026-12-18

An initial route-level test host has now been added:

- `backend/Academiyat.Api.Tests/AuthenticationHttpIntegrationTests.cs` uses `WebApplicationFactory<Program>` and the production JWT bearer pipeline.
- It uses the configured PostgreSQL test database and creates/deletes a unique test account.
- Covered assertions: anonymous profile request → 401; authenticated student profile request → 200; student request to SuperAdmin institution listing → 403; persisted promotion to super_admin with a matching token → 200; stale student-role token after the database role change → 401. Marking the account inactive also causes a newly signed token to be rejected (401).
- The test is PostgreSQL-gated and is included by the local Windows validation script, which sets `ACADEMIYAT_TEST_CONNECTION_STRING` before running `dotnet test`.

This test source has **not yet been executed**. Do not count these cases as passed until a local Windows run completes successfully. It is a narrow proof of the HTTP/JWT/role-policy path, not completion of the full role matrix.

