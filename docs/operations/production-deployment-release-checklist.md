# Academiyat production deployment and release checklist

This document is the operational gate for deploying the current API and Flutter clients. It describes the implemented deployment contract; it does not claim that a production host, payment provider, signing identity, or release artifact is already configured.

## 1. Current release scope

The current checkout implementation supports only:
- Explicitly free courses through the free enrollment path.
- Manual in-person and Sham Cash checkout requests, which remain pending until an authorized academy administrator reviews them.
- Course access only after the manual review transaction records a successful approval and creates/links the enrollment.

Do not enable paid-course launch with this implementation as if it were an online payment gateway. Hosted payment capture/webhooks, wallet ledger/debit, refunds/chargebacks, financial reconciliation, creator commissions and payouts are not implemented. A submitted Sham Cash reference is evidence for human review, not proof of settlement.

## 2. API configuration

Configure the following values through the hosting platform's secret/environment configuration. Do not commit production values to appsettings files.

| Environment variable | Required | Purpose |
|---|---:|---|
| `ConnectionStrings__Academiyat` | Yes | PostgreSQL connection string. The API also accepts `Database__ConnectionString` as a fallback. |
| `Auth__SigningKey` | Yes | Random secret whose UTF-8 representation is at least 32 bytes. Keep stable across API instances; rotate only with a planned session invalidation. |
| `Auth__Issuer` | Recommended | JWT issuer; defaults to `academiyat`. |
| `Auth__Audience` | Recommended | JWT audience; defaults to `academiyat-clients`. |
| `Cors__AllowedOrigins__0`, `Cors__AllowedOrigins__1`, ... | Yes for browser clients | Exact trusted HTTPS origins for deployed web clients. Production does not allow arbitrary origins. |
| `Payments__AllowedCurrencies__0`, `Payments__AllowedCurrencies__1`, ... | Yes before paid checkout | Explicit allowlist of uppercase ISO 4217 currency codes supported by the academy's finance operations and the enabled manual collection methods (for example `USD`, `EUR`). Paid checkout returns HTTP 503 until at least one currency is configured; a course currency outside the allowlist is rejected. This configuration is not a substitute for provider-specific currency and minor-unit validation when an online provider is added. |
| `Media__Root` | Recommended | Persistent private-media directory, outside the web root and shared by API instances that serve the same assets. Defaults to `private-media` under the API content root. |
| `BootstrapAdmin__Email` | First provisioning only | Email for the initial global super administrator. |
| `BootstrapAdmin__Password` | First provisioning only | Initial password (12–256 characters). It creates the account only if that normalized email does not already exist. |

The API applies its SQL migrations during startup after connecting to PostgreSQL. Back up the database before deployment, use a database role with the required schema/migration privileges, and verify the migration log and readiness endpoint after startup. Do not run multiple incompatible application versions against the same schema during a rolling deployment unless the migrations have been reviewed for that deployment order.

The readiness endpoint is `GET /api/v1/health/ready`; the liveness endpoint is `GET /health/live`. A live process is not proof that PostgreSQL is reachable. Configure the hosting platform's readiness probe against the readiness endpoint.

## 3. Media storage

Course videos and PDFs are stored as private files; PostgreSQL stores metadata and opaque storage keys. Configure `Media__Root` to a durable private volume:
- The directory must not be inside the public web root.
- Preserve the same volume across restarts and deployments.
- If multiple API replicas serve media, they must share the same durable storage or a separately implemented compatible storage service; per-container ephemeral disks are not sufficient.
- Restrict filesystem permissions to the API service identity and back up media alongside the database.
- Keep the reverse proxy upload limit compatible with the API limit. The API allows up to 50 MiB for PDFs and 2 GiB for video files, subject to the request-level multipart limit.

The application issues short-lived signed media access tokens and streams media through authenticated API routes. Do not expose the private-media directory through static-file hosting or a public CDN origin.

## 4. Flutter release configuration

All release clients require the real HTTPS API origin at build time:

```sh
flutter build web --release --dart-define=ACADEMIYAT_API_URL=https://api.example.invalid
flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://api.example.invalid
flutter build windows --release --dart-define=ACADEMIYAT_API_URL=https://api.example.invalid
flutter build ios --release --no-codesign --dart-define=ACADEMIYAT_API_URL=https://api.example.invalid
```

Replace the example origin with the deployed API origin. The repository Actions variable `ACADEMIYAT_API_URL` must also be set to that HTTPS origin for the release workflow jobs. Never use localhost, emulator host aliases, or an HTTP endpoint in a production release build.

The current CI workflow produces an unsigned iOS app bundle and an unsigned Android release APK. Store distribution still requires the organization's Android signing configuration and Apple signing/provisioning configuration. A successful unsigned build is not a store-ready signed release.

## 5. Database and application security checks

Before public exposure:
1. Use PostgreSQL with encrypted transport where supported by the host.
2. Store secrets in a secret manager; never place signing keys, database passwords, or payment credentials in source control or Flutter assets.
3. Set exact production CORS origins and terminate TLS at a trusted ingress/reverse proxy.
4. Restrict database network access to the API and controlled administrative paths.
5. Confirm the bootstrap super administrator exists, then remove bootstrap credentials from the runtime environment.
6. Verify that academy membership and course instructor assignments are correct; test each role with separate accounts.
7. Confirm private media is inaccessible without a valid access token and that backups can be restored.
8. Test registration approval/invite-only policies and account lockout behavior in a staging environment.
9. Review audit-event retention, log redaction, database backup retention, monitoring, and incident response procedures.

## 6. Required release evidence

A release candidate is not complete until all of the following are attached to the same commit:
- .NET 10 API build and test results.
- PostgreSQL migration/integration test results against a clean database and an upgrade database.
- Flutter dependency resolution, unit tests, static analysis, and Web/Android/Windows/iOS build results.
- A staging smoke test covering registration/login, academy membership, catalog visibility, free enrollment, paid checkout pending state, unauthorized access denial, manual approval/rejection, lesson progress, assessments, certificates, and private media playback/download.
- Artifact checksums and a versioned release note.
- Android and iOS signing/distribution validation for the actual target stores.

Do not treat a GitHub Actions run as successful when jobs fail before their first step or provide no logs. Diagnose runner/service availability separately from code failures; do not mark tests as passed without step output.

## 7. Known blockers in the current implementation

- No hosted payment provider or verified webhook.
- No wallet ledger/debit, refunds, chargebacks, reconciliation, commission settlement, or creator payouts.
- Paid checkout now fails closed unless `Payments__AllowedCurrencies__*` is configured, and rejects course currencies outside that explicit deployment allowlist. Operators must populate it only with verified ISO 4217 codes supported by their finance operations. Provider-specific currency/minor-unit validation remains required before online payment capture.
- Manual payment approval is an academy-admin workflow, not a finance-grade reconciliation process.
- The repository CI release jobs require `ACADEMIYAT_API_URL` to be configured.
- The current CI failures observed on this branch ended before any job step and returned no logs; no successful build or test result is claimed by this document.
