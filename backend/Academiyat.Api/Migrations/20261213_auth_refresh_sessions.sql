BEGIN;

CREATE TABLE IF NOT EXISTS auth_refresh_sessions (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
    family_id uuid NOT NULL,
    token_hash char(64) NOT NULL UNIQUE
        CHECK (token_hash ~ '^[A-F0-9]{64}$'),
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    used_at timestamptz NULL,
    revoked_at timestamptz NULL,
    replaced_by_hash char(64) NULL
        CHECK (replaced_by_hash IS NULL OR replaced_by_hash ~ '^[A-F0-9]{64}$')
);

CREATE INDEX IF NOT EXISTS ix_auth_refresh_sessions_user
    ON auth_refresh_sessions(user_id, expires_at DESC);
CREATE INDEX IF NOT EXISTS ix_auth_refresh_sessions_family
    ON auth_refresh_sessions(family_id);

COMMIT;
