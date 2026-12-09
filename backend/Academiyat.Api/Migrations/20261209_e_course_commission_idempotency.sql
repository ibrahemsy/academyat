-- One immutable commission split per captured transaction.
-- This protects the ledger from duplicate payment-review retries and future webhook replays.
BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS ux_marketplace_commission_entries_transaction
    ON marketplace_commission_entries(transaction_id);

CREATE INDEX IF NOT EXISTS ix_marketplace_commission_entries_currency_status
    ON marketplace_commission_entries(currency_code, status, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_creator_payout_requests_creator_status
    ON creator_payout_requests(creator_profile_id, status, created_at DESC);

COMMIT;
