-- Auditable partial/full refunds and creator/platform commission reversals.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_refund_records (
    id uuid PRIMARY KEY,
    payment_transaction_id uuid NOT NULL REFERENCES marketplace_payment_transactions(id) ON DELETE RESTRICT,
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    currency_code char(3) NOT NULL,
    provider_refund_reference text NOT NULL,
    reason text NOT NULL,
    idempotency_key text NOT NULL UNIQUE,
    refunded_by uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (payment_transaction_id, provider_refund_reference)
);

CREATE TABLE IF NOT EXISTS marketplace_commission_refund_adjustments (
    id uuid PRIMARY KEY,
    refund_record_id uuid NOT NULL REFERENCES marketplace_refund_records(id) ON DELETE RESTRICT,
    commission_entry_id uuid NOT NULL REFERENCES marketplace_commission_entries(id) ON DELETE RESTRICT,
    creator_refund_amount_minor bigint NOT NULL CHECK (creator_refund_amount_minor >= 0),
    platform_refund_amount_minor bigint NOT NULL CHECK (platform_refund_amount_minor >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (refund_record_id, commission_entry_id)
);

CREATE INDEX IF NOT EXISTS ix_commission_refund_adjustments_entry
    ON marketplace_commission_refund_adjustments(commission_entry_id);

COMMIT;
