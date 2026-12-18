BEGIN;

-- Institution accounting is separate from creator marketplace earnings.
CREATE TABLE IF NOT EXISTS public.institution_finance_accounts (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE CASCADE,
    account_key text NOT NULL
        CHECK (account_key IN ('course_revenue', 'refund', 'expense', 'payout', 'adjustment')),
    account_name text NOT NULL CHECK (length(btrim(account_name)) BETWEEN 2 AND 120),
    account_type text NOT NULL
        CHECK (account_type IN ('revenue', 'contra_revenue', 'expense', 'payout', 'adjustment')),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (institution_id, account_key, currency_code),
    UNIQUE (institution_id, id)
);

-- Ledger entries are append-only. Refund entries are recorded only after the
-- external refund has actually been completed; this schema never moves money itself.
CREATE TABLE IF NOT EXISTS public.institution_finance_ledger_entries (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE RESTRICT,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE RESTRICT,
    account_id uuid NOT NULL,
    source_order_id uuid NULL
        REFERENCES public.marketplace_course_orders(id) ON DELETE RESTRICT,
    entry_type text NOT NULL
        CHECK (entry_type IN ('course_revenue', 'refund', 'expense', 'payout', 'adjustment')),
    direction text NOT NULL CHECK (direction IN ('credit', 'debit')),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 8 AND 128),
    description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 500),
    external_reference text NULL CHECK (external_reference IS NULL OR length(btrim(external_reference)) <= 200),
    actor_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    reversal_of_entry_id uuid NULL
        REFERENCES public.institution_finance_ledger_entries(id) ON DELETE RESTRICT,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT fk_institution_finance_entry_account
        FOREIGN KEY (institution_id, account_id)
        REFERENCES public.institution_finance_accounts(institution_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_institution_finance_order_source
        CHECK (
            (entry_type IN ('course_revenue', 'refund')
                AND source_order_id IS NOT NULL AND academy_id IS NOT NULL)
            OR
            (entry_type IN ('expense', 'payout', 'adjustment')
                AND source_order_id IS NULL)
        ),
    CONSTRAINT ck_institution_finance_reversal_type
        CHECK (reversal_of_entry_id IS NULL OR entry_type = 'adjustment'),
    CONSTRAINT ck_institution_finance_revenue_direction
        CHECK (
            (entry_type = 'course_revenue' AND direction = 'credit')
            OR (entry_type IN ('refund', 'expense', 'payout') AND direction = 'debit')
            OR entry_type = 'adjustment'
        ),
    UNIQUE (institution_id, idempotency_key)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_course_revenue_order
    ON public.institution_finance_ledger_entries(source_order_id)
    WHERE entry_type = 'course_revenue';

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_date
    ON public.institution_finance_ledger_entries(institution_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_currency
    ON public.institution_finance_ledger_entries(institution_id, currency_code, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_source_order
    ON public.institution_finance_ledger_entries(institution_id, source_order_id)
    WHERE source_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_single_reversal
    ON public.institution_finance_ledger_entries(reversal_of_entry_id)
    WHERE reversal_of_entry_id IS NOT NULL;

-- Status is derived rather than mutated: a posted entry becomes "reversed"
-- only when an immutable compensating entry points back to it.
CREATE OR REPLACE VIEW public.institution_finance_ledger_entries_with_status AS
SELECT entry.*,
       CASE WHEN EXISTS (
           SELECT 1
           FROM public.institution_finance_ledger_entries reversal
           WHERE reversal.reversal_of_entry_id = entry.id
       ) THEN 'reversed' ELSE 'posted' END AS status
FROM public.institution_finance_ledger_entries entry;

CREATE OR REPLACE FUNCTION public.reject_institution_finance_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    RAISE EXCEPTION 'institution finance ledger entries are immutable'
        USING ERRCODE = '55000';
END;
$function$;

DROP TRIGGER IF EXISTS trg_institution_finance_ledger_immutable
    ON public.institution_finance_ledger_entries;
CREATE TRIGGER trg_institution_finance_ledger_immutable
    BEFORE UPDATE OR DELETE ON public.institution_finance_ledger_entries
    FOR EACH ROW EXECUTE FUNCTION public.reject_institution_finance_ledger_mutation();

-- New course payments are attributed to the institution linked to the academy
-- at settlement time. Historical paid orders are intentionally not backfilled:
-- a later academy link must not silently reassign past revenue.
CREATE OR REPLACE FUNCTION public.record_institution_course_revenue()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    linked_institution_id uuid;
    ledger_entry_id uuid := gen_random_uuid();
    account_id uuid;
BEGIN
    IF NEW.status <> 'paid' OR OLD.status = 'paid' THEN
        RETURN NEW;
    END IF;

    SELECT ia.institution_id
      INTO linked_institution_id
      FROM public.institution_academies ia
     WHERE ia.academy_id = NEW.academy_id;

    IF linked_institution_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.institution_finance_accounts
        (id, institution_id, account_key, account_name, account_type, currency_code)
    VALUES (gen_random_uuid(), linked_institution_id, 'course_revenue',
            'Course revenue', 'revenue', NEW.currency_code)
    ON CONFLICT (institution_id, account_key, currency_code)
    DO UPDATE SET account_name = EXCLUDED.account_name
    RETURNING id INTO account_id;

    INSERT INTO public.institution_finance_ledger_entries
        (id, institution_id, academy_id, account_id, source_order_id, entry_type, direction,
         currency_code, amount_minor, idempotency_key, description, metadata)
    VALUES
        (ledger_entry_id, linked_institution_id, NEW.academy_id, account_id, NEW.id,
         'course_revenue', 'credit', NEW.currency_code, NEW.total_minor,
         'course-order:' || NEW.id::text || ':revenue',
         'Settled course order ' || NEW.id::text,
         jsonb_build_object('source', 'marketplace_course_orders', 'order_status', NEW.status))
    ON CONFLICT (institution_id, idempotency_key) DO NOTHING;

    IF FOUND THEN
        INSERT INTO public.institution_audit_events
            (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
        VALUES
            (gen_random_uuid(), linked_institution_id, NULL,
             'institution.finance.course_revenue_recorded', 'finance_ledger_entry',
             ledger_entry_id::text,
             jsonb_build_object('academyId', NEW.academy_id, 'orderId', NEW.id,
                                'currencyCode', NEW.currency_code, 'amountMinor', NEW.total_minor));
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_marketplace_order_institution_revenue
    ON public.marketplace_course_orders;
CREATE TRIGGER trg_marketplace_order_institution_revenue
    AFTER UPDATE OF status ON public.marketplace_course_orders
    FOR EACH ROW
    WHEN (NEW.status = 'paid' AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION public.record_institution_course_revenue();

COMMIT;
),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (institution_id, account_key, currency_code),
    UNIQUE (institution_id, id)
);

-- Ledger entries are append-only. A refund is recorded only after the external
-- refund has actually been completed; this schema never moves money itself.
CREATE TABLE IF NOT EXISTS public.institution_finance_ledger_entries (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE RESTRICT,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE RESTRICT,
    source_order_id uuid NULL
        REFERENCES public.marketplace_course_orders(id) ON DELETE RESTRICT,
    entry_type text NOT NULL
        CHECK (entry_type IN ('course_revenue', 'refund', 'expense', 'payout', 'adjustment')),
    direction text NOT NULL CHECK (direction IN ('credit', 'debit')),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 8 AND 128),
    description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 500),
    external_reference text NULL CHECK (external_reference IS NULL OR length(btrim(external_reference)) <= 200),
    actor_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    reversal_of_entry_id uuid NULL
        REFERENCES public.institution_finance_ledger_entries(id) ON DELETE RESTRICT,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_institution_finance_order_source
        CHECK (
            (entry_type IN ('course_revenue', 'refund')
                AND source_order_id IS NOT NULL AND academy_id IS NOT NULL)
            OR
            (entry_type IN ('expense', 'payout', 'adjustment')
                AND source_order_id IS NULL)
        ),
    CONSTRAINT ck_institution_finance_reversal_type
        CHECK (reversal_of_entry_id IS NULL OR entry_type = 'adjustment'),
    CONSTRAINT ck_institution_finance_revenue_direction
        CHECK (
            (entry_type = 'course_revenue' AND direction = 'credit')
            OR (entry_type IN ('refund', 'expense', 'payout') AND direction = 'debit')
            OR entry_type = 'adjustment'
        ),
    UNIQUE (institution_id, idempotency_key)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_course_revenue_order
    ON public.institution_finance_ledger_entries(source_order_id)
    WHERE entry_type = 'course_revenue';

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_date
    ON public.institution_finance_ledger_entries(institution_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_currency
    ON public.institution_finance_ledger_entries(institution_id, currency_code, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_source_order
    ON public.institution_finance_ledger_entries(institution_id, source_order_id)
    WHERE source_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_single_reversal
    ON public.institution_finance_ledger_entries(reversal_of_entry_id)
    WHERE reversal_of_entry_id IS NOT NULL;

-- Status is derived rather than mutated: a posted entry becomes "reversed"
-- only when an immutable compensating entry points back to it.
CREATE OR REPLACE VIEW public.institution_finance_ledger_entries_with_status AS
SELECT entry.*,
       CASE WHEN EXISTS (
           SELECT 1
           FROM public.institution_finance_ledger_entries reversal
           WHERE reversal.reversal_of_entry_id = entry.id
       ) THEN 'reversed' ELSE 'posted' END AS status
FROM public.institution_finance_ledger_entries entry;

CREATE OR REPLACE FUNCTION public.reject_institution_finance_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    RAISE EXCEPTION 'institution finance ledger entries are immutable'
        USING ERRCODE = '55000';
END;
$function$;

DROP TRIGGER IF EXISTS trg_institution_finance_ledger_immutable
    ON public.institution_finance_ledger_entries;
CREATE TRIGGER trg_institution_finance_ledger_immutable
    BEFORE UPDATE OR DELETE ON public.institution_finance_ledger_entries
    FOR EACH ROW EXECUTE FUNCTION public.reject_institution_finance_ledger_mutation();

-- New course payments are attributed to the institution linked to the academy
-- at settlement time. Historical paid orders are intentionally not backfilled:
-- a later academy link must not silently reassign past revenue.
CREATE OR REPLACE FUNCTION public.record_institution_course_revenue()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    linked_institution_id uuid;
    ledger_entry_id uuid := gen_random_uuid();
BEGIN
    IF NEW.status <> 'paid' OR OLD.status = 'paid' THEN
        RETURN NEW;
    END IF;

    SELECT ia.institution_id
      INTO linked_institution_id
      FROM public.institution_academies ia
     WHERE ia.academy_id = NEW.academy_id;

    IF linked_institution_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.institution_finance_ledger_entries
        (id, institution_id, academy_id, source_order_id, entry_type, direction,
         currency_code, amount_minor, idempotency_key, description, metadata)
    VALUES
        (ledger_entry_id, linked_institution_id, NEW.academy_id, NEW.id,
         'course_revenue', 'credit', NEW.currency_code, NEW.total_minor,
         'course-order:' || NEW.id::text || ':revenue',
         'Settled course order ' || NEW.id::text,
         jsonb_build_object('source', 'marketplace_course_orders', 'order_status', NEW.status))
    ON CONFLICT (institution_id, idempotency_key) DO NOTHING;

    IF FOUND THEN
        INSERT INTO public.institution_audit_events
            (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
        VALUES
            (gen_random_uuid(), linked_institution_id, NULL,
             'institution.finance.course_revenue_recorded', 'finance_ledger_entry',
             ledger_entry_id::text,
             jsonb_build_object('academyId', NEW.academy_id, 'orderId', NEW.id,
                                'currencyCode', NEW.currency_code, 'amountMinor', NEW.total_minor));
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_marketplace_order_institution_revenue
    ON public.marketplace_course_orders;
CREATE TRIGGER trg_marketplace_order_institution_revenue
    AFTER UPDATE OF status ON public.marketplace_course_orders
    FOR EACH ROW
    WHEN (NEW.status = 'paid' AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION public.record_institution_course_revenue();

COMMIT;
),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (institution_id, account_key, currency_code),
    UNIQUE (institution_id, id)
);

-- Ledger entries are append-only. A refund is recorded only after the external
-- refund has actually been completed; this schema never moves money itself.
CREATE TABLE IF NOT EXISTS public.institution_finance_ledger_entries (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE RESTRICT,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE RESTRICT,
    account_id uuid NOT NULL,
    source_order_id uuid NULL
        REFERENCES public.marketplace_course_orders(id) ON DELETE RESTRICT,
    entry_type text NOT NULL
        CHECK (entry_type IN ('course_revenue', 'refund', 'expense', 'payout', 'adjustment')),
    direction text NOT NULL CHECK (direction IN ('credit', 'debit')),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 8 AND 128),
    description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 500),
    external_reference text NULL CHECK (external_reference IS NULL OR length(btrim(external_reference)) <= 200),
    actor_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    reversal_of_entry_id uuid NULL
        REFERENCES public.institution_finance_ledger_entries(id) ON DELETE RESTRICT,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT fk_institution_finance_entry_account
        FOREIGN KEY (institution_id, account_id)
        REFERENCES public.institution_finance_accounts(institution_id, id) ON DELETE RESTRICT,
    CONSTRAINT ck_institution_finance_order_source
        CHECK (
            (entry_type IN ('course_revenue', 'refund')
                AND source_order_id IS NOT NULL AND academy_id IS NOT NULL)
            OR
            (entry_type IN ('expense', 'payout', 'adjustment')
                AND source_order_id IS NULL)
        ),
    CONSTRAINT ck_institution_finance_reversal_type
        CHECK (reversal_of_entry_id IS NULL OR entry_type = 'adjustment'),
    CONSTRAINT ck_institution_finance_revenue_direction
        CHECK (
            (entry_type = 'course_revenue' AND direction = 'credit')
            OR (entry_type IN ('refund', 'expense', 'payout') AND direction = 'debit')
            OR entry_type = 'adjustment'
        ),
    UNIQUE (institution_id, idempotency_key)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_course_revenue_order
    ON public.institution_finance_ledger_entries(source_order_id)
    WHERE entry_type = 'course_revenue';

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_date
    ON public.institution_finance_ledger_entries(institution_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_currency
    ON public.institution_finance_ledger_entries(institution_id, currency_code, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_source_order
    ON public.institution_finance_ledger_entries(institution_id, source_order_id)
    WHERE source_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_single_reversal
    ON public.institution_finance_ledger_entries(reversal_of_entry_id)
    WHERE reversal_of_entry_id IS NOT NULL;

-- Status is derived rather than mutated: a posted entry becomes "reversed"
-- only when an immutable compensating entry points back to it.
CREATE OR REPLACE VIEW public.institution_finance_ledger_entries_with_status AS
SELECT entry.*,
       CASE WHEN EXISTS (
           SELECT 1
           FROM public.institution_finance_ledger_entries reversal
           WHERE reversal.reversal_of_entry_id = entry.id
       ) THEN 'reversed' ELSE 'posted' END AS status
FROM public.institution_finance_ledger_entries entry;

CREATE OR REPLACE FUNCTION public.reject_institution_finance_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    RAISE EXCEPTION 'institution finance ledger entries are immutable'
        USING ERRCODE = '55000';
END;
$function$;

DROP TRIGGER IF EXISTS trg_institution_finance_ledger_immutable
    ON public.institution_finance_ledger_entries;
CREATE TRIGGER trg_institution_finance_ledger_immutable
    BEFORE UPDATE OR DELETE ON public.institution_finance_ledger_entries
    FOR EACH ROW EXECUTE FUNCTION public.reject_institution_finance_ledger_mutation();

-- New course payments are attributed to the institution linked to the academy
-- at settlement time. Historical paid orders are intentionally not backfilled:
-- a later academy link must not silently reassign past revenue.
CREATE OR REPLACE FUNCTION public.record_institution_course_revenue()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    linked_institution_id uuid;
    ledger_entry_id uuid := gen_random_uuid();
    account_id uuid;
BEGIN
    IF NEW.status <> 'paid' OR OLD.status = 'paid' THEN
        RETURN NEW;
    END IF;

    SELECT ia.institution_id
      INTO linked_institution_id
      FROM public.institution_academies ia
     WHERE ia.academy_id = NEW.academy_id;

    IF linked_institution_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.institution_finance_accounts
        (id, institution_id, account_key, account_name, account_type, currency_code)
    VALUES (gen_random_uuid(), linked_institution_id, 'course_revenue',
            'Course revenue', 'revenue', NEW.currency_code)
    ON CONFLICT (institution_id, account_key, currency_code)
    DO UPDATE SET account_name = EXCLUDED.account_name
    RETURNING id INTO account_id;

    INSERT INTO public.institution_finance_ledger_entries
        (id, institution_id, academy_id, account_id, source_order_id, entry_type, direction,
         currency_code, amount_minor, idempotency_key, description, metadata)
    VALUES
        (ledger_entry_id, linked_institution_id, NEW.academy_id, account_id, NEW.id,
         'course_revenue', 'credit', NEW.currency_code, NEW.total_minor,
         'course-order:' || NEW.id::text || ':revenue',
         'Settled course order ' || NEW.id::text,
         jsonb_build_object('source', 'marketplace_course_orders', 'order_status', NEW.status))
    ON CONFLICT (institution_id, idempotency_key) DO NOTHING;

    IF FOUND THEN
        INSERT INTO public.institution_audit_events
            (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
        VALUES
            (gen_random_uuid(), linked_institution_id, NULL,
             'institution.finance.course_revenue_recorded', 'finance_ledger_entry',
             ledger_entry_id::text,
             jsonb_build_object('academyId', NEW.academy_id, 'orderId', NEW.id,
                                'currencyCode', NEW.currency_code, 'amountMinor', NEW.total_minor));
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_marketplace_order_institution_revenue
    ON public.marketplace_course_orders;
CREATE TRIGGER trg_marketplace_order_institution_revenue
    AFTER UPDATE OF status ON public.marketplace_course_orders
    FOR EACH ROW
    WHEN (NEW.status = 'paid' AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION public.record_institution_course_revenue();

COMMIT;
),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (institution_id, account_key, currency_code),
    UNIQUE (institution_id, id)
);

-- Ledger entries are append-only. A refund is recorded only after the external
-- refund has actually been completed; this schema never moves money itself.
CREATE TABLE IF NOT EXISTS public.institution_finance_ledger_entries (
    id uuid PRIMARY KEY,
    institution_id uuid NOT NULL
        REFERENCES public.institutions(id) ON DELETE RESTRICT,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE RESTRICT,
    source_order_id uuid NULL
        REFERENCES public.marketplace_course_orders(id) ON DELETE RESTRICT,
    entry_type text NOT NULL
        CHECK (entry_type IN ('course_revenue', 'refund', 'expense', 'payout', 'adjustment')),
    direction text NOT NULL CHECK (direction IN ('credit', 'debit')),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 8 AND 128),
    description text NOT NULL CHECK (length(btrim(description)) BETWEEN 2 AND 500),
    external_reference text NULL CHECK (external_reference IS NULL OR length(btrim(external_reference)) <= 200),
    actor_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    reversal_of_entry_id uuid NULL
        REFERENCES public.institution_finance_ledger_entries(id) ON DELETE RESTRICT,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_institution_finance_order_source
        CHECK (
            (entry_type IN ('course_revenue', 'refund')
                AND source_order_id IS NOT NULL AND academy_id IS NOT NULL)
            OR
            (entry_type IN ('expense', 'payout', 'adjustment')
                AND source_order_id IS NULL)
        ),
    CONSTRAINT ck_institution_finance_reversal_type
        CHECK (reversal_of_entry_id IS NULL OR entry_type = 'adjustment'),
    CONSTRAINT ck_institution_finance_revenue_direction
        CHECK (
            (entry_type = 'course_revenue' AND direction = 'credit')
            OR (entry_type IN ('refund', 'expense', 'payout') AND direction = 'debit')
            OR entry_type = 'adjustment'
        ),
    UNIQUE (institution_id, idempotency_key)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_course_revenue_order
    ON public.institution_finance_ledger_entries(source_order_id)
    WHERE entry_type = 'course_revenue';

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_date
    ON public.institution_finance_ledger_entries(institution_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_scope_currency
    ON public.institution_finance_ledger_entries(institution_id, currency_code, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_institution_finance_ledger_source_order
    ON public.institution_finance_ledger_entries(institution_id, source_order_id)
    WHERE source_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_institution_finance_single_reversal
    ON public.institution_finance_ledger_entries(reversal_of_entry_id)
    WHERE reversal_of_entry_id IS NOT NULL;

-- Status is derived rather than mutated: a posted entry becomes "reversed"
-- only when an immutable compensating entry points back to it.
CREATE OR REPLACE VIEW public.institution_finance_ledger_entries_with_status AS
SELECT entry.*,
       CASE WHEN EXISTS (
           SELECT 1
           FROM public.institution_finance_ledger_entries reversal
           WHERE reversal.reversal_of_entry_id = entry.id
       ) THEN 'reversed' ELSE 'posted' END AS status
FROM public.institution_finance_ledger_entries entry;

CREATE OR REPLACE FUNCTION public.reject_institution_finance_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    RAISE EXCEPTION 'institution finance ledger entries are immutable'
        USING ERRCODE = '55000';
END;
$function$;

DROP TRIGGER IF EXISTS trg_institution_finance_ledger_immutable
    ON public.institution_finance_ledger_entries;
CREATE TRIGGER trg_institution_finance_ledger_immutable
    BEFORE UPDATE OR DELETE ON public.institution_finance_ledger_entries
    FOR EACH ROW EXECUTE FUNCTION public.reject_institution_finance_ledger_mutation();

-- New course payments are attributed to the institution linked to the academy
-- at settlement time. Historical paid orders are intentionally not backfilled:
-- a later academy link must not silently reassign past revenue.
CREATE OR REPLACE FUNCTION public.record_institution_course_revenue()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    linked_institution_id uuid;
    ledger_entry_id uuid := gen_random_uuid();
BEGIN
    IF NEW.status <> 'paid' OR OLD.status = 'paid' THEN
        RETURN NEW;
    END IF;

    SELECT ia.institution_id
      INTO linked_institution_id
      FROM public.institution_academies ia
     WHERE ia.academy_id = NEW.academy_id;

    IF linked_institution_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.institution_finance_ledger_entries
        (id, institution_id, academy_id, source_order_id, entry_type, direction,
         currency_code, amount_minor, idempotency_key, description, metadata)
    VALUES
        (ledger_entry_id, linked_institution_id, NEW.academy_id, NEW.id,
         'course_revenue', 'credit', NEW.currency_code, NEW.total_minor,
         'course-order:' || NEW.id::text || ':revenue',
         'Settled course order ' || NEW.id::text,
         jsonb_build_object('source', 'marketplace_course_orders', 'order_status', NEW.status))
    ON CONFLICT (institution_id, idempotency_key) DO NOTHING;

    IF FOUND THEN
        INSERT INTO public.institution_audit_events
            (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
        VALUES
            (gen_random_uuid(), linked_institution_id, NULL,
             'institution.finance.course_revenue_recorded', 'finance_ledger_entry',
             ledger_entry_id::text,
             jsonb_build_object('academyId', NEW.academy_id, 'orderId', NEW.id,
                                'currencyCode', NEW.currency_code, 'amountMinor', NEW.total_minor));
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_marketplace_order_institution_revenue
    ON public.marketplace_course_orders;
CREATE TRIGGER trg_marketplace_order_institution_revenue
    AFTER UPDATE OF status ON public.marketplace_course_orders
    FOR EACH ROW
    WHEN (NEW.status = 'paid' AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION public.record_institution_course_revenue();

COMMIT;
