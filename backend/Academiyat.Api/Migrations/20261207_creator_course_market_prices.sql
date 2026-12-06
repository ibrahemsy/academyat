BEGIN;

ALTER TABLE marketplace_checkout_intents
    ADD COLUMN IF NOT EXISTS course_id uuid REFERENCES creator_courses(id) ON DELETE RESTRICT;

CREATE TABLE IF NOT EXISTS creator_course_prices (
    id uuid PRIMARY KEY,
    course_id uuid NOT NULL REFERENCES creator_courses(id) ON DELETE CASCADE,
    creator_workspace_id uuid NOT NULL REFERENCES creator_workspaces(id) ON DELETE CASCADE,
    country_code char(2) NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (course_id, country_code, currency_code)
);

CREATE INDEX IF NOT EXISTS ix_creator_course_prices_market
    ON creator_course_prices(country_code, currency_code, course_id)
    WHERE is_active = true;

COMMIT;
