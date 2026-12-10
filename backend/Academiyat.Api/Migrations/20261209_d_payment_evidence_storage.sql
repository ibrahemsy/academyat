-- Private evidence files for manual course-payment submissions.
-- Files are stored outside the web root; only opaque references are attached to orders.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_payment_evidence (
    id uuid PRIMARY KEY,
    order_id uuid NOT NULL REFERENCES marketplace_course_orders(id) ON DELETE RESTRICT,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    academy_id text NOT NULL,
    storage_key text NOT NULL UNIQUE,
    original_file_name text NOT NULL,
    content_type text NOT NULL CHECK (content_type IN ('application/pdf','image/jpeg','image/png')),
    size_bytes bigint NOT NULL CHECK (size_bytes > 0 AND size_bytes <= 10485760),
    sha256 text NOT NULL CHECK (sha256 ~ '^[a-f0-9]{64}$'),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_payment_evidence_order_owner
    ON marketplace_payment_evidence(order_id, learner_user_id, created_at DESC);

COMMIT;
