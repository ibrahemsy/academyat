BEGIN;

CREATE TABLE IF NOT EXISTS public.auth_password_reset_tokens (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE CASCADE,
    token_hash char(64) NOT NULL UNIQUE
        CHECK (token_hash ~ '^[A-F0-9]{64}$'),
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    used_at timestamptz NULL,
    revoked_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_auth_password_reset_tokens_user
    ON public.auth_password_reset_tokens(user_id, created_at DESC);

COMMIT;
