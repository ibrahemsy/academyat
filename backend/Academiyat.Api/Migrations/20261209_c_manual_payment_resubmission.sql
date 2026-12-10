-- Permit a learner to submit a new proof after a prior manual-payment rejection.
-- Keep at most one item awaiting review for an order; approved orders are paid and closed.
BEGIN;

ALTER TABLE marketplace_manual_payment_submissions
    DROP CONSTRAINT IF EXISTS marketplace_manual_payment_submissions_order_id_key;

CREATE UNIQUE INDEX IF NOT EXISTS ux_manual_payment_one_pending_per_order
    ON marketplace_manual_payment_submissions(order_id)
    WHERE status = 'pending_review';

CREATE INDEX IF NOT EXISTS ix_manual_payment_order_history
    ON marketplace_manual_payment_submissions(order_id, submitted_at DESC);

COMMIT;
