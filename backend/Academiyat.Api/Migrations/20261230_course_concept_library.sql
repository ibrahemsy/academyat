BEGIN;

CREATE TABLE IF NOT EXISTS public.academy_content_document_concepts (
    id uuid PRIMARY KEY,
    content_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE RESTRICT,
    role text NOT NULL DEFAULT 'vocabulary'
        CHECK (role IN ('vocabulary', 'learning_objective', 'prerequisite', 'reference')),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (content_document_id, concept_id, role)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_concepts_document
    ON public.academy_content_document_concepts(content_document_id, order_index);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_concepts_concept
    ON public.academy_content_document_concepts(concept_id);

CREATE TABLE IF NOT EXISTS public.academy_vocabulary_progress (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE CASCADE,
    concept_id uuid NOT NULL REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    locale varchar(35) NOT NULL CHECK (length(locale) BETWEEN 2 AND 35),
    status text NOT NULL DEFAULT 'unseen'
        CHECK (status IN ('unseen', 'learning', 'reviewing', 'mastered')),
    review_count integer NOT NULL DEFAULT 0 CHECK (review_count >= 0),
    last_seen_at timestamptz NULL,
    mastered_at timestamptz NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, concept_id, locale)
);

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_progress_user_status
    ON public.academy_vocabulary_progress(user_id, status, updated_at DESC);

COMMIT;
