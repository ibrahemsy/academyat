-- Keep reviewer notes bounded even when orders are reviewed outside the HTTP API.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_course_manual_reviews_reviewer_note_length'
          AND conrelid = 'marketplace_course_manual_reviews'::regclass
    ) THEN
        ALTER TABLE marketplace_course_manual_reviews
            ADD CONSTRAINT ck_course_manual_reviews_reviewer_note_length
            CHECK (reviewer_note IS NULL OR length(reviewer_note) <= 1000);
    END IF;
END
$$;

COMMIT;
