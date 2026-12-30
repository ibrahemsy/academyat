BEGIN;

ALTER TABLE public.academy_content_import_batches
    ADD COLUMN IF NOT EXISTS approved_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL;

COMMIT;
