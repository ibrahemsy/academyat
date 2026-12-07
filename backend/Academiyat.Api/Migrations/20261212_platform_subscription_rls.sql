-- Subscription data is backend-owned. Browser clients must not read or mutate
-- subscription records or provider webhook receipts directly through Supabase APIs.
-- The trusted backend database role remains able to access these tables; do not
-- FORCE ROW LEVEL SECURITY here unless the backend role is explicitly provisioned
-- with the required policies or BYPASSRLS capability.
BEGIN;

ALTER TABLE platform_subscription_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform_user_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform_subscription_event_receipts ENABLE ROW LEVEL SECURITY;

COMMIT;
