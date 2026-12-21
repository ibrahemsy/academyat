using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EducatorAffiliationAuditIntegrationTests
{
    [Fact]
    public async Task ChangeStatusAsync_CommitsLifecycleChangeAndAuditEventTogether()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING");
        if (string.IsNullOrWhiteSpace(connectionString))
            return; // PostgreSQL integration coverage is enabled in CI.

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);

        var actorId = Guid.NewGuid();
        var educatorId = Guid.NewGuid();
        var affiliationId = Guid.NewGuid();
        var academyId = $"audit-test-{Guid.NewGuid():N}";
        var actorEmail = $"audit-actor-{actorId:N}@example.test";
        var educatorEmail = $"audit-educator-{educatorId:N}@example.test";

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        try
        {
            await using (var connection = await dataSource.OpenConnectionAsync())
            await using (var seed = new NpgsqlCommand("""
                INSERT INTO academy_users
                    (id, email, normalized_email, password_hash, global_role, email_confirmed)
                VALUES
                    (@actor_id, @actor_email, @actor_email, 'integration-test-hash', 'super_admin', true),
                    (@educator_id, @educator_email, @educator_email, 'integration-test-hash', 'student', true);

                INSERT INTO academies (id, display_name, status)
                VALUES (@academy_id, '{"ar":"أكاديمية اختبار التدقيق","en":"Audit test academy"}'::jsonb, 'active');

                INSERT INTO educator_profiles (user_id, display_name, status)
                VALUES (@educator_id, 'Audit test educator', 'published');

                INSERT INTO educator_affiliations
                    (id, user_id, academy_id, role, status, approved_by, approved_at, starts_at)
                VALUES
                    (@affiliation_id, @educator_id, @academy_id, 'teacher', 'active',
                     @actor_id, now(), now());
                """, connection))
            {
                seed.Parameters.AddWithValue("actor_id", actorId);
                seed.Parameters.AddWithValue("actor_email", actorEmail);
                seed.Parameters.AddWithValue("educator_id", educatorId);
                seed.Parameters.AddWithValue("educator_email", educatorEmail);
                seed.Parameters.AddWithValue("academy_id", academyId);
                seed.Parameters.AddWithValue("affiliation_id", affiliationId);
                await seed.ExecuteNonQueryAsync();
            }

            await using var affiliations = new EducatorAffiliationManagementStore(
                configuration, NullLogger<EducatorAffiliationManagementStore>.Instance);
            var error = await affiliations.ChangeStatusAsync(
                actorId, affiliationId, "suspended", CancellationToken.None);

            Assert.Null(error);

            await using var verifyConnection = await dataSource.OpenConnectionAsync();
            await using var verify = new NpgsqlCommand("""
                SELECT a.status, e.action, e.academy_id, e.actor_user_id,
                       e.resource_id, e.metadata ->> 'status'
                FROM educator_affiliations a
                INNER JOIN academy_audit_events e
                    ON e.resource_type = 'educator_affiliation'
                   AND e.resource_id = a.id::text
                WHERE a.id = @affiliation_id
                  AND e.action = 'educator.affiliation_status_changed';
                """, verifyConnection);
            verify.Parameters.AddWithValue("affiliation_id", affiliationId);

            await using var reader = await verify.ExecuteReaderAsync();
            Assert.True(await reader.ReadAsync(), "Expected an audit event for the affiliation change.");
            Assert.Equal("suspended", reader.GetString(0));
            Assert.Equal("educator.affiliation_status_changed", reader.GetString(1));
            Assert.Equal(academyId, reader.GetString(2));
            Assert.Equal(actorId, reader.GetGuid(3));
            Assert.Equal(affiliationId.ToString("D"), reader.GetString(4));
            Assert.Equal("suspended", reader.GetString(5));
            Assert.False(await reader.ReadAsync(), "Exactly one audit event should be written.");
        }
        finally
        {
            await using var cleanupConnection = await dataSource.OpenConnectionAsync();
            await using var cleanup = new NpgsqlCommand("""
                DELETE FROM academy_audit_events
                WHERE resource_type = 'educator_affiliation'
                  AND resource_id = @affiliation_id;

                DELETE FROM academies WHERE id = @academy_id;
                DELETE FROM academy_users WHERE id IN (@actor_id, @educator_id);
                """, cleanupConnection);
            cleanup.Parameters.AddWithValue("affiliation_id", affiliationId.ToString("D"));
            cleanup.Parameters.AddWithValue("academy_id", academyId);
            cleanup.Parameters.AddWithValue("actor_id", actorId);
            cleanup.Parameters.AddWithValue("educator_id", educatorId);
            await cleanup.ExecuteNonQueryAsync();
        }
    }
}
