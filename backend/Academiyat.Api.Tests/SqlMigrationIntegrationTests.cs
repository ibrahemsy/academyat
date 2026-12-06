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
                '20261206_z_creator_marketplace_billing',
                '20261206_zzzz_creator_payout_reservation_indexes',
                '20261207_educator_profile_review_queue'
            );
            """, connection))
        {
            var appliedCount = Convert.ToInt64(await history.ExecuteScalarAsync());
            Assert.Equal(3L, appliedCount);
        }

        await using (var payoutIndexes = new NpgsqlCommand("""
            SELECT to_regclass('public.ix_creator_payout_requests_reservations') IS NOT NULL
               AND to_regclass('public.ix_commission_entries_available_balance') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await payoutIndexes.ExecuteScalarAsync() ?? false));
        }

        await using (var educatorQueueIndex = new NpgsqlCommand("""
            SELECT to_regclass('public.ix_educator_profiles_review_queue') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await educatorQueueIndex.ExecuteScalarAsync() ?? false));
        }

        await using (var workspace = new NpgsqlCommand("""
            SELECT to_regclass('public.creator_workspaces') IS NOT NULL
               AND to_regclass('public.educator_profiles') IS NOT NULL;
            """, connection))
        {
            Assert.True((bool)(await workspace.ExecuteScalarAsync() ?? false));
        }
    }
}
