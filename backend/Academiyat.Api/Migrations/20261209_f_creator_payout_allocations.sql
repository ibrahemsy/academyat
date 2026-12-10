-- Reserve creator earnings against payout requests without losing partial-entry precision.
BEGIN;

CREATE TABLE IF NOT EXISTS creator_payout_allocations (
    id uuid PRIMARY KEY,
    payout_request_id uuid NOT NULL REFERENCES creator_payout_requests(id) ON DELETE RESTRICT,
    commission_entry_id uuid NOT NULL REFERENCES marketplace_commission_entries(id) ON DELETE RESTRICT,
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (payout_request_id, commission_entry_id)
);

CREATE INDEX IF NOT EXISTS ix_creator_payout_allocations_entry
    ON creator_payout_allocations(commission_entry_id);

CREATE INDEX IF NOT EXISTS ix_creator_payout_requests_status_created
    ON creator_payout_requests(status, created_at DESC);

COMMIT;
