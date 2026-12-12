-- Course checkout and settlement foundation.
-- No provider is enabled by this migration. A course enrollment must only be
-- created after a trusted server-side settlement or an authorized manual approval.
-- Provider credentials and webhook secrets must remain in a secret manager.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_course_orders (
    id uuid PRIMARY KEY,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    academy_id text NOT NULL REFERENCES academies(id) ON DELETE RESTRICT,
    FOREIGN KEY (academy_id, learner_user_id)
        REFERENCES academy_memberships(academy_id, user_id) ON DELETE RESTRICT,
    idempotency_key text NOT NULL UNIQUE,
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    subtotal_minor bigint NOT NULL CHECK (subtotal_minor >= 0),
    discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
    total_minor bigint NOT NULL CHECK (total_minor >= 0),
    status text NOT NULL DEFAULT 'pending_payment'
        CHECK (status IN ('pending_payment','pending_manual_review','paid','failed','cancelled','partially_refunded','refunded')),
    payment_method text NOT NULL
        CHECK (payment_method IN ('provider','wallet','in_person','sham_cash')),
    course_snapshot jsonb NOT NULL CHECK (jsonb_typeof(course_snapshot) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    paid_at timestamptz NULL,
    CHECK (discount_minor <= subtotal_minor),
    CHECK (total_minor = subtotal_minor - discount_minor),
    CHECK ((status IN ('paid','partially_refunded','refunded')) = (paid_at IS NOT NULL)),
    UNIQUE (id, learner_user_id),
    UNIQUE (id, total_minor, currency_code)
);

CREATE INDEX IF NOT EXISTS ix_marketplace_course_orders_learner
    ON marketplace_course_orders(learner_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS ix_marketplace_course_orders_academy_status
    ON marketplace_course_orders(academy_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS marketplace_course_order_items (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    course_id text NOT NULL,
    course_title jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(course_title) = 'object'),
    unit_amount_minor bigint NOT NULL CHECK (unit_amount_minor >= 0),
    discount_amount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_amount_minor >= 0),
    line_total_minor bigint NOT NULL CHECK (line_total_minor >= 0),
    CHECK (discount_amount_minor <= unit_amount_minor),
    CHECK (line_total_minor = unit_amount_minor - discount_amount_minor),
    UNIQUE (order_id, course_id)
);

CREATE TABLE IF NOT EXISTS marketplace_course_payment_attempts (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    provider_key text NOT NULL,
    provider_payment_id text NULL,
    idempotency_key text NOT NULL UNIQUE,
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','authorized','captured','failed','cancelled','refunded','partially_refunded')),
    provider_reference text NULL,
    failure_code text NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    captured_at timestamptz NULL,
    UNIQUE (provider_key, provider_payment_id),
    FOREIGN KEY (order_id, amount_minor, currency_code)
        REFERENCES marketplace_course_orders(id, total_minor, currency_code) ON DELETE RESTRICT,
    CHECK ((status IN ('captured','partially_refunded','refunded')) = (captured_at IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS ix_course_payment_attempts_order
    ON marketplace_course_payment_attempts(order_id, created_at DESC);

CREATE TABLE IF NOT EXISTS marketplace_course_manual_reviews (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    submitted_by uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    reviewed_by uuid NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    method text NOT NULL CHECK (method IN ('in_person','sham_cash')),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','approved','rejected')),
    evidence_reference text NULL,
    reviewer_note text NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    reviewed_at timestamptz NULL,
    UNIQUE (order_id),
    FOREIGN KEY (order_id, submitted_by)
        REFERENCES marketplace_course_orders(id, learner_user_id) ON DELETE RESTRICT,
    CHECK ((status = 'pending') = (reviewed_by IS NULL AND reviewed_at IS NULL)),
    CHECK (status <> 'approved' OR reviewed_by IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS marketplace_course_payment_events (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    payment_attempt_id uuid NULL REFERENCES marketplace_course_payment_attempts(id) ON DELETE RESTRICT,
    actor_user_id uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
    event_type text NOT NULL CHECK (event_type IN (
        'order_created','payment_pending','payment_authorized','payment_captured',
        'payment_failed','manual_review_requested','manual_review_approved',
        'manual_review_rejected','order_cancelled','refund_recorded'
    )),
    source text NOT NULL CHECK (source IN ('system','provider_webhook','finance_admin','academy_admin')),
    provider_event_id text NULL,
    details jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(details) = 'object'),
    occurred_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_course_payment_provider_event
    ON marketplace_course_payment_events(provider_event_id)
    WHERE provider_event_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_course_payment_events_order
    ON marketplace_course_payment_events(order_id, occurred_at);

CREATE TABLE IF NOT EXISTS course_enrollment_payment_links (
    enrollment_id uuid PRIMARY KEY REFERENCES course_enrollments(id) ON DELETE RESTRICT,
    order_item_id uuid NOT NULL UNIQUE REFERENCES marketplace_course_order_items(id) ON DELETE RESTRICT,
    linked_at timestamptz NOT NULL DEFAULT now()
);

COMMIT;
