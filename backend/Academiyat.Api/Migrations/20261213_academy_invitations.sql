BEGIN;

CREATE TABLE IF NOT EXISTS academy_invitations (
    id uuid PRIMARY KEY,
    academy_id text NOT NULL REFERENCES academies(id) ON DELETE CASCADE,
    email text NOT NULL,
    normalized_email text NOT NULL,
    role text NOT NULL CHECK (role IN ('student','instructor','academy_admin')),
    token_hash char(64) NOT NULL UNIQUE
        CHECK (token_hash ~ '^[A-F0-9]{64}$'),
    invited_by_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','accepted','revoked','expired')),
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    accepted_at timestamptz NULL,
    revoked_at timestamptz NULL,
    CHECK (expires_at > created_at),
    CHECK ((status = 'accepted') = (accepted_at IS NOT NULL)),
    CHECK ((status = 'revoked') = (revoked_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ix_academy_invitations_academy_status_created
    ON academy_invitations(academy_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_academy_invitations_email_status
    ON academy_invitations(normalized_email, status);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_invitations_one_pending_email
    ON academy_invitations(academy_id, normalized_email)
    WHERE status = 'pending';

COMMIT;
