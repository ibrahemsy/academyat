BEGIN;

CREATE TABLE IF NOT EXISTS creator_course_enrollments (
    id uuid PRIMARY KEY,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    course_id uuid NOT NULL REFERENCES creator_courses(id) ON DELETE RESTRICT,
    payment_transaction_id uuid NOT NULL UNIQUE
        REFERENCES marketplace_payment_transactions(id) ON DELETE RESTRICT,
    status text NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','revoked')),
    enrolled_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (learner_user_id, course_id)
);

CREATE INDEX IF NOT EXISTS ix_creator_course_enrollments_learner
    ON creator_course_enrollments(learner_user_id, status, enrolled_at DESC);

CREATE INDEX IF NOT EXISTS ix_creator_course_enrollments_course
    ON creator_course_enrollments(course_id, status, enrolled_at DESC);

-- Enrollment records contain learner/course/payment relationships and are only
-- accessed by the authenticated application API.
ALTER TABLE creator_course_enrollments ENABLE ROW LEVEL SECURITY;

COMMIT;
