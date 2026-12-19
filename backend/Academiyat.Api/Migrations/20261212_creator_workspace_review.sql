-- Auditable creator workspace review decisions.
BEGIN;
ALTER TABLE creator_workspaces
    DROP CONSTRAINT IF EXISTS creator_workspaces_status_check;
ALTER TABLE creator_workspaces
    ADD CONSTRAINT creator_workspaces_status_check
    CHECK (status IN ('draft','pending_review','active','suspended','closed','rejected'));
ALTER TABLE creator_workspaces
    ADD COLUMN IF NOT EXISTS review_notes text,
    ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES academy_users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;
CREATE INDEX IF NOT EXISTS ix_creator_workspaces_pending_review
    ON creator_workspaces(created_at ASC) WHERE status = 'pending_review';
COMMIT;
