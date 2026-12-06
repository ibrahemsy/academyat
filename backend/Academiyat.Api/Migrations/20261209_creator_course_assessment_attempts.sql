BEGIN;

CREATE TABLE IF NOT EXISTS creator_course_assessment_attempts (
    id uuid PRIMARY KEY,
    enrollment_id uuid NOT NULL
        REFERENCES creator_course_enrollments(id) ON DELETE CASCADE,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    course_id uuid NOT NULL REFERENCES creator_courses(id) ON DELETE RESTRICT,
    assessment_id text NOT NULL
        CHECK (length(btrim(assessment_id)) BETWEEN 1 AND 80),
    assessment_version integer NOT NULL CHECK (assessment_version >= 1),
    answers jsonb NOT NULL,
    score numeric(7,2) NOT NULL CHECK (score >= 0),
    max_score numeric(7,2) NOT NULL CHECK (max_score > 0 AND score <= max_score),
    passed boolean NOT NULL,
    submitted_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_creator_course_assessment_attempts_learner
    ON creator_course_assessment_attempts(learner_user_id, course_id, submitted_at DESC);

CREATE INDEX IF NOT EXISTS ix_creator_course_assessment_attempts_enrollment
    ON creator_course_assessment_attempts(enrollment_id, assessment_id, submitted_at DESC);

-- Assessment answers and scores are private learner records; expose only through the authenticated API.
ALTER TABLE creator_course_assessment_attempts ENABLE ROW LEVEL SECURITY;

COMMIT;
