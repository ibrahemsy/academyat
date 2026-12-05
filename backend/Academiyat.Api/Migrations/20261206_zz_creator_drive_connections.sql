-- Google Drive connection metadata only. OAuth credentials must live in a managed secret store.
-- This migration intentionally contains no access_token or refresh_token columns.
CREATE TABLE IF NOT EXISTS creator_external_storage_connections (
    id uuid PRIMARY KEY,
    creator_workspace_id uuid NOT NULL REFERENCES creator_workspaces(id) ON DELETE CASCADE,
    provider text NOT NULL CHECK (provider IN ('google_drive')),
    provider_subject text NOT NULL,
    granted_scopes text[] NOT NULL DEFAULT ARRAY[]::text[],
    credential_secret_reference text NOT NULL,
    access_token_expires_at timestamptz NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'connected', 'revoked', 'reauthorization_required', 'error')),
    connected_at timestamptz NULL,
    revoked_at timestamptz NULL,
    last_sync_at timestamptz NULL,
    last_error_code text NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_creator_storage_secret_reference_nonempty
        CHECK (length(trim(credential_secret_reference)) > 0),
    CONSTRAINT ck_creator_storage_revocation_state
        CHECK ((status = 'revoked' AND revoked_at IS NOT NULL)
            OR (status <> 'revoked' AND revoked_at IS NULL))
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_creator_storage_provider_subject
    ON creator_external_storage_connections(provider, provider_subject);

CREATE UNIQUE INDEX IF NOT EXISTS ux_creator_storage_workspace_provider
    ON creator_external_storage_connections(creator_workspace_id, provider);

CREATE INDEX IF NOT EXISTS ix_creator_storage_status_expiry
    ON creator_external_storage_connections(status, access_token_expires_at);
