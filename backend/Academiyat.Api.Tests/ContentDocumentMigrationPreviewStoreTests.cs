using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentDocumentMigrationPreviewStoreTests
{
    [Fact]
    public async Task Preview_rejects_invalid_academy_identifier_before_accessing_storage()
    {
        var root = Path.Combine(Path.GetTempPath(), "academiyat-preview-invalid-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        var configuration = new ConfigurationManager();
        var store = new ContentDocumentMigrationPreviewStore(
            configuration, new TestEnvironment(root));

        var exception = await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.PreviewAsync("../other-academy", CancellationToken.None));

        Assert.Equal("invalid_academy_id", exception.Message);
        await store.DisposeAsync();
        Directory.Delete(root, recursive: true);
    }

    [Fact]
    public async Task Preview_requires_a_configured_PostgreSQL_connection()
    {
        var root = Path.Combine(Path.GetTempPath(), "academiyat-preview-no-db-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        var configuration = new ConfigurationManager();
        var store = new ContentDocumentMigrationPreviewStore(
            configuration, new TestEnvironment(root));

        var exception = await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.PreviewAsync("academy-one", CancellationToken.None));

        Assert.Equal("database_unavailable", exception.Message);
        await store.DisposeAsync();
        Directory.Delete(root, recursive: true);
    }

    [PostgresFact]
    public async Task Preview_classifies_identical_and_conflicting_documents_without_mutating_either_store()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        var contentRoot = Path.Combine(
            Path.GetTempPath(), "academiyat-content-preview-" + Guid.NewGuid().ToString("N"));
        configuration["Content:Root"] = contentRoot;

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyId = "preview-test-" + Guid.NewGuid().ToString("N");
        var email = $"content-preview-{actorId:N}@example.invalid";
        var courseDocumentId = Guid.NewGuid();
        var levelDocumentId = Guid.NewGuid();
        var course = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = "course-one",
            ["title"] = new JsonObject { ["ar"] = "دورة تجريبية" },
            ["contentVersion"] = 1,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
            ["levelRefs"] = new JsonArray(new JsonObject { ["id"] = "level-one" })
        };
        var level = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-one",
            ["courseId"] = "course-one",
            ["title"] = new JsonObject { ["ar"] = "المستوى الأول" },
            ["contentVersion"] = 1,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
            ["units"] = new JsonArray()
        };

        try
        {
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                await using (var createUser = new NpgsqlCommand("""
                    INSERT INTO public.academy_users
                        (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                    VALUES (@id, @email, @normalized, 'integration-test-only', 'academy_admin', true, true);
                    """, connection))
                {
                    createUser.Parameters.AddWithValue("id", actorId);
                    createUser.Parameters.AddWithValue("email", email);
                    createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
                    await createUser.ExecuteNonQueryAsync();
                }

                await using (var createAcademy = new NpgsqlCommand("""
                    INSERT INTO public.academies
                        (id, display_name, stage, registration_mode, status)
                    VALUES (@academy, '{"ar":"اختبار معاينة الترحيل"}'::jsonb,
                            'professional', 'approval', 'active');
                    """, connection))
                {
                    createAcademy.Parameters.AddWithValue("academy", academyId);
                    await createAcademy.ExecuteNonQueryAsync();
                }

                await InsertDocumentAsync(
                    connection, courseDocumentId, academyId, actorId,
                    "course", "course-one", "course-one", null, course);
                await InsertDocumentAsync(
                    connection, levelDocumentId, academyId, actorId,
                    "level", "level-one", "course-one", courseDocumentId, level);
            }

            var levelsPath = Path.Combine(
                contentRoot, "academies", academyId, "courses", "course-one", "levels");
            Directory.CreateDirectory(levelsPath);
            var coursePath = Path.Combine(
                contentRoot, "academies", academyId, "courses", "course-one", "course.json");
            var levelPath = Path.Combine(levelsPath, "level-one.json");
            // Deliberately reverse top-level JSON property order. PostgreSQL
            // JSONB normalizes key order, so the read-only preview must compare
            // canonical JSON rather than the original serializer property order.
            var reorderedCourse = new JsonObject();
            foreach (var property in course.Reverse())
                reorderedCourse[property.Key] = property.Value?.DeepClone();
            await File.WriteAllTextAsync(coursePath, reorderedCourse.ToJsonString());
            await File.WriteAllTextAsync(levelPath, level.ToJsonString());

            var store = new ContentDocumentMigrationPreviewStore(
                configuration, new TestEnvironment(contentRoot));
            try
            {
                var first = await store.PreviewAsync(academyId, CancellationToken.None);
                Assert.Equal(2, first.FilesScanned);
                Assert.Equal(2, first.DatabaseDocumentsScanned);
                Assert.Equal(2, first.Counts["identical"]);
                Assert.Equal(2, first.ItemCount);

                var changedLevel = (JsonObject)level.DeepClone();
                changedLevel["title"]!["ar"] = "عنوان مختلف دون زيادة الإصدار";
                await File.WriteAllTextAsync(levelPath, changedLevel.ToJsonString());
                var fileAfterEdit = await File.ReadAllTextAsync(levelPath);

                var second = await store.PreviewAsync(academyId, CancellationToken.None);
                Assert.Equal(1, second.Counts["identical"]);
                Assert.Equal(1, second.Counts["conflict"]);
                Assert.Contains(second.Items, item =>
                    item.DocumentType == "level"
                    && item.DocumentKey == "level-one"
                    && item.Status == "conflict");
                Assert.Equal(fileAfterEdit, await File.ReadAllTextAsync(levelPath));

                await using var verify = await dataSource.OpenConnectionAsync();
                await using var count = new NpgsqlCommand("""
                    SELECT count(*)
                    FROM public.academy_content_documents
                    WHERE academy_id = @academy
                      AND document_type IN ('course', 'level');
                    """, verify);
                count.Parameters.AddWithValue("academy", academyId);
                Assert.Equal(2L, Convert.ToInt64(await count.ExecuteScalarAsync()));
            }
            finally
            {
                await store.DisposeAsync();
            }
        }
        finally
        {
            await using var cleanup = await dataSource.OpenConnectionAsync();
            await using (var deleteAcademy = new NpgsqlCommand(
                "DELETE FROM public.academies WHERE id = @academy;", cleanup))
            {
                deleteAcademy.Parameters.AddWithValue("academy", academyId);
                await deleteAcademy.ExecuteNonQueryAsync();
            }

            await using (var deleteUser = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @id;", cleanup))
            {
                deleteUser.Parameters.AddWithValue("id", actorId);
                await deleteUser.ExecuteNonQueryAsync();
            }

            if (Directory.Exists(contentRoot))
                Directory.Delete(contentRoot, recursive: true);
        }
    }

    private static async Task InsertDocumentAsync(
        NpgsqlConnection connection,
        Guid documentId,
        string academyId,
        Guid actorId,
        string documentType,
        string documentKey,
        string courseId,
        Guid? parentDocumentId,
        JsonObject body)
    {
        var json = body.ToJsonString();
        var sha256 = Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(json))).ToLowerInvariant();
        await using var command = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by)
            VALUES
                (@id, @academy, @type, @key, @course, @parent, 1,
                 'draft', 'private', @body::jsonb, @sha, @actor, @actor);
            """, connection);
        command.Parameters.AddWithValue("id", documentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("type", documentType);
        command.Parameters.AddWithValue("key", documentKey);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("parent", (object?)parentDocumentId ?? DBNull.Value);
        command.Parameters.AddWithValue("body", json);
        command.Parameters.AddWithValue("sha", sha256);
        command.Parameters.AddWithValue("actor", actorId);
        await command.ExecuteNonQueryAsync();
    }

    private sealed class TestEnvironment(string root) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = Path.Combine(root, "wwwroot");
        public string EnvironmentName { get; set; } = "Testing";
        public string ContentRootPath { get; set; } = root;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
