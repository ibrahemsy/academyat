# CI analysis + Flutter v2 API contract

Branch: `feature/course-checkout-payment-foundation`  
Workflow: `.github/workflows/academiyat-ci.yml`

## Latest verification update (2026-12-14)

Latest inspected PR head: `f5e6f47e940a31eb0db54f91b5cc0f1ba8b53334`. The newest pull-request run is #4485 (`49168315985`), and all six jobs (`validate-json`, `build-api`, `analyze-flutter`, `test-learning-ai`, `build-windows`, `build-ios`) are marked failed. Each job response has `steps=null`; no step output, decoded job logs, or artifacts are available. The evidence therefore does not identify a source/build/test failure and does not establish a successful build. This repeats the runner/startup-level failure pattern seen in run #4483. A push-triggered run for the documentation update, #4486 (`49170206115`), also completed with failure; its job details must be inspected before attributing that result to code or runner provisioning.

The current PR head includes creator payout amount validation: positive minor-unit values are limited to the maximum safe JSON/JavaScript integer (`9,007,199,254,740,991`), with boundary tests added. Those tests remain unexecuted because jobs do not expose started steps. A real HTTPS `ACADEMIYAT_API_URL` is still required for release builds. No installable release artifact is currently verified.

## 1. CI jobs and likely failure modes

| Job | What it does | Likely blockers |
|-----|--------------|-----------------|
| `validate-json` | import legacy curriculum, unittest, validate 68 courses / 340 levels, require generated files committed | Content counts mismatch; uncommitted generated JSON |
| `build-api` | .NET 10 build + test with Postgres 16 service | SDK/test failures; connection string; migration order |
| `test-learning-ai` | pytest in `services/learning-ai` | Missing deps or failing tests |
| `analyze-flutter` | verify source, pub get, tests, analyze, **web release**, android debug + release | **`vars.ACADEMIYAT_API_URL` must be HTTPS**; analyze errors; pub issues |
| `build-windows` | Windows release | Same **HTTPS URL** variable; Windows toolchain |
| `build-ios` | iOS release unsigned | Same **HTTPS URL** variable; macOS runner |

### Hard gate (documented in workflow)

Release Web / Android release / Windows / iOS all **exit 1** unless:

```text
Repository Actions variable ACADEMIYAT_API_URL
= real production HTTPS origin (scheme https, non-empty host)
```

Without that variable, **CI cannot go fully green** even if compile succeeds for debug APK.

### Historical failure pattern

The workflow is confirmed **active** in GitHub, but the latest inspected run #4407 (`49136715219`) failed all six jobs before any step: every job returned `steps=null`, with no job logs. The jobs were `test-learning-ai`, `build-windows`, `build-ios`, `build-api`, `validate-json`, and `analyze-flutter`. This is consistent with runner provisioning/account quota/permissions failure, not evidence of an application compile or test failure. Repository code cannot provision GitHub-hosted runners or change the owner's billing/Actions policy. After runner allocation is restored, the **HTTPS variable** and **validate-json counts** remain additional release gates.

### Latest verification (2026-12-13, run #4413 / #4414)

The latest push run for commit `64ba5efb3fd5f7eb0fc28d472ea738375467afd4` is run #4413 (`49137322998`); the pull-request run is #4414 (`49137327610`). Both ended with all six jobs failed before any step was recorded (`steps=null`), and the push run produced no artifacts. Re-running the failed jobs (attempt 2) also ended in failure with no steps or job logs. The available evidence still does not identify an application compile/test failure; runner allocation or repository Actions policy remains the leading operational blocker, but the exact cause is not exposed by these run records.

The workflow file itself is present and configured for pull requests, pushes to feature branches, and manual dispatch. It declares Ubuntu, Windows, and macOS hosted runners. No repository code change can repair an account-level hosted-runner entitlement or Actions policy. Once jobs actually start, collect their first failing step and logs before changing application code.

### Operator actions required (outside code)

1. Confirm Actions is enabled for the private repo and workflows can start.  
2. Set `ACADEMIYAT_API_URL` (HTTPS) under repo **Settings → Secrets and variables → Actions → Variables**.  
3. Re-run workflow on latest tip; capture first failed step log per job.  
4. Do not treat debug Android APK alone as “release ready”.

---

## 2. Flutter v2 → API contract matrix

Status key: **Bound** (client calls path) · **Optional** (404-tolerant) · **Missing server** · **External**

| Client surface | Method / path | Status |
|----------------|---------------|--------|
| Login | `POST /api/v1/auth/login` | Bound |
| Register | `POST /api/v1/auth/register` | Bound |
| Me / profile | `GET /api/v1/auth/me` | Bound |
| Change password | `POST /api/v1/auth/change-password` | Bound |
| Refresh token | `POST /api/v1/auth/refresh` | Implemented server + Flutter; PostgreSQL rotation pending CI verification |
| Logout | `POST /api/v1/auth/logout` | Server family revocation + Flutter local sign-out |
| Catalogue | `GET /api/v1/catalog/courses` | Bound + offline cache |
| Course detail | catalog / course documents | Bound |
| Levels list/detail | catalog + learning enrollment paths | Bound |
| Media stream | `GET /api/v1/media/{id}/stream-url` | Bound client |
| Free enroll | `POST /api/v1/learning/enrollments` | Bound (server must deny unpaid) |
| Manual checkout | `POST /api/v1/learning/checkout/manual` | Bound (#272) |
| Order status | `GET /api/v1/learning/orders/{id}` | Bound |
| My orders list | `GET /api/v1/learning/orders` | Bound client; confirm list endpoint |
| Progress | `POST .../enrollments/{id}/progress` | Bound |
| Certificates | `GET /api/v1/learning/certificates` | Bound |
| Assessments | assessment routes used by AssessmentPage | Bound |
| Memberships (me) | `GET /api/v1/me/memberships` | Bound |
| Academy orders queue | `GET /api/v1/admin/academies/{id}/orders` | Bound |
| Manual review | `POST .../orders/{id}/manual-review` | Bound |
| Members list/add | `.../members` or `.../memberships` | Bound with fallback paths |
| Create academy | `POST /api/v1/admin/academies` | Bound |
| Create course | `POST .../academies/{id}/courses` | Bound (free/paid pricing) |
| Create/update level | admin/educator level routes | Bound |
| Instructor courses | `GET /api/v1/instructor/courses` | Bound |
| Instructor enrollments | instructor/admin enrollments | Bound |
| Creator workspace | `GET /api/v1/creator/workspace` | Optional |
| Creator commissions/payouts | `GET /api/v1/creator/commissions`, `/payouts` | Optional / Missing server |
| Live sessions list | learning/admin live-sessions | Bound list; **create Meet = Missing** |
| Course review queue | admin course-review-queue | On PR #276; not all clients |

---

## 3. Next engineering sequence

1. Operator: enable Actions + set `ACADEMIYAT_API_URL`.  
2. Fix first real step failure after runs produce logs.  
3. Run PostgreSQL integration tests for refresh-session migration, rotation, replay revocation, and logout.  
4. Confirm `GET /learning/orders` contract and run E2E Staging: register → refresh → logout → free course → paid manual → admin approve → learn → certificate.  
5. Only then electronic payments / Meet create / deep offline.

---

## 4. Non-claims

- This file does not prove CI is green.  
- Refresh/logout implementation and PostgreSQL integration coverage (single-use rotation, replay-family revocation, logout revocation, inactive-account rejection, and migration discovery) are committed; CI/staging verification is pending. Refresh rotation locks both the refresh-session row and its account row while checking active status, preventing concurrent account deactivation from racing the credential rotation. Flutter logout waits for an in-flight refresh and blocks new rotations during sign-out.
- Bound ≠ production-tested.  
- No secrets or real API hosts are stored here.


## Flutter order-service automated tests

- `OrdersService` now accepts an optional injected `http.Client`; production defaults continue to use the package-level HTTP helpers, while tests can provide deterministic mock responses without changing app networking behavior.
- Added Flutter tests for learner multi-page history, offset progression, malformed rows, empty pages that claim continuation, missing continuation flags, academy-admin multi-page history and pending-review filter preservation.
- Tests are committed but not executed because the available workspace has no Flutter/Dart SDK and GitHub Actions jobs are failing before their first recorded step.

## Order-service HTTP adapter regression fix

- The optional test HTTP client is now used only when supplied; production calls fall back to the standard `http.get` / `http.post` functions.
- All order read paths (learner history, individual learner order, academy pending-review queue) and manual-review writes route through the same adapter. This fixes a null-client runtime failure introduced during testability refactoring.
- Added tests for individual order retrieval and academy manual-review submission, including URL, authorization header and decision payload assertions.
- Eight order-service tests are committed; they have not yet been executed because CI currently fails before job steps and no local Flutter SDK is available.

## Strict Flutter order-page response validation

- Learner and academy-admin order history now reject malformed page payloads instead of silently dropping non-object rows or treating a missing `orders` array as an empty history.
- Both paged readers reject a response that claims more pages while returning no rows; the learner map response and academy-admin response must include a boolean `hasMore`.
- This prevents malformed server responses from being presented as complete order history. Flutter tests/build remain pending CI execution.

## Order-list pagination validation alignment

- Learner and academy-admin order-list endpoints now share `CourseOrderListPaginationPolicy`.
- Both endpoints reject limits outside 1–100 and offsets outside 0–1,000,000 with HTTP 400 and `invalid_order_pagination`; they no longer silently clamp invalid learner requests.
- The existing policy unit tests cover default values, maximum accepted values, and invalid boundaries. The learner API change is committed, but runtime/API tests remain pending CI.

## Latest migration-runner hardening

- SQL migration catalog now rejects any SQL appended after the final `COMMIT;` while still allowing leading line/block comments; a regression test covers the comment-prefixed migration format used by this repository.
