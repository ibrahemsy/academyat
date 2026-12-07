using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformSubscriptionSchemaTests
{
    private static string ReadMigration()
    {
        var path = Path.Combine(
            AppContext.BaseDirectory,
            "Migrations",
            "20261211_platform_subscription_entitlements.sql");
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
