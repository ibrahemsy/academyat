-- Support bounded periodic expiry of due subscriptions and abandoned checkout intents.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_platform_subscription_checkout_created_expiry
    ON platform_subscription_checkout_intents(created_at, id)
    WHERE status = 'created';

COMMIT;
