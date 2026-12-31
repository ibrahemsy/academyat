using System.Text.Json;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using NpgsqlTypes;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PostgresContentDocumentReadStoreTests
{
    [Fact]
    public void Read_mode_requires_a_database_connection_string()
    {
        var configuration = new ConfigurationManager();
        configuration["Content:ReadFromPostgres"] = "true";

        var exception = Assert.Throws<InvalidOperationException>(
            () => new PostgresContentDocumentReadStore(configuration));

        Assert.Contains(
            "requires a configured Academy PostgreSQL connection string",
            exception.Message,
            StringComparison.Ordinal);
    }

    [Fact]
    public async Task Database_failure_does_not_fall_back_to_a_stale_json_projection()
    {
        var root = Path.Combine(
            Path.GetTempPath(), "academiyat-postgres-read-failure-" + Guid.NewGuid().ToString("N"));
        var directory = Path.Combine(root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(directory);
        await File.WriteAllTextAsync(Path.Combine(directory, "course.json"), """
        {
          "documentType": "course",
          "id": "course-one",
          "contentVersion": 1,
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "levelRefs": []
        }
        """);

        var configuration = new ConfigurationManager();
        configuration["Content:Root"] = root;
        configuration["Content:ReadFromPostgres"] = "true";
        configuration["Content:JsonFallbackForUnmigratedDocuments"] = "true";
        configuration["ConnectionStrings:Academiyat"] =
            "Host=127.0.0.1;Port=1;Username=invalid;Password=invalid;Timeout=1;Command Timeout=1";

        await using var postgres = new PostgresContentDocumentReadStore(configuration);
        var store = new CourseContentStore(new TestEnvironment(root), configuration, postgres);

        try
        {
            var exception = await Assert.ThrowsAsync<InvalidOperationException>(() =>
                store.ReadCourseAsync("academy-one", "course-one", CancellationToken.None));

            Assert.Equal("database_unavailable", exception.Message);
        }
        finally
        {
            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
        }
    }

    [PostgresFact]
    public async Task Course_and_level_reads_use_latest_PostgreSQL_heads_and_fallback_only_for_missing_documents()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var root = Path.Combine(
            Path.GetTempPath(), "academiyat-postgres-content-read-" + Guid.NewGuid().ToString("N"));
        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        configuration["Content:Root"] = root;
        configuration["Content:ReadFromPostgres"] = "true";
        configuration["Content:JsonFallbackForUnmigratedDocuments"] = "true";

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        await using var postgres = new PostgresContentDocumentReadStore(configuration);

        var actorId = Guid.NewGuid();
        var academyId = "content-reader-" + Guid.NewGuid().ToString("N");
        var email = $"content-reader-{actorId:N}@example.invalid";
        var courseId = "course-" + Guid.NewGuid().ToString("N")[..12];
        var levelId = "level-" + Guid.NewGuid().ToString("N")[..12];
        var courseDocumentId = Guid.NewGuid();

        try
        {
            await CreateActorAndAcademyAsync(dataSource, actorId, email, academyId);
            await InsertCourseAsync(
                dataSource, academyId, actorId, courseDocumentId, courseId, levelId, version: 2);
            await InsertLevelAsync(
                dataSource, academyId, actorId, Guid.NewGuid(), courseDocumentId,
                courseId, levelId, version: 4);

            var courseDirectory = Path.Combine(root, "academies", academyId, "courses", courseId);
            var levelsDirectory = Path.Combine(courseDirectory, "levels");
            Directory.CreateDirectory(levelsDirectory);
            await File.WriteAllTextAsync(Path.Combine(courseDirectory, "course.json"), """
            {
              "documentType": "course",
              "id": "COURSE_PLACEHOLDER",
              "contentVersion": 1,
              "status": "draft",
              "visibility": "private",
              "provenance": { "reviewStatus": "needs_review" },
              "title": { "ar": "نسخة JSON قديمة" },
              "levelRefs": [{ "id": "LEVEL_PLACEHOLDER" }]
            }
            """.Replace("COURSE_PLACEHOLDER", courseId, StringComparison.Ordinal)
              .Replace("LEVEL_PLACEHOLDER", levelId, StringComparison.Ordinal));
            await File.WriteAllTextAsync(Path.Combine(levelsDirectory, levelId + ".json"), $$"""
            {
              "documentType": "level",
              "id": "{{levelId}}",
              "courseId": "{{courseId}}",
              "contentVersion": 1,
              "status": "draft",
              "visibility": "private",
              "provenance": { "reviewStatus": "needs_review" },
              "title": { "ar": "مستوى JSON قديم" },
              "units": []
            }
            """);

            var store = new CourseContentStore(new TestEnvironment(root), configuration, postgres);
            var courseJson = await store.ReadCourseAsync(
                academyId, courseId, CancellationToken.None, includeDrafts: true);
            Assert.NotNull(courseJson);
            using (var course = JsonDocument.Parse(courseJson))
            {
                Assert.Equal(2, course.RootElement.GetProperty("contentVersion").GetInt32());
                Assert.Equal(
                    "عنوان من PostgreSQL",
                    course.RootElement.GetProperty("title").GetProperty("ar").GetString());
            }

            var levelJson = await store.ReadLevelAsync(
                academyId, courseId, levelId, CancellationToken.None, includeDrafts: true);
            Assert.NotNull(levelJson);
            using (var level = JsonDocument.Parse(levelJson))
            {
                Assert.Equal(4, level.RootElement.GetProperty("contentVersion").GetInt32());
                Assert.Equal(
                    "مستوى من PostgreSQL",
                    level.RootElement.GetProperty("title").GetProperty("ar").GetString());
            }

            var missingCourseId = "unmigrated-" + Guid.NewGuid().ToString("N")[..8];
            var missingDirectory = Path.Combine(root, "academies", academyId, "courses", missingCourseId);
            Directory.CreateDirectory(missingDirectory);
            await File.WriteAllTextAsync(Path.Combine(missingDirectory, "course.json"), $$"""
            {
              "documentType": "course",
              "id": "{{missingCourseId}}",
              "contentVersion": 1,
              "status": "draft",
              "visibility": "private",
              "provenance": { "reviewStatus": "needs_review" },
              "title": { "ar": "ملف غير مرحّل" },
              "levelRefs": []
            }
            """);
            var missingFallback = await store.ReadCourseAsync(
                academyId, missingCourseId, CancellationToken.None, includeDrafts: true);
            Assert.NotNull(missingFallback);
            Assert.Contains("ملف غير مرحّل", missingFallback, StringComparison.Ordinal);

            var strictConfiguration = new ConfigurationManager();
            strictConfiguration["ConnectionStrings:Academiyat"] = connectionString;
            strictConfiguration["Content:Root"] = root;
            strictConfiguration["Content:ReadFromPostgres"] = "true";
            strictConfiguration["Content:JsonFallbackForUnmigratedDocuments"] = "false";
            await using var strictPostgres =
                new PostgresContentDocumentReadStore(strictConfiguration);
            var strictStore = new CourseContentStore(
                new TestEnvironment(root), strictConfiguration, strictPostgres);
            var strictMissing = await strictStore.ReadCourseAsync(
                academyId, missingCourseId, CancellationToken.None, includeDrafts: true);
            Assert.Null(strictMissing);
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

            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
        }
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
            VALUES (@academy, '{"ar":"اختبار قراءة المحتوى"}'::jsonb,
                    'professional', 'approval', 'active');
            """, connection);
        createAcademy.Parameters.AddWithValue("academy", academyId);
        await createAcademy.ExecuteNonQueryAsync();
    }

    private static async Task InsertCourseAsync(
        NpgsqlDataSource dataSource,
        string academyId,
        Guid actorId,
        Guid documentId,
        string courseId,
        string levelId,
        int version)
    {
        var body = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = "عنوان من PostgreSQL" },
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
            ["levelRefs"] = new JsonArray(new JsonObject { ["id"] = levelId })
        };
        await InsertDocumentAsync(
            dataSource, documentId, academyId, "course", courseId, courseId,
            null, version, "draft", "private", body, actorId);
    }

    private static async Task InsertLevelAsync(
        NpgsqlDataSource dataSource,
        string academyId,
        Guid actorId,
        Guid documentId,
        Guid parentDocumentId,
        string courseId,
        string levelId,
        int version)
    {
        var body = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = levelId,
            ["courseId"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = "مستوى من PostgreSQL" },
            ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
            ["units"] = new JsonArray()
        };
        await InsertDocumentAsync(
            dataSource, documentId, academyId, "level", levelId, courseId,
            parentDocumentId, version, "draft", "private", body, actorId);
    }

    private static async Task InsertDocumentAsync(
        NpgsqlDataSource dataSource,
        Guid documentId,
        string academyId,
        string documentType,
        string documentKey,
        string courseId,
        Guid? parentDocumentId,
        int version,
        string status,
        string visibility,
        JsonObject body,
        Guid actorId)
    {
        await using var connection = await dataSource.OpenConnectionAsync();
        await using var command = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body,
                 created_by, updated_by)
            VALUES
                (@id, @academy, @type, @key, @course, @parent, @version,
                 @status, @visibility, @body, @actor, @actor);
            """, connection);
        command.Parameters.AddWithValue("id", documentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("type", documentType);
        command.Parameters.AddWithValue("key", documentKey);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.Add("parent", NpgsqlDbType.Uuid).Value =
            (object?)parentDocumentId ?? DBNull.Value;
        command.Parameters.AddWithValue("version", version);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("visibility", visibility);
        command.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = body.ToJsonString();
        command.Parameters.AddWithValue("actor", actorId);
        await command.ExecuteNonQueryAsync();
    }

    private sealed class TestEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = contentRoot;
        public string EnvironmentName { get; set; } = "Development";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
