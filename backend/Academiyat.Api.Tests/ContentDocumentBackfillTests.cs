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

public sealed class ContentDocumentBackfillTests
{
    [PostgresFact]
    public async Task Backfill_is_dry_run_by_default_idempotent_and_preserves_parent_links()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var root = Path.Combine(Path.GetTempPath(), "academiyat-backfill-test-" + Guid.NewGuid().ToString("N"));
        var contentRoot = Path.Combine(root, "content");
        Directory.CreateDirectory(contentRoot);
        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        configuration["Content:Root"] = contentRoot;

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyId = "backfill-test-" + Guid.NewGuid().ToString("N");
        var email = $"content-backfill-{actorId:N}@example.invalid";
        var course = BuildCourse();
        var level = BuildLevel();

        try
        {
            await CreateActorAndAcademyAsync(
                dataSource, actorId, academyId, email);

            await WriteCourseFilesAsync(contentRoot, academyId, course, level);
            var store = new ContentDocumentMigrationPreviewStore(
                configuration, new TestEnvironment(root));
            try
            {
                var preview = await store.PreviewAsync(academyId, CancellationToken.None);
                Assert.Equal(2, preview.FilesScanned);
                Assert.Equal(2, preview.Counts["missing_in_database"]);

                var dryRun = await store.BackfillMissingAsync(
                    academyId, actorId, apply: false, CancellationToken.None);
                Assert.False(dryRun.Applied);
                Assert.Equal(1, dryRun.CoursesScanned);
                Assert.Equal(0, dryRun.InsertedCourses);
                Assert.Equal(0, dryRun.InsertedLevels);
                Assert.Equal(2, dryRun.Courses.Single().CandidateDocuments);
                Assert.Equal("would_insert", dryRun.Courses.Single().Status);
                Assert.Equal(0L, await CountDocumentsAsync(dataSource, academyId));

                var applied = await store.BackfillMissingAsync(
                    academyId, actorId, apply: true, CancellationToken.None);
                Assert.True(applied.Applied);
                Assert.Equal(1, applied.InsertedCourses);
                Assert.Equal(1, applied.InsertedLevels);
                Assert.Equal(0, applied.SkippedCourses);
                Assert.Equal("inserted", applied.Courses.Single().Status);
                Assert.Equal(2L, await CountDocumentsAsync(dataSource, academyId));

                await using (var connection = await dataSource.OpenConnectionAsync())
                await using (var verify = new NpgsqlCommand("""
                    SELECT level.parent_document_id, course.id,
                           level.version, level.body->'units'->0->'lessons'->0->>'id',
                           level.body->'title'->>'ar'
                    FROM public.academy_content_documents level
                    JOIN public.academy_content_documents course
                      ON course.id = level.parent_document_id
                    WHERE level.academy_id = @academy
                      AND level.document_type = 'level'
                      AND course.document_type = 'course';
                    """, connection))
                {
                    verify.Parameters.AddWithValue("academy", academyId);
                    await using var reader = await verify.ExecuteReaderAsync();
                    Assert.True(await reader.ReadAsync());
                    Assert.Equal(reader.GetGuid(1), reader.GetGuid(0));
                    Assert.Equal(3, reader.GetInt32(2));
                    Assert.Equal("lesson-one", reader.GetString(3));
                    Assert.Equal("المستوى الأول", reader.GetString(4));
                }

                var retry = await store.BackfillMissingAsync(
                    academyId, actorId, apply: true, CancellationToken.None);
                Assert.True(retry.Applied);
                Assert.Equal(0, retry.InsertedCourses);
                Assert.Equal(0, retry.InsertedLevels);
                Assert.Equal(2, retry.AlreadyPresentDocuments);
                Assert.Equal("already_current", retry.Courses.Single().Status);
                Assert.Equal(2L, await CountDocumentsAsync(dataSource, academyId));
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

            await using (var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", cleanup))
            {
                deleteActor.Parameters.AddWithValue("actor", actorId);
                await deleteActor.ExecuteNonQueryAsync();
            }

            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
        }
    }

    [PostgresFact]
    public async Task Backfill_skips_the_entire_course_when_an_existing_document_conflicts()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var root = Path.Combine(Path.GetTempPath(), "academiyat-backfill-conflict-" + Guid.NewGuid().ToString("N"));
        var contentRoot = Path.Combine(root, "content");
        Directory.CreateDirectory(contentRoot);
        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;
        configuration["Content:Root"] = contentRoot;

        await using var identity = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);
        await using var dataSource = NpgsqlDataSource.Create(connectionString);

        var actorId = Guid.NewGuid();
        var academyId = "backfill-conflict-" + Guid.NewGuid().ToString("N");
        var email = $"content-backfill-conflict-{actorId:N}@example.invalid";
        var course = BuildCourse();
        var level = BuildLevel();

        try
        {
            await CreateActorAndAcademyAsync(dataSource, actorId, academyId, email);
            var conflictingCourse = (JsonObject)course.DeepClone();
            conflictingCourse["title"]!["ar"] = "نسخة مختلفة محفوظة في PostgreSQL";
            await using (var connection = await dataSource.OpenConnectionAsync())
            {
                await InsertDocumentAsync(
                    connection, Guid.NewGuid(), academyId, actorId,
                    "course", "course-one", "course-one", null, conflictingCourse);
            }

            await WriteCourseFilesAsync(contentRoot, academyId, course, level);
            var store = new ContentDocumentMigrationPreviewStore(
                configuration, new TestEnvironment(root));
            try
            {
                var result = await store.BackfillMissingAsync(
                    academyId, actorId, apply: true, CancellationToken.None);

                Assert.True(result.Applied);
                Assert.Equal(1, result.SkippedCourses);
                Assert.Equal(0, result.InsertedCourses);
                Assert.Equal(0, result.InsertedLevels);
                Assert.Equal("skipped_conflict", result.Courses.Single().Status);
                Assert.Contains("تعارض", result.Courses.Single().Detail);
                Assert.Equal(1L, await CountDocumentsAsync(dataSource, academyId));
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

            await using (var deleteActor = new NpgsqlCommand(
                "DELETE FROM public.academy_users WHERE id = @actor;", cleanup))
            {
                deleteActor.Parameters.AddWithValue("actor", actorId);
                await deleteActor.ExecuteNonQueryAsync();
            }

            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
        }
    }

    private static JsonObject BuildCourse() => new()
    {
        ["documentType"] = "course",
        ["id"] = "course-one",
        ["title"] = new JsonObject { ["ar"] = "دورة تجريبية", ["en"] = "Test course" },
        ["contentVersion"] = 3,
        ["status"] = "draft",
        ["visibility"] = "private",
        ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
        ["levelRefs"] = new JsonArray(new JsonObject { ["id"] = "level-one" })
    };

    private static JsonObject BuildLevel() => new()
    {
        ["documentType"] = "level",
        ["id"] = "level-one",
        ["courseId"] = "course-one",
        ["title"] = new JsonObject { ["ar"] = "المستوى الأول" },
        ["contentVersion"] = 3,
        ["status"] = "draft",
        ["visibility"] = "private",
        ["provenance"] = new JsonObject { ["reviewStatus"] = "needs_review" },
        ["units"] = new JsonArray(new JsonObject
        {
            ["id"] = "unit-one",
            ["title"] = new JsonObject { ["ar"] = "الوحدة الأولى" },
            ["lessons"] = new JsonArray(new JsonObject
            {
                ["id"] = "lesson-one",
                ["title"] = new JsonObject { ["ar"] = "الدرس الأول" },
                ["content"] = new JsonObject
                {
                    ["blocks"] = new JsonArray(new JsonObject
                    {
                        ["id"] = "block-one",
                        ["type"] = "text",
                        ["text"] = new JsonObject { ["ar"] = "محتوى تجريبي" }
                    })
                }
            })
        })
    };

    private static async Task CreateActorAndAcademyAsync(
        NpgsqlDataSource dataSource,
        Guid actorId,
        string academyId,
        string email)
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

        await using (var createAcademy = new NpgsqlCommand("""
            INSERT INTO public.academies
                (id, display_name, stage, registration_mode, status)
            VALUES (@academy, '{"ar":"اختبار الترحيل"}'::jsonb,
                    'professional', 'approval', 'active');
            """, connection))
        {
            createAcademy.Parameters.AddWithValue("academy", academyId);
            await createAcademy.ExecuteNonQueryAsync();
        }
    }

    private static async Task WriteCourseFilesAsync(
        string contentRoot,
        string academyId,
        JsonObject course,
        JsonObject level)
    {
        var levelsPath = Path.Combine(
            contentRoot, "academies", academyId, "courses", "course-one", "levels");
        Directory.CreateDirectory(levelsPath);
        await File.WriteAllTextAsync(
            Path.Combine(Path.GetDirectoryName(levelsPath)!, "course.json"),
            course.ToJsonString());
        await File.WriteAllTextAsync(
            Path.Combine(levelsPath, "level-one.json"),
            level.ToJsonString());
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
                (@id, @academy, @type, @key, @course, @parent, 3,
                 'draft', 'private', @body::jsonb, @sha, @actor, @actor);
            """, connection);
        command.Parameters.AddWithValue("id", documentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("type", documentType);
        command.Parameters.AddWithValue("key", documentKey);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.Add("parent", NpgsqlTypes.NpgsqlDbType.Uuid).Value = (object?)parentDocumentId ?? DBNull.Value;
        command.Parameters.AddWithValue("body", json);
        command.Parameters.AddWithValue("sha", sha256);
        command.Parameters.AddWithValue("actor", actorId);
        await command.ExecuteNonQueryAsync();
    }

    private static async Task<long> CountDocumentsAsync(
        NpgsqlDataSource dataSource,
        string academyId)
    {
        await using var connection = await dataSource.OpenConnectionAsync();
        await using var command = new NpgsqlCommand("""
            SELECT count(*)
            FROM public.academy_content_documents
            WHERE academy_id = @academy;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        return Convert.ToInt64(await command.ExecuteScalarAsync());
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
