-- Atomic usage accounting for quota-limited platform entitlements.
-- The API performs consumption in a transaction while locking the owning subscription.
BEGIN;

CREATE TABLE IF NOT EXISTS platform_subscription_entitlement_usage (
    id uuid PRIMARY KEY,
    subscription_id uuid NOT NULL
        REFERENCES platform_user_subscriptions(id) ON DELETE CASCADE,
    entitlement_key text NOT NULL,
    period_start timestamptz NOT NULL,
    period_end timestamptz NOT NULL,
    used_units bigint NOT NULL CHECK (used_units >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_platform_entitlement_usage_period
        CHECK (period_end > period_start),
    CONSTRAINT ck_platform_entitlement_usage_key
        CHECK (entitlement_key = lower(entitlement_key)
           AND entitlement_key ~ '^[a-z][a-z0-9_.-]{1,95}$'),
    UNIQUE (subscription_id, entitlement_key, period_start, period_end)
);

CREATE INDEX IF NOT EXISTS ix_platform_entitlement_usage_subscription
    ON platform_subscription_entitlement_usage(subscription_id, entitlement_key);

ALTER TABLE platform_subscription_entitlement_usage
    ENABLE ROW LEVEL SECURITY;

COMMIT;
