-- Allow an educator to withdraw only their own pending affiliation request.
BEGIN;

ALTER TABLE educator_affiliations
    DROP CONSTRAINT IF EXISTS educator_affiliations_status_check;

ALTER TABLE educator_affiliations
    ADD CONSTRAINT educator_affiliations_status_check
    CHECK (status IN ('pending','active','suspended','ended','rejected','withdrawn'));

CREATE INDEX IF NOT EXISTS ix_educator_affiliations_withdrawn
    ON educator_affiliations(user_id, created_at DESC)
    WHERE status = 'withdrawn';

COMMIT;
