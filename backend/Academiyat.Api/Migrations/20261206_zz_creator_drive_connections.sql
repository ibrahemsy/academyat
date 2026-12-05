-- Harden the existing creator Drive connection metadata.
-- OAuth credentials remain in the external secret store referenced by token_secret_reference.
BEGIN;

ALTER TABLE creator_drive_connections
    ADD COLUMN IF NOT EXISTS access_token_expires_at timestamptz NULL,
    ADD COLUMN IF NOT EXISTS last_sync_at timestamptz NULL,
    ADD COLUMN IF NOT EXISTS last_error_code text NULL,
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

-- Keep the secret reference opaque and non-empty; never persist OAuth tokens here.
ALTER TABLE creator_drive_connections
    ADD CONSTRAINT ck_creator_drive_secret_reference_nonempty
    CHECK (length(trim(token_secret_reference)) > 0);

CREATE INDEX IF NOT EXISTS ix_creator_drive_status_expiry
    ON creator_drive_connections(status, access_token_expires_at);

CREATE INDEX IF NOT EXISTS ix_creator_drive_sync
    ON creator_drive_connections(last_sync_at)
    WHERE status = 'active';

COMMIT;
