BEGIN;

CREATE TABLE IF NOT EXISTS creator_course_lesson_progress (
    id uuid PRIMARY KEY,
    enrollment_id uuid NOT NULL
        REFERENCES creator_course_enrollments(id) ON DELETE CASCADE,
    lesson_id text NOT NULL
        CHECK (length(btrim(lesson_id)) BETWEEN 1 AND 160),
    content_version integer NOT NULL DEFAULT 1
        CHECK (content_version >= 1),
    completed_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (enrollment_id, lesson_id)
);

CREATE INDEX IF NOT EXISTS ix_creator_course_lesson_progress_enrollment
    ON creator_course_lesson_progress(enrollment_id, completed_at DESC, lesson_id);

-- Progress is accessed through the authenticated application API, never directly
-- through the public Supabase Data API.
ALTER TABLE creator_course_lesson_progress ENABLE ROW LEVEL SECURITY;

COMMIT;
