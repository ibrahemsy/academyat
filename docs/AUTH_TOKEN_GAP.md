# Auth token gap (Phase 1 / Phase 2)

**Branch:** `feature/course-checkout-payment-foundation`  
**Source reviewed:** `backend/Academiyat.Api/AuthTokenService.cs`

## What the server does today

- Issues a **JWT access token** via `AuthTokenService.Create(AcademyUser)`.
- Lifetime: **30 minutes** (`expires: DateTime.UtcNow.AddMinutes(30)`).
- Claims: `sub`, email, role, `jti`.
- Also supports **media access tokens** (HMAC, max 24h) separate from login JWT.
- Signing key: `Auth:SigningKey` must be ≥ 32 bytes or API fails at startup.

## What Flutter v2 expects

| Client API | Purpose |
|------------|---------|
| `POST /api/v1/auth/login` | Returns `accessToken` (+ optional `refreshToken`) |
| `POST /api/v1/auth/refresh` | Exchange `refreshToken` for new access token |
| `ensureAccessToken()` | Uses stored access; falls back to refresh |

## Gap

`AuthTokenService` **does not implement refresh-token issuance or rotation**.  
If `Program.cs` does not map `/api/v1/auth/refresh`, the Flutter refresh call will fail and the user must log in again after ~30 minutes.

This is acceptable for early Staging if documented; it is **not** acceptable for a final multi-session product without either:

1. **Refresh tokens** stored server-side (hashed), rotated on use, revoked on logout; or  
2. **Longer-lived access tokens** with short idle timeout (weaker); or  
3. **Silent re-auth** only where credentials are stored (not recommended).

## Recommended Phase 2 work

1. Confirm whether `Program.cs` already maps refresh (search `auth/refresh`).  
2. If missing, add:
   - Table `auth_refresh_tokens` (user_id, token_hash, expires_at, revoked_at).  
   - On login/register: issue access + refresh.  
   - `POST /api/v1/auth/refresh`: validate hash, rotate, return new pair.  
   - Logout: revoke refresh tokens for the session.  
3. Align Flutter field names with the API response (`accessToken`, `refreshToken`).  
4. Integration tests: login → wait/force expiry → refresh → call `/auth/me`.

## Non-claims

- This document does not add the endpoint.  
- Media tokens are not a substitute for login session refresh.
