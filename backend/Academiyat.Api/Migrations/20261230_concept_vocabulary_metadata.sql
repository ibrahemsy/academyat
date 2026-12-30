BEGIN;

ALTER TABLE public.academy_vocabulary_entries
    ADD COLUMN IF NOT EXISTS metadata jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.academy_vocabulary_entries
    ADD CONSTRAINT academy_vocabulary_entries_metadata_object
    CHECK (jsonb_typeof(metadata) = 'object')
    NOT VALID;

ALTER TABLE public.academy_vocabulary_entries
    VALIDATE CONSTRAINT academy_vocabulary_entries_metadata_object;

COMMIT;
