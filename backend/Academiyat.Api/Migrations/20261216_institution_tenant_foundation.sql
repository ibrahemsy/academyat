BEGIN;

-- Institutions are independent tenants. Academy memberships remain scoped to
-- academies; institution permissions are stored separately and never inferred
-- from academy_admin membership.
CREATE TABLE IF NOT EXISTS public.institutions (
    id uuid PRIMARY KEY,
    slug text NOT NULL UNIQUE,
    legal_name text NOT NULL,
    display_name jsonb NOT NULL DEFAULT '{}'::jsonb,
    country_code char(2) NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'active', 'suspended', 'archived')),
    created_by uuid NULL REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_institutions_slug_format
        CHECK (slug = lower(slug) AND slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
    CONSTRAINT ck_institutions_legal_name_length
        CHECK (length(btrim(legal_name)) BETWEEN 2 AND 200),
    CONSTRAINT ck_institutions_display_name_object
        CHECK (jsonb_typeof(display_name) = 'object'),
    CONSTRAINT ck_institutions_country_code
        CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$')
);

CREATE TABLE IF NOT EXISTS public.institution_memberships (
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE CASCADE,
    user_id uuid NOT NULL
        REFERENCES public.academy_users(id) ON DELETE CASCADE,
    role text NOT NULL
        CHECK (role IN ('institution_owner', 'institution_admin',
                        'institution_academic_manager', 'institution_finance',
                        'institution_viewer')),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'active', 'suspended', 'revoked')),
    invited_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    joined_at timestamptz NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (institution_id, user_id),
    CONSTRAINT ck_institution_membership_joined_state
        CHECK ((status = 'active' AND joined_at IS NOT NULL)
            OR (status <> 'active'))
);

-- An academy can belong to at most one institution. The relation is explicit
-- and removable without rewriting the academy's own identity or memberships.
CREATE TABLE IF NOT EXISTS public.institution_academies (
    academy_id text PRIMARY KEY
        REFERENCES public.academies(id) ON DELETE CASCADE,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE CASCADE,
    linked_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    linked_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_institution_memberships_user_status
    ON public.institution_memberships(user_id, status, institution_id);

CREATE INDEX IF NOT EXISTS ix_institution_memberships_scope_status
    ON public.institution_memberships(institution_id, status, role);

-- Keep a single active owner per institution. Ownership changes must be
-- performed transactionally by the future institution-management API.
CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_memberships_single_active_owner
    ON public.institution_memberships(institution_id)
    WHERE role = 'institution_owner' AND status = 'active';

CREATE INDEX IF NOT EXISTS ix_institution_academies_institution
    ON public.institution_academies(institution_id, academy_id);

CREATE TABLE IF NOT EXISTS public.institution_audit_events (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE CASCADE,
    actor_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    action text NOT NULL,
    resource_type text NOT NULL,
    resource_id text NOT NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_institution_audit_metadata_object
        CHECK (jsonb_typeof(metadata) = 'object')
);

CREATE INDEX IF NOT EXISTS ix_institution_audit_events_scope
    ON public.institution_audit_events(institution_id, created_at DESC);

COMMIT;
