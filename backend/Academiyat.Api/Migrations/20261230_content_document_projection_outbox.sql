BEGIN;

-- Keep one relational pointer to the newest immutable content-document version.
-- The JSON body remains the snapshot; the head is the concurrency/read pointer.
LOCK TABLE public.academy_content_documents IN SHARE ROW EXCLUSIVE MODE;

CREATE TABLE IF NOT EXISTS public.academy_content_document_heads (
    academy_id text NOT NULL REFERENCES public.academies(id) ON DELETE CASCADE,
    document_type text NOT NULL CHECK (document_type IN (
        'course', 'level', 'unit', 'lesson', 'assessment',
        'question_bank', 'worksheet', 'workbook_template', 'lesson_pack'
    )),
    document_key text NOT NULL CHECK (
        document_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'
    ),
    course_id text NOT NULL CHECK (
        course_id ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'
    ),
    current_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    current_version integer NOT NULL CHECK (current_version > 0),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (academy_id, document_type, document_key)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_heads_course
    ON public.academy_content_document_heads(academy_id, course_id, document_type);

-- The outbox contains metadata only. A projector reads the immutable document
-- snapshot by document_id and writes its JSON projection idempotently.
CREATE TABLE IF NOT EXISTS public.academy_content_projection_outbox (
    id uuid PRIMARY KEY,
    document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    academy_id text NOT NULL REFERENCES public.academies(id) ON DELETE CASCADE,
    document_type text NOT NULL CHECK (document_type IN (
        'course', 'level', 'unit', 'lesson', 'assessment',
        'question_bank', 'worksheet', 'workbook_template', 'lesson_pack'
    )),
    document_key text NOT NULL CHECK (
        document_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'
    ),
    document_version integer NOT NULL CHECK (document_version > 0),
    body_sha256 varchar(64) NULL CHECK (
        body_sha256 IS NULL OR body_sha256 ~ '^[a-fA-F0-9]{64}$'
    ),
    event_type text NOT NULL DEFAULT 'json_projection_upsert'
        CHECK (event_type = 'json_projection_upsert'),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'processing', 'completed', 'superseded', 'failed')),
    attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
    available_at timestamptz NOT NULL DEFAULT now(),
    lease_token uuid NULL,
    locked_until timestamptz NULL,
    last_error varchar(2000) NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz NULL,
    UNIQUE (document_id, event_type),
    CHECK (
        (status = 'processing' AND lease_token IS NOT NULL AND locked_until IS NOT NULL)
        OR
        (status <> 'processing' AND lease_token IS NULL AND locked_until IS NULL)
    ),
    CHECK (
        (status IN ('completed', 'superseded') AND completed_at IS NOT NULL)
        OR
        (status NOT IN ('completed', 'superseded') AND completed_at IS NULL)
    )
);

CREATE INDEX IF NOT EXISTS ix_academy_content_projection_outbox_claim
    ON public.academy_content_projection_outbox(available_at, created_at)
    WHERE status IN ('pending', 'failed');

CREATE INDEX IF NOT EXISTS ix_academy_content_projection_outbox_lease
    ON public.academy_content_projection_outbox(locked_until)
    WHERE status = 'processing';

CREATE OR REPLACE FUNCTION public.track_academy_content_document_insert()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    INSERT INTO public.academy_content_document_heads (
        academy_id, document_type, document_key, course_id,
        current_document_id, current_version, updated_at
    )
    VALUES (
        NEW.academy_id, NEW.document_type, NEW.document_key, NEW.course_id,
        NEW.id, NEW.version, now()
    )
    ON CONFLICT (academy_id, document_type, document_key)
    DO UPDATE SET
        course_id = EXCLUDED.course_id,
        current_document_id = EXCLUDED.current_document_id,
        current_version = EXCLUDED.current_version,
        updated_at = now()
    WHERE EXCLUDED.current_version >
          public.academy_content_document_heads.current_version;

    INSERT INTO public.academy_content_projection_outbox (
        id, document_id, academy_id, document_type, document_key,
        document_version, body_sha256, event_type, status
    )
    VALUES (
        gen_random_uuid(), NEW.id, NEW.academy_id, NEW.document_type, NEW.document_key,
        NEW.version, NEW.body_sha256, 'json_projection_upsert', 'pending'
    )
    ON CONFLICT (document_id, event_type) DO NOTHING;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_academy_content_document_insert
    ON public.academy_content_documents;

CREATE TRIGGER trg_academy_content_document_insert
AFTER INSERT ON public.academy_content_documents
FOR EACH ROW
EXECUTE FUNCTION public.track_academy_content_document_insert();

-- Rebuild the head table for databases that already contain imported/backfilled
-- snapshots. Keep the newest version even if historical versions were inserted
-- later or in a different order. Existing files already serve as their
-- projection; only documents inserted after this trigger is active enqueue work.
INSERT INTO public.academy_content_document_heads (
    academy_id, document_type, document_key, course_id,
    current_document_id, current_version, updated_at
)
SELECT
    latest.academy_id, latest.document_type, latest.document_key, latest.course_id,
    latest.id, latest.version, now()
FROM (
    SELECT DISTINCT ON (academy_id, document_type, document_key)
        id, academy_id, document_type, document_key, course_id, version
    FROM public.academy_content_documents
    ORDER BY academy_id, document_type, document_key, version DESC, updated_at DESC, id DESC
) AS latest
ON CONFLICT (academy_id, document_type, document_key)
DO UPDATE SET
    course_id = EXCLUDED.course_id,
    current_document_id = EXCLUDED.current_document_id,
    current_version = EXCLUDED.current_version,
    updated_at = now()
WHERE EXCLUDED.current_version >
      public.academy_content_document_heads.current_version;

COMMIT;
