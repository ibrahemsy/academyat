BEGIN;

CREATE TABLE IF NOT EXISTS creator_course_levels (
    id text NOT NULL CHECK (id ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'),
    creator_course_id uuid NOT NULL REFERENCES creator_courses(id) ON DELETE CASCADE,
    title jsonb NOT NULL,
    level_document jsonb NOT NULL,
    status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','submitted','published','archived')),
    version integer NOT NULL DEFAULT 1 CHECK (version > 0),
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (creator_course_id, id)
);

CREATE INDEX IF NOT EXISTS ix_creator_course_levels_order
    ON creator_course_levels(creator_course_id, sort_order, id);

COMMIT;
