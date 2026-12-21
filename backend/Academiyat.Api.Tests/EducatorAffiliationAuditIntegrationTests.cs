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
        var successfulAffiliationId = Guid.NewGuid();
        var rejectedAuditAffiliationId = Guid.NewGuid();
        var missingActorId = Guid.NewGuid();
        var academyId = $"audit-test-{Guid.NewGuid():N}";
        var actorEmail = $"audit-actor-{actorId:N}@example.test";
        var educatorEmail = $"audit-educator-{educatorId:N}@example.test";

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        try
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await ExecuteAsync(connection, """
                INSERT INTO academy_users
                    (id, email, normalized_email, password_hash, global_role, email_confirmed)
                VALUES
                    (@id, @email, @email, 'integration-test-hash', 'super_admin', true);
                """, ("id", actorId), ("email", actorEmail));
            await ExecuteAsync(connection, """
                INSERT INTO academy_users
                    (id, email, normalized_email, password_hash, global_role, email_confirmed)
                VALUES
                    (@id, @email, @email, 'integration-test-hash', 'student', true);
                """, ("id", educatorId), ("email", educatorEmail));
            await ExecuteAsync(connection, """
                INSERT INTO academies (id, display_name, status)
                VALUES (@id, '{"ar":"أكاديمية اختبار التدقيق","en":"Audit test academy"}'::jsonb, 'active');
                """, ("id", academyId));
            await ExecuteAsync(connection, """
                INSERT INTO educator_profiles (user_id, display_name, status)
                VALUES (@id, 'Audit test educator', 'published');
                """, ("id", educatorId));
            await ExecuteAsync(connection, """
                INSERT INTO educator_affiliations
                    (id, user_id, academy_id, role, status, approved_by, approved_at, starts_at)
                VALUES
                    (@teacher_id, @educator_id, @academy_id, 'teacher', 'active', @actor_id, now(), now()),
                    (@trainer_id, @educator_id, @academy_id, 'trainer', 'active', @actor_id, now(), now());
                """,
                ("teacher_id", successfulAffiliationId),
                ("trainer_id", rejectedAuditAffiliationId),
                ("educator_id", educatorId),
                ("academy_id", academyId),
                ("actor_id", actorId));

            await using var affiliations = new EducatorAffiliationManagementStore(
                configuration, NullLogger<EducatorAffiliationManagementStore>.Instance);

            var error = await affiliations.ChangeStatusAsync(
                actorId, successfulAffiliationId, "suspended", CancellationToken.None);
            Assert.Null(error);

            await using (var verifyConnection = await dataSource.OpenConnectionAsync())
            await using (var verify = new NpgsqlCommand("""
                SELECT a.status, e.action, e.academy_id, e.actor_user_id,
                       e.resource_id, e.metadata ->> 'status'
                FROM educator_affiliations a
                INNER JOIN academy_audit_events e
                    ON e.resource_type = 'educator_affiliation'
                   AND e.resource_id = a.id::text
                WHERE a.id = @affiliation_id
                  AND e.action = 'educator.affiliation_status_changed';
                """, verifyConnection))
            {
                verify.Parameters.AddWithValue("affiliation_id", successfulAffiliationId);
                await using var reader = await verify.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync(), "Expected an audit event for the affiliation change.");
                Assert.Equal("suspended", reader.GetString(0));
                Assert.Equal("educator.affiliation_status_changed", reader.GetString(1));
                Assert.Equal(academyId, reader.GetString(2));
                Assert.Equal(actorId, reader.GetGuid(3));
                Assert.Equal(successfulAffiliationId.ToString("D"), reader.GetString(4));
                Assert.Equal("suspended", reader.GetString(5));
                Assert.False(await reader.ReadAsync(), "Exactly one audit event should be written.");
            }

            // The affiliation update itself has no FK to the actor. The audit
            // insert does. A missing actor therefore proves the status update
            // is rolled back when its audit write cannot be committed.
            await Assert.ThrowsAsync<PostgresException>(() =>
                affiliations.ChangeStatusAsync(
                    missingActorId, rejectedAuditAffiliationId, "suspended", CancellationToken.None));

            await using (var verifyRollbackConnection = await dataSource.OpenConnectionAsync())
            await using (var verifyRollback = new NpgsqlCommand("""
                SELECT a.status,
                       (SELECT count(*)
                        FROM academy_audit_events e
                        WHERE e.resource_type = 'educator_affiliation'
                          AND e.resource_id = a.id::text
                          AND e.action = 'educator.affiliation_status_changed')
                FROM educator_affiliations a
                WHERE a.id = @affiliation_id;
                """, verifyRollbackConnection))
            {
                verifyRollback.Parameters.AddWithValue("affiliation_id", rejectedAuditAffiliationId);
                await using var reader = await verifyRollback.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal("active", reader.GetString(0));
                Assert.Equal(0L, reader.GetInt64(1));
            }
        }
        finally
        {
            await using var cleanupConnection = await dataSource.OpenConnectionAsync();
            await ExecuteAsync(cleanupConnection, """
                DELETE FROM academy_audit_events
                WHERE resource_type = 'educator_affiliation'
                  AND resource_id IN (@teacher_id, @trainer_id);
                """,
                ("teacher_id", successfulAffiliationId.ToString("D")),
                ("trainer_id", rejectedAuditAffiliationId.ToString("D")));
            await ExecuteAsync(cleanupConnection,
                "DELETE FROM academies WHERE id = @id;", ("id", academyId));
            await ExecuteAsync(cleanupConnection,
                "DELETE FROM academy_users WHERE id = @id;", ("id", actorId));
            await ExecuteAsync(cleanupConnection,
                "DELETE FROM academy_users WHERE id = @id;", ("id", educatorId));
        }
    }

    private static async Task ExecuteAsync(
        NpgsqlConnection connection,
        string sql,
        params (string Name, object Value)[] parameters)
    {
        await using var command = new NpgsqlCommand(sql, connection);
        foreach (var (name, value) in parameters)
            command.Parameters.AddWithValue(name, value);
        await command.ExecuteNonQueryAsync();
    }
}
