# API HTTP Authorization Integration Test Plan

## Audit result (2026-12-18)

The current `backend/Academiyat.Api.Tests/Academiyat.Api.Tests.csproj` targets `net10.0`, references the API project, xUnit, and the ASP.NET Core shared framework. It does **not** reference `Microsoft.AspNetCore.Mvc.Testing` or `Microsoft.AspNetCore.TestHost`.

The test directory contains 34 C# test files. The existing suite is not an HTTP endpoint test host:

- `SqlMigrationIntegrationTests.cs` is a real PostgreSQL/store integration suite. It creates an `IdentityStore`, initializes migrations, opens Npgsql connections, inserts isolated user rows, and exercises refresh-session/password/migration behavior. It does not send HTTP requests through the API middleware or endpoint routing.
- `CourseSecurityTests.cs` constructs services such as `AssessmentGradingService` and `ContentAuthoringStore` directly against temporary file content. It does not host `Program.cs` or invoke route authorization.
- The project file contains no WebApplicationFactory/TestServer package, and the test directory listing contains no factory, HTTP client fixture, or route authorization test class.

Consequently, the existing PostgreSQL integration tests are useful evidence for database/store behavior, but they do not establish route-level authorization, JWT middleware behavior, HTTP status codes, or tenant isolation across endpoints.

## Current application startup constraints

Inspection of `backend/Academiyat.Api/Program.cs` shows:

1. The API uses top-level statements and configures JWT bearer authentication, role policy, rate limiting, CORS, exception handling, and endpoint routes in one startup entry point.
2. Startup resolves `IdentityStore` and calls `InitializeAsync(app.Configuration)` before the application begins serving requests.
3. `IdentityStore` reads `ConnectionStrings:Academiyat` (or `Database:ConnectionString`) and applies the base schema plus versioned SQL migrations.
4. The API project copies `Migrations/*.sql` to build and publish output.
5. JWT validation also checks the current persisted role through `IdentityStore.GetActiveUserRoleAsync`; test requests therefore need a real seeded user and a correctly signed token, not merely a fabricated role claim.

These constraints make a real PostgreSQL-backed test host the correct approach. Replacing authorization services with mocks would risk testing a pipeline different from production.

## Implementation sequence

### Phase A — test-host foundation

- Add `Microsoft.AspNetCore.Mvc.Testing` at a version matching the API's ASP.NET Core 10 target.
- Expose the top-level entry point to the test assembly using the supported public partial `Program` pattern, without changing production startup behavior.
- Implement a `WebApplicationFactory<Program>` fixture that:
  - sets the environment to Testing;
  - supplies a per-test PostgreSQL connection string and a 256-bit-or-stronger test JWT signing key;
  - ensures each test database is isolated and disposable;
  - waits for schema/migrations to finish before issuing requests;
  - cleans up database resources even when assertions fail.
- Do not silently skip authorization tests when PostgreSQL is missing. Mark database-dependent tests explicitly and fail with a clear setup message when the required connection string is absent.

### Phase B — middleware and authentication contract

Add HTTP tests for:

- anonymous request to a protected endpoint returns 401;
- malformed, expired, wrong-issuer, wrong-audience, and wrong-signature JWTs are rejected;
- valid token for an inactive account is rejected;
- changing the persisted global role invalidates a stale role claim;
- a valid authenticated user can call only endpoints allowed by their persisted role and active membership.

Use the production `AuthTokenService` or the same signing/issuer/audience configuration used by the API. Do not create test-only bypass headers or authentication schemes that skip the production JWT validation path.

### Phase C — tenant and resource isolation

Seed two independent academies and two institutions, plus users representing the applicable roles. For each selected route, test both positive and negative cases:

- academy A administrator cannot read or mutate academy B;
- institution A member cannot list or modify institution B members, reports, invitations, or academy links;
- assigned instructor can access only assigned courses and permitted learner progress;
- unassigned instructor and another course's owner cannot access the resource;
- student cannot access another student's enrollment, progress, assessment attempt, or certificate;
- revoked/suspended memberships stop authorizing requests even if the JWT remains otherwise valid.

### Phase D — mutation integrity

For every forbidden POST/PUT/PATCH/DELETE request:

- assert the expected 403/404 response according to the route's documented information-disclosure behavior;
- query PostgreSQL and verify the target record did not change;
- verify no success audit event was written;
- verify no cross-tenant side effect occurred.

### Phase E — CI and local validation

- Run `dotnet test backend/Academiyat.Api.Tests/Academiyat.Api.Tests.csproj` against the same PostgreSQL major version used by CI.
- Preserve test output and database logs as artifacts in the local Windows validation script.
- Only report a route as verified after its HTTP tests have executed successfully. A source review or a passing unit/store test is not a substitute.

## Initial route shortlist

Start with a small, high-value set before attempting exhaustive coverage:

| Route family | Anonymous | Student | Instructor | Academy admin | Institution role | Super admin |
|---|---|---|---|---|---|---|
| `/api/v1/auth/me` | 401 | own profile | own profile | own profile | own profile | own profile |
| Institution member listing | 401 | deny | deny unless explicit membership permission | deny unless explicit institution membership | role-specific | policy-specific |
| Institution reports | 401 | deny | deny | deny unless explicit institution membership | role-specific/read-only where defined | policy-specific |
| Academy course mutation | 401 | deny | assigned/owner rules | active academy scope | deny unless separately authorized | route-specific |
| Instructor learner progress | 401 | deny | assigned course only | active academy admin scope | deny unless separately authorized | route-specific |
| Course review | 401 | deny | deny | deny unless explicit policy | deny | active super-admin only |

The table is a test-design outline, not a statement that every route currently has identical policy. Before writing each assertion, derive its expected result from the exact endpoint and store policy; preserve intentional 404-versus-403 behavior.

## Exit criteria

The API authorization layer is not considered comprehensively verified until:

- the real production middleware and endpoint routing run inside the test host;
- the tests use PostgreSQL migrations and persisted identities/memberships;
- both allowed and denied cases exist for each protected route family;
- cross-tenant and resource-owner ID substitution is tested;
- forbidden writes are proven not to mutate data or audit logs;
- the full suite passes on the supported local Windows setup and the result is recorded.


## Initial implementation added — 2026-12-18

The first executable HTTP test slice is now present on the validation branch:

- The test project references `Microsoft.AspNetCore.Mvc.Testing` 10.0.0.
- The API exposes its top-level entry point through a public partial `Program` declaration; production startup behavior is otherwise unchanged.
- `AuthenticationHttpIntegrationTests` hosts the actual API with `WebApplicationFactory<Program>`, a PostgreSQL connection supplied by `ACADEMIYAT_TEST_CONNECTION_STRING`, and a dedicated test JWT signing key/issuer/audience.
- The test sends real HTTP requests through production JWT bearer validation and checks: anonymous access to `/api/v1/auth/me` is 401; a persisted student can read their own profile; the student is forbidden from the SuperAdmin institutions list; after the persisted role is promoted, a correctly signed super-admin token can access that route; and the old student token is rejected after the database role changes.
- Test-created users are removed in a `finally` block.
- The test also deactivates the persisted account and asserts that a newly signed token is rejected over HTTP (401). The PostgreSQL-dependent fact is skipped with an explicit reason when the test connection string is not configured.

**Execution status:** the test host and test source have been committed, but no .NET build/test run has been performed in this environment. Treat the code as unverified until the Windows validation script executes it against its disposable PostgreSQL database. The existing script already sets `ACADEMIYAT_TEST_CONNECTION_STRING` before `dotnet test`, so the new test is included in that run.

**Scope limitation:** this is an initial authentication/role-policy proof, not complete authorization coverage. Institution tenant isolation, institution role variants, course ownership, instructor assignment, student resource ownership, revoked memberships, and forbidden-write database/audit invariance remain open work.

