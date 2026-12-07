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
}
