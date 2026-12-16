BEGIN;

-- Institution invitations have a fixed 30-day lifetime. Existing pending
-- invitations receive an expiry based on their original creation timestamp.
ALTER TABLE public.institution_memberships
    ADD COLUMN IF NOT EXISTS invitation_expires_at timestamptz NULL;

UPDATE public.institution_memberships
SET invitation_expires_at = created_at + interval '30 days'
WHERE status = 'pending' AND invitation_expires_at IS NULL;

ALTER TABLE public.institution_memberships
    DROP CONSTRAINT IF EXISTS institution_memberships_status_check;

ALTER TABLE public.institution_memberships
    ADD CONSTRAINT ck_institution_memberships_status
    CHECK (status IN ('pending', 'active', 'suspended', 'revoked', 'expired'));

ALTER TABLE public.institution_memberships
    ADD CONSTRAINT ck_institution_membership_pending_expiry
    CHECK (status <> 'pending' OR invitation_expires_at IS NOT NULL);

CREATE INDEX IF NOT EXISTS ix_institution_memberships_pending_expiry
    ON public.institution_memberships(invitation_expires_at, institution_id, user_id)
    WHERE status = 'pending';

COMMIT;
