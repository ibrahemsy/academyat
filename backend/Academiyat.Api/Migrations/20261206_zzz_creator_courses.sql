BEGIN;

CREATE TABLE IF NOT EXISTS creator_courses (
    id uuid PRIMARY KEY,
    creator_workspace_id uuid NOT NULL REFERENCES creator_workspaces(id) ON DELETE CASCADE,
    title text NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 200),
    description text NOT NULL DEFAULT '',
    language_code text NOT NULL CHECK (language_code ~ '^[a-z]{2,3}(-[A-Z]{2})?$'),
    course_document jsonb NOT NULL,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'submitted', 'published', 'suspended')),
    version integer NOT NULL DEFAULT 1 CHECK (version > 0),
    submitted_at timestamptz NULL,
    reviewed_at timestamptz NULL,
    reviewed_by uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_creator_courses_workspace_status
    ON creator_courses(creator_workspace_id, status, updated_at DESC);

CREATE INDEX IF NOT EXISTS ix_creator_courses_review_queue
    ON creator_courses(submitted_at, id)
    WHERE status = 'submitted';

COMMIT;
