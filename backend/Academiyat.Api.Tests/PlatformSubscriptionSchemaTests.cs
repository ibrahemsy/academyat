using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformSubscriptionSchemaTests
{
    private static string ReadMigration(string fileName = "20261211_platform_subscription_entitlements.sql")
    {
        var path = Path.Combine(
            AppContext.BaseDirectory,
            "Migrations",
            fileName);
        return File.ReadAllText(path);
    }

    [Fact]
    public void MigrationDefinesPlanEntitlementsWithUniqueKeysAndNonNegativeQuotas()
    {
        var sql = ReadMigration();

        Assert.Contains("CREATE TABLE IF NOT EXISTS platform_subscription_entitlements", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("UNIQUE (plan_id, entitlement_key)", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("quota_value >= 0", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES platform_subscription_plans(id) ON DELETE CASCADE", sql,
            StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void MigrationDefinesProviderBackedUserSubscriptionLifecycle()
    {
        var sql = ReadMigration();

        Assert.Contains("CREATE TABLE IF NOT EXISTS platform_user_subscriptions", sql,
            StringComparison.OrdinalIgnoreCase);
        foreach (var status in new[]
        {
            "'pending'", "'trialing'", "'active'", "'past_due'",
            "'paused'", "'cancelled'", "'expired'", "'incomplete'"
        })
        {
            Assert.Contains(status, sql, StringComparison.OrdinalIgnoreCase);
        }

        Assert.Contains("UNIQUE (provider, provider_subscription_id)", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ux_platform_user_subscription_current", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("WHERE status IN ('trialing','active','past_due')", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("current_period_end > current_period_start", sql,
            StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void MigrationMakesProviderSubscriptionEventsIdempotent()
    {
        var sql = ReadMigration();

        Assert.Contains("CREATE TABLE IF NOT EXISTS platform_subscription_event_receipts", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("UNIQUE (provider, provider_event_id)", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("payload_hash ~ '^[0-9a-f]{64}$'", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("processed_at timestamptz", sql,
            StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void SubscriptionTablesAreProtectedFromDirectSupabaseClientAccess()
    {
        var sql = ReadMigration("20261212_platform_subscription_rls.sql");

        Assert.StartsWith("BEGIN;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.EndsWith("COMMIT;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        foreach (var table in new[]
        {
            "platform_subscription_entitlements",
            "platform_user_subscriptions",
            "platform_subscription_event_receipts"
        })
        {
            Assert.Contains(
                $"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;",
                sql,
                StringComparison.OrdinalIgnoreCase);
        }

        Assert.DoesNotContain("CREATE POLICY", sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("FORCE ROW LEVEL SECURITY", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void MigrationIsTransactionalAndAdditive()
    {
        var sql = ReadMigration().Trim();

        Assert.StartsWith("BEGIN;", sql, StringComparison.OrdinalIgnoreCase);
        Assert.EndsWith("COMMIT;", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CREATE TABLE IF NOT EXISTS", sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("DROP TABLE", sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("TRUNCATE", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void SubscriptionSchemaConstrainsProviderAndCancellationState()
    {
        var sql = ReadMigration();

        Assert.Contains("provider IN ('web','google_play','apple_app_store','local_provider')",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("cancel_at_period_end = false OR status IN ('trialing','active','past_due')",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("amount_minor bigint NOT NULL CHECK (amount_minor >= 0)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("currency_code = upper(currency_code)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ON DELETE RESTRICT", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void EventReceiptSchemaRetainsRetryableFailuresAndPendingWorkIndex()
    {
        var sql = ReadMigration();

        Assert.Contains("processing_error_code text", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("received_at timestamptz NOT NULL DEFAULT now()", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ix_platform_subscription_events_pending", sql,
            StringComparison.OrdinalIgnoreCase);
        Assert.Contains("WHERE processed_at IS NULL", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES platform_user_subscriptions(id) ON DELETE SET NULL",
            sql, StringComparison.OrdinalIgnoreCase);
    }


    [Fact]
    public void EntitlementUsageLedgerIsTransactionalQuotaSafeAndProtectedByRls()
    {
        var sql = ReadMigration("20261213_platform_subscription_entitlement_usage.sql");

        Assert.StartsWith("BEGIN;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.EndsWith("COMMIT;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CREATE TABLE IF NOT EXISTS platform_subscription_entitlement_usage",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES platform_user_subscriptions(id) ON DELETE CASCADE",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("UNIQUE (subscription_id, entitlement_key, period_start, period_end)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("used_units bigint NOT NULL CHECK (used_units >= 0)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CHECK (period_end > period_start)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ALTER TABLE platform_subscription_entitlement_usage ENABLE ROW LEVEL SECURITY",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("DROP TABLE", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void PlatformSubscriptionCheckoutIntentIsServerPricedIdempotentAndRlsProtected()
    {
        var sql = ReadMigration("20261214_platform_subscription_checkout_intents.sql");

        Assert.StartsWith("BEGIN;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.EndsWith("COMMIT;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CREATE TABLE IF NOT EXISTS platform_subscription_checkout_intents",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES academy_users(id) ON DELETE RESTRICT",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES platform_subscription_plans(id) ON DELETE RESTRICT",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES platform_prices(id) ON DELETE RESTRICT",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("idempotency_key varchar(128) NOT NULL UNIQUE",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ux_platform_subscription_checkout_provider_session",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ux_platform_subscription_checkout_provider_tx",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CHECK (status IN ('created', 'captured', 'failed', 'cancelled', 'expired'))",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("amount_minor bigint NOT NULL CHECK (amount_minor > 0)",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ALTER TABLE platform_subscription_checkout_intents ENABLE ROW LEVEL SECURITY",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("DROP TABLE", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void CheckoutExpiryMigrationAddsOnlyThePendingIntentIndex()
    {
        var sql = ReadMigration("20261215_platform_subscription_expiry_index.sql");

        Assert.StartsWith("BEGIN;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.EndsWith("COMMIT;", sql.Trim(), StringComparison.OrdinalIgnoreCase);
        Assert.Contains("ix_platform_subscription_checkout_created_expiry",
            sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("WHERE status = 'created'", sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("DROP TABLE", sql, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("DELETE FROM", sql, StringComparison.OrdinalIgnoreCase);
    }
}
