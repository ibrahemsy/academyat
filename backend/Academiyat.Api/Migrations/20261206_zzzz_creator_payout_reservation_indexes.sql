-- Support the creator payout balance and reservation queries.
-- This migration is intentionally additive and can be applied to existing deployments.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_creator_payout_requests_reservations
    ON creator_payout_requests (creator_profile_id, currency_code, status)
    INCLUDE (amount_minor);

CREATE INDEX IF NOT EXISTS ix_commission_entries_available_balance
    ON marketplace_commission_entries (creator_profile_id, currency_code)
    INCLUDE (creator_amount_minor)
    WHERE status = 'available';

COMMIT;
