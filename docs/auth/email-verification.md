# Email verification

## Delivery configuration

Configure these values only in the deployment environment:

- `Email__ResendApiKey`
- `Email__From`
- `Email__VerificationUrl`

`Email__VerificationUrl` must be an absolute HTTPS URL (HTTP is allowed only for loopback development). For the Flutter web client, it should point to the MY ACADEMY app entry URL; the sender appends the `emailVerificationToken` query parameter. No API key or sender secret is stored in the repository.

## Account lifecycle

- Public registration creates the account and its requested academy membership, but does not issue access or refresh tokens while the email is unconfirmed.
- The API sends a one-time verification link valid for 24 hours. The raw token is never stored; only its SHA-256 hash is persisted.
- Resending a link revokes previous unused verification tokens.
- The confirmation endpoint marks the account email as confirmed and consumes the token in one database transaction.
- Login is denied until email confirmation. Refresh attempts for unconfirmed accounts are revoked and denied.
- Existing refresh sessions belonging to unconfirmed users are revoked by the migration that introduces this policy. Existing access tokens expire within their normal short lifetime.
- Admin-created unconfirmed accounts can use the same resend-verification endpoint.
- Request responses do not reveal whether an email address belongs to an account.

## API

- `POST /api/v1/auth/email-verification/request` with `{ "email": "..." }`: generic accepted response; sends a new link only for an active, unconfirmed account.
- `POST /api/v1/auth/email-verification/confirm` with `{ "token": "..." }`: confirms the account if the token is valid, unused, and unexpired.
- Public registration returns HTTP 202 with `emailVerificationRequired: true` when confirmation is required. The client must not treat this as an authenticated session.
- Login returns HTTP 403 with code `email_verification_required` for a valid password on an unconfirmed account.

## Security and validation

- Auth endpoints share the auth rate limiter.
- Tokens are random, hashed at rest, single-use, expire after 24 hours, and are revoked when a newer link is requested.
- If delivery fails, the just-created token is revoked.
- Email delivery uses Resend; confirmation itself does not automatically sign the user in. The user must log in after confirming.
- PostgreSQL integration and Flutter widget tests cover token rotation, single-use confirmation, provider configuration, resend UI, confirmation deep links, and expired-link recovery.

**Validation status:** implementation and tests are on the branch but have not been executed. Resend credentials and the HTTPS verification URL must be configured before this workflow is operational.
