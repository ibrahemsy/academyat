CREATE TABLE IF NOT EXISTS educator_evidence_assets (
    id uuid PRIMARY KEY,
    uploaded_by uuid NOT NULL REFERENCES educator_profiles(user_id) ON DELETE CASCADE,
    storage_key text NOT NULL UNIQUE,
    content_type text NOT NULL CHECK (content_type = 'application/pdf'),
    size_bytes bigint NOT NULL CHECK (size_bytes > 0 AND size_bytes <= 52428800),
    sha256 text NOT NULL CHECK (sha256 ~ '^[a-fA-F0-9]{64}$'),
    status text NOT NULL CHECK (status IN ('ready', 'revoked')),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT educator_evidence_storage_key_format
        CHECK (storage_key ~ '^educator-[a-fA-F0-9-]{36}/[a-fA-F0-9]{32}[.]pdf$')
);

CREATE INDEX IF NOT EXISTS ix_educator_evidence_owner_status
    ON educator_evidence_assets(uploaded_by, status);

-- Credentials can only point to a ready evidence asset owned by the same educator.
CREATE OR REPLACE FUNCTION enforce_educator_credential_evidence_owner()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.evidence_storage_key IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM educator_evidence_assets e
        WHERE e.storage_key = NEW.evidence_storage_key
          AND e.uploaded_by = NEW.user_id
          AND e.status = 'ready'
    ) THEN
        RAISE EXCEPTION 'educator credential evidence must be owned and ready'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS educator_credential_evidence_owner_guard ON educator_credentials;
CREATE TRIGGER educator_credential_evidence_owner_guard
BEFORE INSERT OR UPDATE OF evidence_storage_key, user_id ON educator_credentials
FOR EACH ROW EXECUTE FUNCTION enforce_educator_credential_evidence_owner();
