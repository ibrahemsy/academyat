-- Enforce manual checkout evidence rules at the persistence boundary as well as the API.
-- This prevents alternate writers from creating Sham Cash reviews without a traceable reference.
BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_course_manual_reviews_evidence_length'
          AND conrelid = 'marketplace_course_manual_reviews'::regclass
    ) THEN
        ALTER TABLE marketplace_course_manual_reviews
            ADD CONSTRAINT ck_course_manual_reviews_evidence_length
            CHECK (evidence_reference IS NULL OR length(evidence_reference) <= 500);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_course_manual_reviews_evidence_no_controls'
          AND conrelid = 'marketplace_course_manual_reviews'::regclass
    ) THEN
        ALTER TABLE marketplace_course_manual_reviews
            ADD CONSTRAINT ck_course_manual_reviews_evidence_no_controls
            CHECK (evidence_reference IS NULL OR evidence_reference !~ '[[:cntrl:]]');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_course_manual_reviews_sham_cash_reference'
          AND conrelid = 'marketplace_course_manual_reviews'::regclass
    ) THEN
        ALTER TABLE marketplace_course_manual_reviews
            ADD CONSTRAINT ck_course_manual_reviews_sham_cash_reference
            CHECK (method <> 'sham_cash' OR
                   (evidence_reference IS NOT NULL AND btrim(evidence_reference) <> ''));
    END IF;
END
$$;

COMMIT;
