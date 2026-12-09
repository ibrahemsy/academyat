using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class SqlMigrationIntegrationTests
{
    [Fact]
    public async Task InitializeAsync_AppliesVersionedMigrationsExactlyOnce()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING");
        if (string.IsNullOrWhiteSpace(connectionString))
            return; // The PostgreSQL-backed test is enabled in CI; local unit tests remain self-contained.

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;

        await using (var store = new IdentityStore(configuration, NullLogger<IdentityStore>.Instance))
        {
            await store.InitializeAsync(configuration);
            await store.InitializeAsync(configuration);
        }

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using var connection = await dataSource.OpenConnectionAsync();

        await using (var history = new NpgsqlCommand("""
            SELECT count(*)
            FROM public.academiyat_schema_migrations
            WHERE version IN (
                '20261206_educator_lifecycle',
                '20261206_z_creator_marketplace_billing'
            );
            """, connection))
        {
            var appliedCount = Convert.ToInt64(await history.ExecuteScalarAsync());
            Assert.Equal(2L, appliedCount);
        }

        await using (var workspace = new NpgsqlCommand("""
            SELECT to_regclass('public.creator_workspaces') IS NOT NULL
               AND to_regclass('public.educator_profiles') IS NOT NULL
               AND to_regclass('public.marketplace_commission_rules') IS NOT NULL
               AND to_regclass('public.creator_payout_allocations') IS NOT NULL
               AND to_regclass('public.marketplace_refund_records') IS NOT NULL
               AND to_regclass('public.marketplace_commission_refund_adjustments') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await workspace.ExecuteScalarAsync() ?? false));
        }
    }
}
