# Google Drive connection implementation boundary

## Existing schema and this migration

The creator marketplace migration already creates `creator_drive_connections` and `creator_drive_folders`. This change extends that existing model with access-token expiry metadata, sync/error timestamps and indexes. It does not create a parallel Drive-connection table.

The existing `token_secret_reference` column is an opaque reference to a credential held outside PostgreSQL. The database must never contain OAuth access tokens, refresh tokens, client secrets, authorization codes, or PKCE verifiers.

This is **not** a completed Google OAuth integration. No OAuth callback, token exchange, refresh, Drive Picker, file import, or learner delivery endpoint is enabled by this migration.

## Credential boundary

- Never add OAuth tokens, client secrets, authorization codes, or PKCE verifiers to PostgreSQL rows, application logs, analytics, Git, or Flutter preferences.
- `token_secret_reference` must be resolved only by a server-side managed secret store / KMS-backed credential service.
- Do not deploy an OAuth callback until a managed secret store is configured, access is restricted to the API workload identity, key rotation and audit are enabled, and backup/restore behavior is documented.
- If the deployment has no supported secret manager, Drive connection must remain unavailable. Do not substitute plaintext database storage or a hard-coded encryption key.
- Request the narrowest Google Drive scope that supports selected-file workflow. Do not request full-drive access by default.
- Persist only scopes actually granted and verify them on every operation.
- Disconnect must revoke the Google grant where supported, mark the connection disconnected/revoked, clear the secret-store value, and stop background sync.
- A creator must explicitly select each file to attach. Never crawl or import an entire Drive automatically.
- Learners must receive Academiyat-authorized short-lived media URLs, never Google OAuth tokens or unrestricted Drive links.

## Required implementation before enabling the feature

1. Configure a managed secret store and workload identity in each deployment environment.
2. Register the Google OAuth client, exact redirect URIs, consent screen, and least-privilege scopes.
3. Implement state + PKCE validation, one-time authorization-code exchange, and callback replay protection.
4. Store refresh credentials only through the secret-store adapter; persist only its opaque reference.
5. Implement token refresh with concurrency control and secret rotation.
6. Implement Drive Picker / explicit file selection, MIME/size/quota checks, malware scanning, and private object-storage import.
7. Add creator ownership checks, audit events, disconnect/revoke, deletion/move detection, retry policy, and integration tests.
8. Complete Google policy/verification requirements before public rollout.

## Lifecycle

A connection may be active, require reauthorization, or be disconnected. Expired credentials must not be treated as connected. A disconnected connection must not be silently reactivated; require a fresh authorization grant.
