using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using NpgsqlTypes;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentDocumentProjectionOutboxTests
{
    [PostgresFact]
    public async Task Document_inserts_atomically_update_heads_and_enqueue_one_projection_event_per_version()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyOne = "projection-outbox-one-" + Guid.NewGuid().ToString("N");
        var academyTwo = "projection-outbox-two-" + Guid.NewGuid().ToString("N");
        var email = $"projection-outbox-{actorId:N}@example.invalid";
        var versionThreeId = Guid.NewGuid();
        var versionOneId = Guid.NewGuid();
        var otherAcademyId = Guid.NewGuid();

        try
        {
            await CreateActorAndAcademiesAsync(
                dataSource, actorId, email, academyOne, academyTwo);

            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                // Deliberately insert version 3 before version 1. A late historical
                // insert must never move the head backwards.
                await InsertDocumentAsync(
                    connection, null, versionThreeId, academyOne, actorId,
                    "course", "course-one", "course-one", 3);
                await InsertDocumentAsync(
                    connection, null, versionOneId, academyOne, actorId,
                    "course", "course-one", "course-one", 1);
                // The same logical key in another academy must have an independent head.
                await InsertDocumentAsync(
                    connection, null, otherAcademyId, academyTwo, actorId,
                    "course", "course-one", "course-one", 2);

                await using var readHead = new NpgsqlCommand("""
                    SELECT current_document_id, current_version, course_id
                    FROM public.academy_content_document_heads
                    WHERE academy_id = @academy
                      AND document_type = 'course'
                      AND document_key = 'course-one';
                    """, connection);
                readHead.Parameters.AddWithValue("academy", academyOne);
                await using var headReader = await readHead.ExecuteReaderAsync();
                Assert.True(await headReader.ReadAsync());
                Assert.Equal(versionThreeId, headReader.GetGuid(0));
                Assert.Equal(3, headReader.GetInt32(1));
                Assert.Equal("course-one", headReader.GetString(2));
                Assert.False(await headReader.ReadAsync());
                await headReader.CloseAsync();

                await using var readCounts = new NpgsqlCommand("""
                    SELECT
                        (SELECT count(*) FROM public.academy_content_document_heads
                         WHERE academy_id IN (@academy_one, @academy_two)),
                        (SELECT count(*) FROM public.academy_content_projection_outbox
                         WHERE academy_id = @academy_one AND status = 'pending'),
                        (SELECT count(*) FROM public.academy_content_projection_outbox
                         WHERE academy_id = @academy_two AND status = 'pending'),
                        (SELECT count(*) FROM public.academy_content_projection_outbox
                         WHERE academy_id = @academy_one
                           AND document_version IN (1, 3));
                    """, connection);
                readCounts.Parameters.AddWithValue("academy_one", academyOne);
                readCounts.Parameters.AddWithValue("academy_two", academyTwo);
                await using var counts = await readCounts.ExecuteReaderAsync();
                Assert.True(await counts.ReadAsync());
                Assert.Equal(2L, counts.GetInt64(0));
                Assert.Equal(2L, counts.GetInt64(1));
                Assert.Equal(1L, counts.GetInt64(2));
                Assert.Equal(2L, counts.GetInt64(3));
            }

            // A document, its head pointer and its projection event share the same
            // PostgreSQL transaction. Rolling back the insert must roll back all three.
            var rolledBackId = Guid.NewGuid();
            await using (var connection = await dataSource.OpenConnectionAsync())
            await using (var transaction = await connection.BeginTransactionAsync())
            {
                await InsertDocumentAsync(
                    connection, transaction, rolledBackId, academyOne, actorId,
                    "lesson", "lesson-rollback", "course-one", 1);
                await transaction.RollbackAsync();
            }

            await using (var verifyConnection = await dataSource.OpenConnectionAsync())
            await using (var verifyRollback = new NpgsqlCommand("""
                SELECT
                    (SELECT count(*) FROM public.academy_content_documents WHERE id = @id),
                    (SELECT count(*) FROM public.academy_content_document_heads
                     WHERE academy_id = @academy AND document_key = 'lesson-rollback'),
                    (SELECT count(*) FROM public.academy_content_projection_outbox WHERE document_id = @id);
                """, verifyConnection))
            {
                verifyRollback.Parameters.AddWithValue("id", rolledBackId);
                verifyRollback.Parameters.AddWithValue("academy", academyOne);
                await using var reader = await verifyRollback.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(0L, reader.GetInt64(0));
                Assert.Equal(0L, reader.GetInt64(1));
                Assert.Equal(0L, reader.GetInt64(2));
            }
        }
        finally
        {
            await using var cleanup = await dataSource.OpenConnectionAsync();
            foreach (var academyId in new[] { academyOne, academyTwo })
            {
                await using var deleteAcademy = new NpgsqlCommand(
                    "DELETE FROM public.academies WHERE id = @academy;", cleanup);
                deleteAcademy.Parameters.AddWithValue("academy", academyId);
                await deleteAcademy.ExecuteNonQueryAsync();
            }

            await using var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", cleanup);
            deleteActor.Parameters.AddWithValue("actor", actorId);
            await deleteActor.ExecuteNonQueryAsync();
        }
    }

    private static async Task CreateActorAndAcademiesAsync(
        NpgsqlDataSource dataSource,
        Guid actorId,
        string email,
        string academyOne,
        string academyTwo)
    {
        await using var connection = await dataSource.OpenConnectionAsync();
        await using (var createActor = new NpgsqlCommand("""
            INSERT INTO public.academy_users
                (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
            VALUES (@id, @email, @normalized, 'integration-test-only', 'academy_admin', true, true);
            """, connection))
        {
            createActor.Parameters.AddWithValue("id", actorId);
            createActor.Parameters.AddWithValue("email", email);
            createActor.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
            await createActor.ExecuteNonQueryAsync();
        }

        foreach (var academyId in new[] { academyOne, academyTwo })
        {
            await using var createAcademy = new NpgsqlCommand("""
                INSERT INTO public.academies
                    (id, display_name, stage, registration_mode, status)
                VALUES (@academy, '{"ar":"اختبار سجل إسقاط المحتوى"}'::jsonb,
                        'professional', 'approval', 'active');
                """, connection);
            createAcademy.Parameters.AddWithValue("academy", academyId);
            await createAcademy.ExecuteNonQueryAsync();
        }
    }

    private static async Task InsertDocumentAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction? transaction,
        Guid documentId,
        string academyId,
        Guid actorId,
        string documentType,
        string documentKey,
        string courseId,
        int version)
    {
        var body = new JsonObject
        {
            ["documentType"] = documentType,
            ["id"] = documentKey,
            ["courseId"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = $"الإصدار {version}" }
        };
        var json = body.ToJsonString();
        var hash = Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(json))).ToLowerInvariant();

        await using var insert = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by)
            VALUES
                (@id, @academy, @type, @key, @course, NULL, @version,
                 'draft', 'private', @body, @sha, @actor, @actor);
            """, connection, transaction);
        insert.Parameters.AddWithValue("id", documentId);
        insert.Parameters.AddWithValue("academy", academyId);
        insert.Parameters.AddWithValue("type", documentType);
        insert.Parameters.AddWithValue("key", documentKey);
        insert.Parameters.AddWithValue("course", courseId);
        insert.Parameters.AddWithValue("version", version);
        insert.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = json;
        insert.Parameters.AddWithValue("sha", hash);
        insert.Parameters.AddWithValue("actor", actorId);
        await insert.ExecuteNonQueryAsync();
    }
}
