-- Student wallets use an immutable, balanced transaction ledger.
-- Wallet debits and course settlement are committed in the same PostgreSQL transaction.
BEGIN;

CREATE TABLE IF NOT EXISTS public.student_wallet_accounts (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    balance_minor bigint NOT NULL DEFAULT 0 CHECK (balance_minor >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, currency_code),
    UNIQUE (id, user_id, currency_code)
);

CREATE TABLE IF NOT EXISTS public.student_wallet_transactions (
    id uuid PRIMARY KEY,
    account_id uuid NOT NULL,
    user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    entry_type text NOT NULL CHECK (entry_type IN ('credit', 'debit')),
    source text NOT NULL CHECK (source IN ('admin_credit', 'course_purchase')),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    balance_after_minor bigint NOT NULL CHECK (balance_after_minor >= 0),
    idempotency_key text NOT NULL CHECK (length(btrim(idempotency_key)) BETWEEN 8 AND 128),
    related_order_id uuid NULL REFERENCES public.marketplace_course_orders(id) ON DELETE RESTRICT,
    note text NOT NULL CHECK (length(btrim(note)) BETWEEN 2 AND 500),
    external_reference text NULL CHECK (external_reference IS NULL OR length(btrim(external_reference)) <= 200),
    actor_user_id uuid NOT NULL REFERENCES public.academy_users(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT fk_student_wallet_transaction_account
        FOREIGN KEY (account_id, user_id, currency_code)
        REFERENCES public.student_wallet_accounts(id, user_id, currency_code)
        ON DELETE RESTRICT,
    CONSTRAINT ck_student_wallet_transaction_source
        CHECK (
            (entry_type = 'credit' AND source = 'admin_credit' AND related_order_id IS NULL)
            OR
            (entry_type = 'debit' AND source = 'course_purchase' AND related_order_id IS NOT NULL)
        ),
    CONSTRAINT uq_student_wallet_transaction_user_source_idempotency
        UNIQUE (user_id, source, idempotency_key)
);

CREATE INDEX IF NOT EXISTS ix_student_wallet_accounts_user
    ON public.student_wallet_accounts(user_id, currency_code);

CREATE INDEX IF NOT EXISTS ix_student_wallet_transactions_user_date
    ON public.student_wallet_transactions(user_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_student_wallet_transactions_account_date
    ON public.student_wallet_transactions(account_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS ix_student_wallet_transactions_order
    ON public.student_wallet_transactions(related_order_id)
    WHERE related_order_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.reject_student_wallet_transaction_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
    RAISE EXCEPTION 'student wallet transactions are immutable'
        USING ERRCODE = '55000',
              CONSTRAINT = 'ck_student_wallet_transactions_immutable';
END;
$function$;

DROP TRIGGER IF EXISTS trg_student_wallet_transactions_immutable
    ON public.student_wallet_transactions;

CREATE TRIGGER trg_student_wallet_transactions_immutable
    BEFORE UPDATE OR DELETE ON public.student_wallet_transactions
    FOR EACH ROW
    EXECUTE FUNCTION public.reject_student_wallet_transaction_mutation();

COMMIT;
