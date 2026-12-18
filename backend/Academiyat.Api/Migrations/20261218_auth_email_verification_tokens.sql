BEGIN;

CREATE TABLE IF NOT EXISTS public.auth_email_verification_tokens (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE CASCADE,
    token_hash char(64) NOT NULL UNIQUE CHECK (token_hash ~ '^[A-F0-9]{64}$'),
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    used_at timestamptz NULL,
    revoked_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_auth_email_verification_tokens_user
    ON public.auth_email_verification_tokens(user_id, created_at DESC);

-- Existing sessions for unverified accounts must not outlive the new policy.
UPDATE public.auth_refresh_sessions sessions
SET revoked_at = COALESCE(sessions.revoked_at, now())
FROM public.academy_users users
WHERE sessions.user_id = users.id
  AND users.email_confirmed = false
  AND sessions.revoked_at IS NULL;

COMMIT;