-- Platform subscriptions and plan entitlements.
-- Additive schema only: provider events and subscription changes are applied by the API,
-- never by trusting client-supplied entitlement claims.
BEGIN;

CREATE TABLE IF NOT EXISTS platform_subscription_entitlements (
    id uuid PRIMARY KEY,
    plan_id uuid NOT NULL REFERENCES platform_subscription_plans(id) ON DELETE CASCADE,
    entitlement_key text NOT NULL,
    enabled boolean NOT NULL DEFAULT true,
    quota_value bigint,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_platform_entitlement_key
        CHECK (entitlement_key = lower(entitlement_key)
           AND entitlement_key ~ '^[a-z][a-z0-9_.-]{1,95}$'),
    CONSTRAINT ck_platform_entitlement_quota
        CHECK (quota_value IS NULL OR quota_value >= 0),
    UNIQUE (plan_id, entitlement_key)
);

CREATE TABLE IF NOT EXISTS platform_user_subscriptions (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
    plan_id uuid NOT NULL REFERENCES platform_subscription_plans(id) ON DELETE RESTRICT,
    provider text NOT NULL CHECK (provider IN ('web','google_play','apple_app_store','local_provider')),
    provider_customer_id text,
    provider_subscription_id text,
    status text NOT NULL DEFAULT 'pending'
      CHECK (status IN ('pending','trialing','active','past_due','paused','cancelled','expired','incomplete')),
    currency_code char(3) NOT NULL,
    amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
    current_period_start timestamptz,
    current_period_end timestamptz,
    trial_ends_at timestamptz,
    cancel_at_period_end boolean NOT NULL DEFAULT false,
    cancelled_at timestamptz,
    ended_at timestamptz,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_platform_subscription_currency
      CHECK (currency_code = upper(currency_code)),
    CONSTRAINT ck_platform_subscription_period
      CHECK (current_period_end IS NULL OR current_period_start IS NULL
         OR current_period_end > current_period_start),
    CONSTRAINT ck_platform_subscription_cancel_time
      CHECK (cancel_at_period_end = false OR status IN ('trialing','active','past_due')),
    UNIQUE (provider, provider_subscription_id)
);

-- A user may have only one entitlement-bearing platform subscription at a time.
CREATE UNIQUE INDEX IF NOT EXISTS ux_platform_user_subscription_current
    ON platform_user_subscriptions(user_id)
    WHERE status IN ('trialing','active','past_due');

CREATE INDEX IF NOT EXISTS ix_platform_user_subscriptions_user_history
    ON platform_user_subscriptions(user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_platform_user_subscriptions_expiry
    ON platform_user_subscriptions(status, current_period_end)
    WHERE status IN ('trialing','active','past_due');

CREATE TABLE IF NOT EXISTS platform_subscription_event_receipts (
    id uuid PRIMARY KEY,
    provider text NOT NULL CHECK (provider IN ('web','google_play','apple_app_store','local_provider')),
    provider_event_id text NOT NULL,
    event_type text NOT NULL,
    subscription_id uuid REFERENCES platform_user_subscriptions(id) ON DELETE SET NULL,
    payload_hash char(64) NOT NULL,
    processed_at timestamptz,
    processing_error_code text,
    received_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (provider, provider_event_id),
    CHECK (payload_hash ~ '^[0-9a-f]{64}$')
);

CREATE INDEX IF NOT EXISTS ix_platform_subscription_events_pending
    ON platform_subscription_event_receipts(received_at)
    WHERE processed_at IS NULL;

COMMIT;
