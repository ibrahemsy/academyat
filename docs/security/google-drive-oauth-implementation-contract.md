# Google Drive connection foundation

## Scope of this change

The database now has a metadata record for one Google Drive connection per creator workspace. It records the Google account subject, the exact granted scopes, connection lifecycle, token expiry, sync status and an opaque reference to a credential held outside PostgreSQL.

This is **not** a completed Google OAuth integration. No OAuth callback, token exchange, refresh, Drive Picker, file import, or learner delivery endpoint is enabled by this migration.

## Credential boundary

- Never add `access_token`, `refresh_token`, client secrets, authorization codes, or PKCE verifiers to PostgreSQL rows, application logs, analytics, Git, or Flutter secure storage.
- `credential_secret_reference` must be an opaque identifier resolved only by a server-side managed secret store / KMS-backed credential service.
- Do not deploy an OAuth callback until a managed secret store is configured, access is restricted to the API workload identity, key rotation and audit are enabled, and backup/restore behavior is documented.
- If the deployment has no supported secret manager, Drive connection must remain unavailable. Do not substitute plaintext database storage or a hard-coded encryption key.
- Request the narrowest Google Drive scope that supports the selected-file workflow. Do not request full-drive access by default.
- Persist only scopes actually granted and verify them on every operation.
- Disconnect must revoke the Google grant where supported, mark the connection revoked, clear the secret-store value, and stop background sync.
- A creator must explicitly select each file to attach. Never crawl or import an entire Drive automatically.
- Learners must receive Academiyat-authorized short-lived media URLs, never Google OAuth tokens or unrestricted Drive links.

## Lifecycle

`pending -> connected -> reauthorization_required -> connected`

A creator-initiated disconnect transitions to `revoked`. Transient provider or sync failures may be represented by `error` with a bounded, non-sensitive error code. A revoked connection must not be silently reactivated; require a fresh authorization grant.

## Required implementation before enabling the feature

1. Configure a managed secret store and workload identity in each deployment environment.
2. Register the Google OAuth client, exact redirect URIs, consent screen, and least-privilege scopes.
3. Implement state + PKCE validation, one-time authorization-code exchange, and callback replay protection.
4. Store refresh credentials only through the secret-store adapter; persist only its opaque reference.
5. Implement token refresh with concurrency control and secret rotation.
6. Add Drive Picker / explicit file selection, MIME/size/quota checks, malware scanning, and private object-storage import.
7. Add creator ownership checks, audit events, disconnect/revoke, deletion/move detection, retry policy, and integration tests.
8. Complete Google policy/verification requirements before public rollout.

## Migration behavior

The migration is additive and does not alter existing creator profiles, playlists, courses, or media. The unique indexes prevent duplicate Google Drive connections per workspace and duplicate use of one Google identity across creator workspaces.
