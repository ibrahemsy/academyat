-- Idempotency keys are supplied by clients and must not be globally claimable
-- by another learner. Keep one key unique per learner across their academies.
BEGIN;

ALTER TABLE marketplace_course_orders
    DROP CONSTRAINT IF EXISTS marketplace_course_orders_idempotency_key_key;

CREATE UNIQUE INDEX IF NOT EXISTS ux_marketplace_course_orders_learner_idempotency
    ON marketplace_course_orders(learner_user_id, idempotency_key);

COMMIT;
