-- Independent checkout intents for platform subscriptions.
-- A platform subscription purchase has no creator/course attribution.
BEGIN;
CREATE TABLE IF NOT EXISTS platform_subscription_checkout_intents (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    plan_id uuid NOT NULL REFERENCES platform_subscription_plans(id) ON DELETE RESTRICT,
    price_id uuid NOT NULL REFERENCES platform_prices(id) ON DELETE RESTRICT,
    provider_key varchar(64) NOT NULL CHECK (provider_key IN ('web','google_play','apple_app_store','local_provider')),
    idempotency_key varchar(128) NOT NULL UNIQUE,
    country_code char(2),
    currency_code char(3) NOT NULL,
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    status varchar(16) NOT NULL DEFAULT 'created'
        CHECK (status IN ('created', 'captured', 'failed', 'cancelled', 'expired')),
    provider_session_id varchar(256),
    provider_transaction_id varchar(256),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (currency_code = upper(currency_code)),
    CHECK (country_code IS NULL OR country_code = upper(country_code))
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_platform_subscription_checkout_provider_session
    ON platform_subscription_checkout_intents(provider_key, provider_session_id)
    WHERE provider_session_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_platform_subscription_checkout_user_created
    ON platform_subscription_checkout_intents(user_id, created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS ux_platform_subscription_checkout_provider_tx
    ON platform_subscription_checkout_intents(provider_key, provider_transaction_id)
    WHERE provider_transaction_id IS NOT NULL;

ALTER TABLE platform_subscription_checkout_intents ENABLE ROW LEVEL SECURITY;

COMMIT;
