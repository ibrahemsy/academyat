-- Course checkout and manual-payment review foundation.
-- Orders are the authoritative price snapshot; payment records must link to an order.
-- No enrollment is activated by this schema alone. API authorization must verify a captured
-- transaction or an approved manual-payment review before creating an active enrollment.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_course_orders (
    id uuid PRIMARY KEY,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    academy_id text NOT NULL,
    course_id text NOT NULL,
    creator_profile_id uuid REFERENCES creator_workspaces(id) ON DELETE SET NULL,
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    list_amount_minor bigint NOT NULL CHECK (list_amount_minor >= 0),
    discount_amount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_amount_minor >= 0),
    total_amount_minor bigint NOT NULL CHECK (total_amount_minor >= 0),
    status text NOT NULL DEFAULT 'pending_payment'
        CHECK (status IN ('pending_payment','payment_review','paid','cancelled','refunded','expired')),
    idempotency_key text NOT NULL UNIQUE,
    expires_at timestamptz,
    paid_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (discount_amount_minor <= list_amount_minor),
    CHECK (total_amount_minor = list_amount_minor - discount_amount_minor),
    CHECK ((status = 'paid') = (paid_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ix_course_orders_learner_status
    ON marketplace_course_orders(learner_user_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS ix_course_orders_course
    ON marketplace_course_orders(academy_id, course_id, status, created_at DESC);

ALTER TABLE marketplace_payment_transactions
    ADD COLUMN IF NOT EXISTS course_order_id uuid
        REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT;

CREATE UNIQUE INDEX IF NOT EXISTS ux_marketplace_payment_course_order
    ON marketplace_payment_transactions(course_order_id)
    WHERE course_order_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS marketplace_manual_payment_submissions (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL UNIQUE
        REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    provider_key text NOT NULL
        CHECK (provider_key IN ('sham_cash','in_person','bank_transfer','other_local')),
    payer_reference text,
    evidence_reference text,
    learner_note text NOT NULL DEFAULT '',
    status text NOT NULL DEFAULT 'pending_review'
        CHECK (status IN ('pending_review','approved','rejected','withdrawn')),
    reviewed_by uuid REFERENCES academy_users(id) ON DELETE RESTRICT,
    review_note text NOT NULL DEFAULT '',
    submitted_at timestamptz NOT NULL DEFAULT now(),
    reviewed_at timestamptz,
    CHECK ((status IN ('approved','rejected')) = (reviewed_at IS NOT NULL)),
    CHECK ((status IN ('approved','rejected')) = (reviewed_by IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ix_manual_payment_review_queue
    ON marketplace_manual_payment_submissions(status, submitted_at ASC);

COMMIT;
