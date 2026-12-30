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

public sealed class ContentDocumentProjectionWorkerTests
{
    [PostgresFact]
    public async Task Worker_projects_only_the_current_snapshot_and_marks_older_events_superseded()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var contentRoot = Path.Combine(
            Path.GetTempPath(), "academiyat-content-projection-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(contentRoot);

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        configuration["Content:Root"] = contentRoot;

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyId = "projection-worker-" + Guid.NewGuid().ToString("N");
        var courseId = "course-projection-" + Guid.NewGuid().ToString("N")[..12];
        var levelId = "level-projection-" + Guid.NewGuid().ToString("N")[..12];
        var email = "projection-worker-" + actorId.ToString("N") + "@example.invalid";

        try
        {
            await CreateActorAndAcademyAsync(dataSource, actorId, email, academyId);
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                await InsertCourseAsync(connection, academyId, actorId, courseId, 1);
                await InsertCourseAsync(connection, academyId, actorId, courseId, 2);
                await InsertLevelAsync(connection, academyId, actorId, courseId, levelId, 1);
            }

            var environment = new TestWebHostEnvironment(contentRoot);
            using var worker = new ContentDocumentProjectionWorker(
                configuration, environment, NullLogger<ContentDocumentProjectionWorker>.Instance);

            var processed = await worker.ProcessPendingBatchAsync();
            Assert.Equal(3, processed);

            var projectionPath = Path.Combine(
                contentRoot, "academies", academyId, "courses", courseId, "course.json");
            Assert.True(File.Exists(projectionPath));

            using (var projected = JsonDocument.Parse(await File.ReadAllTextAsync(projectionPath)))
            {
                Assert.Equal("course", projected.RootElement.GetProperty("documentType").GetString());
                Assert.Equal(courseId, projected.RootElement.GetProperty("id").GetString());
                Assert.Equal(2, projected.RootElement.GetProperty("contentVersion").GetInt32());
                Assert.Equal(
                    "الإصدار 2",
                    projected.RootElement.GetProperty("title").GetProperty("ar").GetString());
            }

            var levelProjectionPath = Path.Combine(
                contentRoot, "academies", academyId, "courses", courseId, "levels", levelId + ".json");
            Assert.True(File.Exists(levelProjectionPath));

            using (var projectedLevel = JsonDocument.Parse(await File.ReadAllTextAsync(levelProjectionPath)))
            {
                Assert.Equal("level", projectedLevel.RootElement.GetProperty("documentType").GetString());
                Assert.Equal(levelId, projectedLevel.RootElement.GetProperty("id").GetString());
                Assert.Equal(courseId, projectedLevel.RootElement.GetProperty("courseId").GetString());
                Assert.Equal(1, projectedLevel.RootElement.GetProperty("contentVersion").GetInt32());
            }

            await using var verifyConnection = await dataSource.OpenConnectionAsync();
            await using var verify = new NpgsqlCommand("""
                SELECT document_version, status
                FROM public.academy_content_projection_outbox
                WHERE academy_id = @academy
                  AND document_type = 'course'
                  AND document_key = @course
                ORDER BY document_version;
                """, verifyConnection);
            verify.Parameters.AddWithValue("academy", academyId);
            verify.Parameters.AddWithValue("course", courseId);
            await using var reader = await verify.ExecuteReaderAsync();
            Assert.True(await reader.ReadAsync());
            Assert.Equal(1, reader.GetInt32(0));
            Assert.Equal("superseded", reader.GetString(1));
            Assert.True(await reader.ReadAsync());
            Assert.Equal(2, reader.GetInt32(0));
            Assert.Equal("completed", reader.GetString(1));
            Assert.False(await reader.ReadAsync());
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

            await using (var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", cleanup))
            {
                deleteActor.Parameters.AddWithValue("actor", actorId);
                await deleteActor.ExecuteNonQueryAsync();
            }

            try
            {
                if (Directory.Exists(contentRoot))
                    Directory.Delete(contentRoot, recursive: true);
            }
            catch (IOException)
            {
                // Test cleanup must not hide the actual assertion or database failure.
            }
        }
    }

    [PostgresFact]
    public async Task Two_workers_claim_events_without_duplicate_processing()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var contentRoot = Path.Combine(
            Path.GetTempPath(), "academiyat-content-projection-concurrency", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(contentRoot);

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        configuration["Content:Root"] = contentRoot;

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyId = "projection-concurrency-" + Guid.NewGuid().ToString("N");
        var email = "projection-concurrency-" + actorId.ToString("N") + "@example.invalid";
        var courseIds = Enumerable.Range(0, 8)
            .Select(_ => "course-" + Guid.NewGuid().ToString("N")[..16])
            .ToArray();

        try
        {
            await CreateActorAndAcademyAsync(dataSource, actorId, email, academyId);
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                foreach (var courseId in courseIds)
                    await InsertCourseAsync(connection, academyId, actorId, courseId, 1);
            }

            var expiredLeaseCourseId = courseIds[0];
            await using (var expireConnection = await dataSource.OpenConnectionAsync())
            await using (var expireCommand = new NpgsqlCommand("""
                UPDATE public.academy_content_projection_outbox
                SET status = 'processing',
                    attempt_count = 1,
                    lease_token = gen_random_uuid(),
                    locked_until = now() - interval '1 second'
                WHERE academy_id = @academy
                  AND document_type = 'course'
                  AND document_key = @course;
                """, expireConnection))
            {
                expireCommand.Parameters.AddWithValue("academy", academyId);
                expireCommand.Parameters.AddWithValue("course", expiredLeaseCourseId);
                Assert.Equal(1, await expireCommand.ExecuteNonQueryAsync());
            }

            var environment = new TestWebHostEnvironment(contentRoot);
            using var workerOne = new ContentDocumentProjectionWorker(
                configuration, environment, NullLogger<ContentDocumentProjectionWorker>.Instance);
            using var workerTwo = new ContentDocumentProjectionWorker(
                configuration, environment, NullLogger<ContentDocumentProjectionWorker>.Instance);

            var results = await Task.WhenAll(
                workerOne.ProcessPendingBatchAsync(),
                workerTwo.ProcessPendingBatchAsync());

            Assert.Equal(courseIds.Length, results.Sum());

            await using var verifyConnection = await dataSource.OpenConnectionAsync();
            await using var verify = new NpgsqlCommand("""
                SELECT count(*), count(*) FILTER (WHERE status = 'completed'),
                       count(*) FILTER (WHERE status = 'processing'),
                       count(*) FILTER (WHERE attempt_count = 2)
                FROM public.academy_content_projection_outbox
                WHERE academy_id = @academy
                  AND document_type = 'course';
                """, verifyConnection);
            verify.Parameters.AddWithValue("academy", academyId);
            await using var reader = await verify.ExecuteReaderAsync();
            Assert.True(await reader.ReadAsync());
            Assert.Equal((long)courseIds.Length, reader.GetInt64(0));
            Assert.Equal((long)courseIds.Length, reader.GetInt64(1));
            Assert.Equal(0L, reader.GetInt64(2));
            Assert.Equal(1L, reader.GetInt64(3));

            foreach (var courseId in courseIds)
            {
                var path = Path.Combine(
                    contentRoot, "academies", academyId, "courses", courseId, "course.json");
                Assert.True(File.Exists(path));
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

            await using (var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", cleanup))
            {
                deleteActor.Parameters.AddWithValue("actor", actorId);
                await deleteActor.ExecuteNonQueryAsync();
            }

            try
            {
                if (Directory.Exists(contentRoot))
                    Directory.Delete(contentRoot, recursive: true);
            }
            catch (IOException)
            {
                // Preserve the test result if temporary-file cleanup is blocked.
            }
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
            VALUES (@academy, '{"ar":"اختبار إسقاط المستندات"}'::jsonb,
                    'professional', 'approval', 'active');
            """, connection);
        createAcademy.Parameters.AddWithValue("academy", academyId);
        await createAcademy.ExecuteNonQueryAsync();
    }

    private static async Task InsertCourseAsync(
        NpgsqlConnection connection,
        string academyId,
        Guid actorId,
        string courseId,
        int version)
    {
        var body = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = courseId,
            ["contentVersion"] = version,
            ["status"] = "draft",
            ["visibility"] = "private",
            ["title"] = new JsonObject { ["ar"] = "الإصدار " + version }
        };
        var json = body.ToJsonString();
        var hash = Convert.ToHexString(
            System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(json)))
            .ToLowerInvariant();

        await using var insert = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by)
            VALUES
                (@id, @academy, 'course', @course, @course, NULL, @version,
                 'draft', 'private', @body, @sha, @actor, @actor);
            """, connection);
        insert.Parameters.AddWithValue("id", Guid.NewGuid());
        insert.Parameters.AddWithValue("academy", academyId);
        insert.Parameters.AddWithValue("course", courseId);
        insert.Parameters.AddWithValue("version", version);
        insert.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = json;
        insert.Parameters.AddWithValue("sha", hash);
        insert.Parameters.AddWithValue("actor", actorId);
        await insert.ExecuteNonQueryAsync();
    }

    private static async Task InsertLevelAsync(
        NpgsqlConnection connection,
        string academyId,
        Guid actorId,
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
            ["title"] = new JsonObject { ["ar"] = "مستوى اختبار" }
        };
        var json = body.ToJsonString();
        var hash = Convert.ToHexString(
            System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(json)))
            .ToLowerInvariant();

        await using var insert = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by)
            VALUES
                (@id, @academy, 'level', @level, @course, NULL, @version,
                 'draft', 'private', @body, @sha, @actor, @actor);
            """, connection);
        insert.Parameters.AddWithValue("id", Guid.NewGuid());
        insert.Parameters.AddWithValue("academy", academyId);
        insert.Parameters.AddWithValue("level", levelId);
        insert.Parameters.AddWithValue("course", courseId);
        insert.Parameters.AddWithValue("version", version);
        insert.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = json;
        insert.Parameters.AddWithValue("sha", hash);
        insert.Parameters.AddWithValue("actor", actorId);
        await insert.ExecuteNonQueryAsync();
    }

    private sealed class TestWebHostEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = contentRoot;
        public string EnvironmentName { get; set; } = "Development";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
