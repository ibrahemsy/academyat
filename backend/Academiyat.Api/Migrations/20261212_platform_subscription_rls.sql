-- Subscription data is backend-owned. Browser clients must not read or mutate
-- subscription records or provider webhook receipts directly through Supabase APIs.
-- The trusted backend database role must remain the table owner or be explicitly
-- provisioned with the required policies or BYPASSRLS capability before rollout.
BEGIN;

ALTER TABLE platform_subscription_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform_user_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform_subscription_event_receipts ENABLE ROW LEVEL SECURITY;

COMMIT;
