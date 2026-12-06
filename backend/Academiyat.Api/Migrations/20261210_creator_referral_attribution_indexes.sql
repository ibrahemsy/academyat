-- Indexes for creator-owned referral code management and attribution reporting.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_creator_referral_codes_creator_created
    ON creator_referral_codes(creator_profile_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_creator_referral_attributions_code_attributed
    ON creator_referral_attributions(referral_code_id, attributed_at DESC);

COMMIT;
