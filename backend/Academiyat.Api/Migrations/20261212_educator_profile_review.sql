-- Add an auditable review lifecycle for educator public profiles.
BEGIN;
ALTER TABLE educator_profiles
    DROP CONSTRAINT IF EXISTS educator_profiles_status_check;
ALTER TABLE educator_profiles
    ADD CONSTRAINT educator_profiles_status_check
    CHECK (status IN ('draft','submitted','published','suspended','rejected'));
ALTER TABLE educator_profiles
    ADD COLUMN IF NOT EXISTS review_notes text,
    ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES academy_users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;
CREATE INDEX IF NOT EXISTS ix_educator_profiles_pending_review
    ON educator_profiles(updated_at ASC) WHERE status = 'submitted';
COMMIT;
