-- Strengthen checkout cross-record integrity.
-- A payment event/review must refer to the same order and payment method.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'uq_marketplace_course_orders_id_payment_method'
          AND conrelid = 'marketplace_course_orders'::regclass
    ) THEN
        ALTER TABLE marketplace_course_orders
            ADD CONSTRAINT uq_marketplace_course_orders_id_payment_method
            UNIQUE (id, payment_method);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'uq_marketplace_course_payment_attempts_id_order'
          AND conrelid = 'marketplace_course_payment_attempts'::regclass
    ) THEN
        ALTER TABLE marketplace_course_payment_attempts
            ADD CONSTRAINT uq_marketplace_course_payment_attempts_id_order
            UNIQUE (id, order_id);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'fk_marketplace_course_manual_reviews_order_method'
          AND conrelid = 'marketplace_course_manual_reviews'::regclass
    ) THEN
        ALTER TABLE marketplace_course_manual_reviews
            ADD CONSTRAINT fk_marketplace_course_manual_reviews_order_method
            FOREIGN KEY (order_id, method)
            REFERENCES marketplace_course_orders (id, payment_method)
            ON DELETE RESTRICT;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'fk_marketplace_course_payment_events_attempt_order'
          AND conrelid = 'marketplace_course_payment_events'::regclass
    ) THEN
        ALTER TABLE marketplace_course_payment_events
            ADD CONSTRAINT fk_marketplace_course_payment_events_attempt_order
            FOREIGN KEY (payment_attempt_id, order_id)
            REFERENCES marketplace_course_payment_attempts (id, order_id)
            ON DELETE RESTRICT;
    END IF;
END
$$;

COMMIT;
