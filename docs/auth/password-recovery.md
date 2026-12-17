# MY ACADEMY password recovery

The password-recovery flow uses the API and PostgreSQL; the Flutter client never creates or validates reset credentials locally.

## Deployment configuration

Configure these values in the API deployment environment. Do not commit the API key to source control.

| Environment variable | Purpose |
|---|---|
| `Email__ResendApiKey` | Resend API key |
| `Email__From` | Verified sender identity, for example `MY ACADEMY <no-reply@example.com>` |
| `Email__PasswordResetUrl` | HTTPS URL of the Flutter web app, for example `https://academy.example.com/` |

The API sends through `https://api.resend.com/emails`. The reset URL receives a `token` query parameter. The Flutter entry point detects that parameter and opens the reset-confirmation screen.

For local development only, an HTTP loopback URL such as `http://localhost:5000/` is accepted. Non-loopback reset URLs must use HTTPS.

If any required setting is missing, the request endpoint returns `503 password_reset_delivery_unavailable`; it does not create an inaccessible reset token.

## Security properties

- Reset tokens contain 512 bits of cryptographic randomness.
- Only the SHA-256 digest is persisted in `auth_password_reset_tokens`.
- Tokens expire after 30 minutes and can be consumed once.
- A new request revokes earlier unused reset tokens for the same account.
- The request endpoint returns the same accepted response for known and unknown email addresses.
- A password reset enforces the same 12–256 character policy as account registration and password changes.
- Successful reset clears failed-login lockout state and revokes all refresh sessions for the account.
- Failed email delivery revokes the newly created token.
- Reset endpoints are covered by the existing authentication rate limit and responses are marked no-store by the auth response middleware.

## API

- `POST /api/v1/auth/password-reset/request` with `{ "email": "..." }`
- `POST /api/v1/auth/password-reset/confirm` with `{ "token": "...", "newPassword": "..." }`

## Acceptance checks

1. Configure a verified Resend sender and HTTPS web URL in a non-production test environment.
2. Request a reset for an active account and confirm the email contains a link.
3. Open the link and confirm the Flutter app displays the new-password form.
4. Set a password of at least 12 characters and sign in with it.
5. Re-submit the same token and verify it is rejected.
6. Verify the previous refresh token can no longer refresh the session.
7. Request a reset for an unknown address and verify the public response is indistinguishable from the known-account response.
8. Verify expired, revoked, malformed, and reused tokens are rejected.
