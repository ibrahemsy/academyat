# Platform and multi-institution architecture

## Product decision
Academiyat is one product delivered through:
- Android phones and tablets
- iPhone and iPad (iOS)
- Responsive web application, with optional PWA installation
- Windows desktop
- macOS desktop
- Linux desktop

The product should share domain logic, design tokens, localization, validation, and learning workflows. Platform-specific integrations (camera, notifications, file access, secure storage, app lifecycle, and distribution) must use platform-aware adapters.

## Target application structure
Use Flutter as the shared application framework, subject to confirming the current toolchain and migrating the existing HTML functionality incrementally.

```text
apps/
  academy_app/
    lib/
      app/
      core/
      features/
      platform/
    android/
    ios/
    web/
    windows/
    macos/
    linux/
packages/
  design_system/
  learning_domain/
  identity_client/
  tenant_client/
  media_client/
  assessment_engine/
backend/
  control_plane/
  tenant_gateway/
database/
  control_plane/
  tenant_template/
docs/
```

This is the target structure, not a claim that these folders already exist.

## Multi-institution tenancy: strict database separation
Each institution owns a separate database project or separately managed PostgreSQL database. The platform control plane stores only the minimum information required to operate the SaaS platform, such as:
- institution identifier and status
- institution display name, region, and subscription plan
- database connection reference (a secret-manager reference, never a raw secret)
- enabled product features and limits
- tenant provisioning and migration state

Institution-specific records remain in that institution's database: students, teachers, memberships, courses, lessons, exams, results, certificates, attendance, institution settings, and private media metadata.

## Identity and authorization
A single user identity may belong to multiple institutions, but membership and roles are scoped to each institution.

Recommended logical model:
- Central identity provider authenticates the user.
- Control-plane membership records map the authenticated subject to institution IDs and institution-scoped roles.
- A trusted backend tenant gateway validates the user's access token, checks active membership and permissions, resolves the tenant database, and performs tenant-scoped operations.
- Database credentials and privileged keys are held only by the trusted backend/secret manager.
- The client never chooses a database URL or privileged credential from untrusted user input.
- Every request is authorized against the selected institution and operation; changing a tenant ID in a URL or request body must not grant access.

A central Supabase Auth project plus institution-specific Supabase/Postgres projects is a possible implementation, but token trust and database access must be designed and tested explicitly. Do not assume that a token issued by one Supabase project is automatically accepted by another. Prefer a backend gateway or a supported third-party JWT trust configuration, and document key rotation and revocation.

## Tenant lifecycle
1. Institution submits an application.
2. Platform administrator approves or rejects it.
3. Provisioning workflow creates a database from a versioned schema template, or securely connects an institution-owned database.
4. Migrations are applied and verified.
5. Institution administrator is invited and assigned institution-scoped admin role.
6. Backups, restore drills, health checks, and quota monitoring are enabled.
7. Suspension blocks new sessions and access without deleting institution data.
8. Export and offboarding provide a documented, verifiable data export and deletion/retention process.

Provisioning must be idempotent and auditable. Never provision a tenant by copying production credentials or by exposing service-role keys to a client.

## Shared content versus private institution data
The platform may maintain a separately governed shared catalog of reusable courses, translations, vocabulary concepts, and licensed media metadata. An institution may adopt or customize shared material into its own catalog. Student records, grades, progress, payments, and institution-owned content remain tenant-private unless explicitly shared under a documented agreement and permission.

## Cross-device behavior
- One account can sign in on supported platforms.
- Progress synchronizes through the authenticated backend.
- Offline learning uses an encrypted local cache with explicit expiry and conflict-resolution rules.
- Sensitive tokens are stored in platform secure storage, not plain preferences.
- Downloads and media cache are tenant-scoped and cleared on sign-out or tenant access revocation.
- Responsive web layout and desktop navigation must be tested independently from mobile layouts.

## Quality gates before release
- Flutter analyze and automated unit/widget tests.
- Build checks for Android, iOS (macOS runner), web, Windows, macOS, and Linux.
- Authentication, email verification, password reset, and session revocation tests.
- Cross-tenant negative tests proving that a user in Institution A cannot read or mutate Institution B data.
- Backup/restore and tenant export verification.
- Accessibility, RTL/LTR, localization, and responsive layout checks.
- No secret keys in source, artifacts, logs, or client configuration.

## Rollout principle
Migrate the existing HTML learning and administration workflows incrementally. Keep the current production experience available until the equivalent Flutter workflow passes acceptance tests. Do not delete Firebase configuration or existing pages as a shortcut; remove legacy components only after their replacements are deployed and verified.
