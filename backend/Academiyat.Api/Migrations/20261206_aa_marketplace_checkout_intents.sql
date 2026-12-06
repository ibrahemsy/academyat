-- Persist server-created checkout intents so signed webhook payloads
-- cannot invent learner, creator, product, currency, or amount attribution.
BEGIN;

CREATE TABLE IF NOT EXISTS marketplace_checkout_intents (
    id uuid PRIMARY KEY,
    learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    creator_profile_id uuid NOT NULL REFERENCES creator_workspaces(id) ON DELETE RESTRICT,
    provider_key text NOT NULL,
    idempotency_key text NOT NULL UNIQUE,
    currency_code char(3) NOT NULL,
    gross_amount_minor bigint NOT NULL CHECK (gross_amount_minor > 0),
    product_type text NOT NULL CHECK (product_type IN ('course','subscription','live_session','digital_resource')),
    country_code char(2),
    description text,
    status text NOT NULL DEFAULT 'created'
      CHECK (status IN ('created','captured','failed','cancelled')),
    provider_session_id text,
    provider_transaction_id text,
    payment_transaction_id uuid REFERENCES marketplace_payment_transactions(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (currency_code = upper(currency_code)),
    CHECK (country_code IS NULL OR country_code = upper(country_code))
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_marketplace_checkout_provider_transaction
    ON marketplace_checkout_intents(provider_key, provider_transaction_id)
    WHERE provider_transaction_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_marketplace_checkout_provider_session
    ON marketplace_checkout_intents(provider_key, provider_session_id)
    WHERE provider_session_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_marketplace_checkout_intents_learner
    ON marketplace_checkout_intents(learner_user_id, created_at DESC);

COMMIT;
