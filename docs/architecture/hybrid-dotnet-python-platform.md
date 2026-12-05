# Hybrid .NET and Python Platform Architecture

## Decision

Academiyat keeps **ASP.NET Core / C# as its authoritative platform backend** and introduces **Python as an independently deployable capability service** for bounded machine-learning and educational-intelligence workloads. Flutter remains the client application technology and PostgreSQL remains the system-of-record database.

This is an additive decision. It does not replace or migrate the existing .NET API.

## Responsibility boundaries

### ASP.NET Core platform API

The .NET API remains responsible for:
- Authentication, session/token lifecycle, authorization and tenant isolation.
- Users, educator profiles, institution memberships and course assignments.
- Course catalogue, curriculum publication, enrollments and learner records.
- Assessments, grading rules, certificates, payments, commissions and audit events.
- Validation of every client request and enforcement of institution/course access.
- Selecting the minimum permitted context to send to an optional intelligence service.

### Python learning-intelligence service

Python is reserved for independently deployable capabilities such as:
- Learning-path and course recommendations based on approved catalogue metadata.
- Learning analytics and aggregate progress insights.
- Retrieval, ranking, semantic search and content classification.
- Teacher-authoring assistance and draft feedback, subject to human approval.
- Future adaptive-learning experiments and model evaluation.

The service currently provides a liveness endpoint and a token-protected, deterministic catalogue-ranking baseline. It does not use a machine-learning model, external AI provider, student-data pipeline, or production learner data.

### Flutter clients

Flutter remains the shared user experience for Android, iOS, web and desktop. Clients must call the .NET API; they must never call the Python service directly or receive its internal credentials.

### PostgreSQL and content storage

PostgreSQL remains the authoritative transactional store. The Python service must not connect directly to the production database or write platform records. The .NET API supplies narrowly scoped, versioned request data and persists any accepted result.

## Service communication

1. A user authenticates with the .NET API.
2. The .NET API checks identity, tenant membership, course enrollment and feature permissions.
3. The .NET API constructs a minimized request containing only the fields required for the specific capability.
4. The API calls Python over a private service network using service-to-service authentication.
5. The API validates the response and applies business rules before returning it or persisting an approved result.

The Python service is not a trust boundary for user authorization. Every operation must be authorized by .NET before invocation. The service must not accept public browser traffic in production.

## Privacy and safety requirements

- Do not send email addresses, phone numbers, legal names, credentials, payment data, private messages or uploaded identity documents to the intelligence service.
- Prefer pseudonymous identifiers and aggregated learning signals; omit identifiers when they are not needed.
- Do not send special-category or sensitive personal data to models.
- Tenant and course scope must be explicit in every request and verified by the .NET API.
- AI output is advisory. It must not autonomously determine grades, pass/fail outcomes, certificates, educator credential verification, admission, discipline, or payment decisions.
- Teacher-facing generated material remains a draft until an authorized human reviews and publishes it.
- Log capability name, tenant scope, model/version and outcome metadata without logging prompts or sensitive learner content by default.
- Add retention limits, rate limits, abuse monitoring, evaluation datasets and a documented rollback switch before enabling real AI features.

## Deployment and resilience

- Run the Python service as a separate container and scale it independently.
- Keep it optional in local development until a real capability is implemented.
- Apply request timeouts, bounded retries, circuit breaking and per-tenant quotas in the .NET caller.
- Core learning, enrollment, assessment and certificate flows must continue working when Python is unavailable.
- Model/provider credentials belong only in a secret manager or deployment environment, never in source control or Flutter configuration.
- Use versioned JSON contracts and contract tests before the first .NET-to-Python integration.

## Rollout sequence

1. Add the isolated service skeleton and health check.
2. Define a versioned contract for one low-risk feature, initially catalogue-based recommendations.
3. Implement a .NET adapter that authorizes, minimizes and forwards requests.
4. Add contract tests, privacy review, rate limits, telemetry and a feature flag.
5. Evaluate recommendations offline against curated test cases before exposing them to students.
6. Release to a small opt-in cohort, measure quality and safety, then expand gradually.

## Current implementation status

- [x] Architecture decision documented.
- [x] Isolated Python service skeleton and liveness endpoint.
- [x] Token-protected internal Python endpoint (deployment secret required).
- [x] .NET service client using a strong internal token.
- [ ] Automated production secret rotation and secret-manager integration.
- [x] Strict, privacy-minimized recommendation request/response contract and deterministic Python ranking endpoint.
- [x] .NET adapter, authenticated public-catalogue endpoint and per-user request limit.
- [x] Disabled-by-default recommendation feature flag.
- [x] Flutter student dashboard for goal-based recommendation requests and results.
- [ ] Tenant-private catalogue authorization.
- [ ] Model/provider integration and offline evaluation.
- [ ] Privacy, safety, load and resilience tests.
- [ ] Production deployment and monitoring.

When enabled, the .NET API calls the protected Python endpoint for published, public and approved catalogue entries only. The route is disabled by default, requires an authenticated user, and applies a per-user request limit. No account identifiers or profile records are sent; only the student's entered learning goal/interests and public course metadata are forwarded. The Flutter form warns users not to include personal details. The Flutter student dashboard presents the returned recommendations; the client never calls Python directly. Tenant-private course recommendations remain pending. If the public catalogue contains no approved published courses, the API returns an empty recommendation list. The unchecked items are not implemented by this foundation change.
