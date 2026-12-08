-- Authoritative, versioned course prices.
-- Checkout must read the active price from this table; never trust client-submitted amounts.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_course_prices (
    id uuid PRIMARY KEY,
    academy_id text NOT NULL,
    course_id text NOT NULL,
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
    country_code char(2),
    effective_from timestamptz NOT NULL DEFAULT now(),
    effective_until timestamptz,
    created_by uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    change_reason text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (effective_until IS NULL OR effective_until > effective_from)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_course_price_current
    ON marketplace_course_prices(academy_id, course_id, currency_code, COALESCE(country_code, ''))
    WHERE effective_until IS NULL;

CREATE INDEX IF NOT EXISTS ix_course_price_lookup
    ON marketplace_course_prices(academy_id, course_id, currency_code, country_code, effective_from DESC);

CREATE TABLE IF NOT EXISTS marketplace_course_price_audit (
    id uuid PRIMARY KEY,
    price_id uuid NOT NULL REFERENCES marketplace_course_prices(id) ON DELETE RESTRICT,
    actor_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    previous_amount_minor bigint,
    new_amount_minor bigint NOT NULL CHECK (new_amount_minor >= 0),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    reason text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

COMMIT;
