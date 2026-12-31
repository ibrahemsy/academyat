using System.Text.Json;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PostgresContentDocumentWriteStoreTests
{
    [Fact]
    public async Task Writer_requires_a_configured_database()
    {
        var configuration = new ConfigurationManager();
        await using var store = new PostgresContentDocumentWriteStore(configuration);

        Assert.False(store.IsAvailable);
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.AppendVersionAsync(
                "academy-one", "course", "course-one", "course-one", null, 0,
                "draft", "private",
                """{"documentType":"course","id":"course-one"}""",
                null, CancellationToken.None));
    }

    [Fact]
    public async Task Writer_rejects_invalid_identity_and_body_before_opening_database()
    {
        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] =
            "Host=127.0.0.1;Port=1;Username=invalid;Password=invalid;Timeout=1";
        await using var store = new PostgresContentDocumentWriteStore(configuration);

        var invalidId = await store.AppendVersionAsync(
            "../academy", "course", "course-one", "course-one", null, 0,
            "draft", "private",
            """{"documentType":"course","id":"course-one"}""",
            null, CancellationToken.None);
        var invalidBody = await store.AppendVersionAsync(
            "academy-one", "course", "course-one", "course-one", null, 0,
            "draft", "private",
            """{"documentType":"level","id":"course-one"}""",
            null, CancellationToken.None);

        Assert.False(invalidId.Success);
        Assert.Equal("invalid_content_document", invalidId.Error);
        Assert.False(invalidBody.Success);
        Assert.Equal("content_document_identity_mismatch", invalidBody.Error);
    }

    [PostgresFact]
    public async Task Append_versions_is_atomic_optimistic_and_serializes_concurrent_writers()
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
        await using var store = new PostgresContentDocumentWriteStore(configuration);

        var actorId = Guid.NewGuid();
        var academyId = "content-writer-" + Guid.NewGuid().ToString("N");
        var email = $"content-writer-{actorId:N}@example.invalid";
        var courseId = "course-" + Guid.NewGuid().ToString("N")[..12];
        var levelId = "level-" + Guid.NewGuid().ToString("N")[..12];

        try
        {
            await CreateActorAndAcademyAsync(dataSource, actorId, email, academyId);

            var createdCourse = await store.AppendVersionAsync(
                academyId, "course", courseId, courseId, null, 0,
                "draft", "private", CourseBody(courseId, 1), actorId,
                CancellationToken.None);
            Assert.True(createdCourse.Success);
            Assert.Equal(1, createdCourse.WrittenVersion);
            Assert.NotNull(createdCourse.DocumentId);

            var missingParentUnitId = "unit-" + Guid.NewGuid().ToString("N")[..8];
            var missingParent = await store.AppendVersionAsync(
                academyId, "unit", missingParentUnitId,
                courseId, null, 0,
                "draft", "private",
                new JsonObject { ["documentType"] = "unit", ["id"] = missingParentUnitId }.ToJsonString(),
                actorId, CancellationToken.None);
            Assert.False(missingParent.Success);
            Assert.Equal("parent_document_required", missingParent.Error);

            var invalidUnitId = "unit-" + Guid.NewGuid().ToString("N")[..8];
            var invalidUnitParent = await store.AppendVersionAsync(
                academyId, "unit", invalidUnitId,
                courseId, createdCourse.DocumentId, 0,
                "draft", "private",
                new JsonObject { ["documentType"] = "unit", ["id"] = invalidUnitId }.ToJsonString(),
                actorId, CancellationToken.None);
            Assert.False(invalidUnitParent.Success);
            Assert.Equal("invalid_parent_document", invalidUnitParent.Error);

            var createdLevel = await store.AppendVersionAsync(
                academyId, "level", levelId, courseId, createdCourse.DocumentId, 0,
                "draft", "private", LevelBody(levelId, courseId, 1, "المستوى الأول"),
                actorId, CancellationToken.None);
            Assert.True(createdLevel.Success);
            Assert.Equal(1, createdLevel.WrittenVersion);

            var updatedLevel = await store.AppendVersionAsync(
                academyId, "level", levelId, courseId, createdCourse.DocumentId, 1,
                "draft", "private", LevelBody(levelId, courseId, 1, "تحديث أول"),
                actorId, CancellationToken.None);
            Assert.True(updatedLevel.Success);
            Assert.Equal(2, updatedLevel.WrittenVersion);

            var staleUpdate = await store.AppendVersionAsync(
                academyId, "level", levelId, courseId, createdCourse.DocumentId, 1,
                "draft", "private", LevelBody(levelId, courseId, 1, "تحديث قديم"),
                actorId, CancellationToken.None);
            Assert.False(staleUpdate.Success);
            Assert.Equal("content_version_conflict", staleUpdate.Error);
            Assert.Equal(2, staleUpdate.CurrentVersion);

            var competingWrites = await Task.WhenAll(
                store.AppendVersionAsync(
                    academyId, "level", levelId, courseId, createdCourse.DocumentId, 2,
                    "draft", "private", LevelBody(levelId, courseId, 2, "كاتب أ"),
                    actorId, CancellationToken.None),
                store.AppendVersionAsync(
                    academyId, "level", levelId, courseId, createdCourse.DocumentId, 2,
                    "draft", "private", LevelBody(levelId, courseId, 2, "كاتب ب"),
                    actorId, CancellationToken.None));

            Assert.Single(competingWrites, result => result.Success);
            var conflict = Assert.Single(competingWrites, result => !result.Success);
            Assert.Equal("content_version_conflict", conflict.Error);
            Assert.Equal(3, conflict.CurrentVersion);

            await using var connection = await dataSource.OpenConnectionAsync();
            await using var verify = new NpgsqlCommand("""
                SELECT
                    (SELECT current_version
                     FROM public.academy_content_document_heads
                     WHERE academy_id = @academy
                       AND document_type = 'level'
                       AND document_key = @level),
                    (SELECT count(*)
                     FROM public.academy_content_documents
                     WHERE academy_id = @academy
                       AND document_type = 'level'
                       AND document_key = @level),
                    (SELECT count(*)
                     FROM public.academy_content_projection_outbox
                     WHERE academy_id = @academy
                       AND document_type = 'level'
                       AND document_key = @level
                       AND status = 'pending'),
                    (SELECT count(*)
                     FROM public.academy_content_documents
                     WHERE academy_id = @academy
                       AND document_type = 'course'
                       AND document_key = @course),
                    (SELECT body->>'version'
                     FROM public.academy_content_documents
                     WHERE academy_id = @academy
                       AND document_type = 'level'
                       AND document_key = @level
                       AND version = 3);
                """, connection);
            verify.Parameters.AddWithValue("academy", academyId);
            verify.Parameters.AddWithValue("level", levelId);
            verify.Parameters.AddWithValue("course", courseId);
            await using var result = await verify.ExecuteReaderAsync();
            Assert.True(await result.ReadAsync());
            Assert.Equal(3, result.GetInt32(0));
            Assert.Equal(3L, result.GetInt64(1));
            Assert.Equal(3L, result.GetInt64(2));
            Assert.Equal(1L, result.GetInt64(3));
            Assert.Equal("3", result.GetString(4));
        }
        finally
        {
            await using var connection = await dataSource.OpenConnectionAsync();
            await using (var deleteAcademy = new NpgsqlCommand(
                "DELETE FROM public.academies WHERE id = @academy;", connection))
            {
                deleteAcademy.Parameters.AddWithValue("academy", academyId);
                await deleteAcademy.ExecuteNonQueryAsync();
            }

            await using (var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", connection))
            {
                deleteActor.Parameters.AddWithValue("actor", actorId);
                await deleteActor.ExecuteNonQueryAsync();
            }
        }
    }

    private static string CourseBody(string courseId, int version)
    {
        var body = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = "دورة اختبار" },
            ["levelRefs"] = new JsonArray()
        };
        return body.ToJsonString();
    }

    private static string LevelBody(
        string levelId, string courseId, int version, string title)
    {
        var body = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = levelId,
            ["courseId"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = title },
            ["units"] = new JsonArray()
        };
        return body.ToJsonString();
    }

    private static async Task CreateActorAndAcademyAsync(
        NpgsqlDataSource dataSource,
        Guid actorId,
        string email,
        string academyId)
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

        await using var createAcademy = new NpgsqlCommand("""
            INSERT INTO public.academies
                (id, display_name, stage, registration_mode, status)
            VALUES (@academy, '{"ar":"اختبار كتابة المحتوى"}'::jsonb,
                    'professional', 'approval', 'active');
            """, connection);
        createAcademy.Parameters.AddWithValue("academy", academyId);
        await createAcademy.ExecuteNonQueryAsync();
    }
}
