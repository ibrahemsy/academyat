using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorCourseLessonProgressStoreTests
{
    [Fact]
    public async Task MissingDatabaseConfigurationFailsClosedForProgressOperations()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorCourseStore(configuration);

        Assert.False(store.IsAvailable);
        Assert.False(await store.HasActiveEnrollmentAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None));
        Assert.Null(await store.ListLearnerLessonProgressAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None));
        Assert.Null(await store.MarkLearnerLessonCompletedAsync(
            Guid.NewGuid(), Guid.NewGuid(), "lesson-1", CancellationToken.None));
    }


    [Fact]
    public void LessonProgressMigrationEnablesRowLevelSecurity()
    {
        var migrationPath = Path.Combine(
            AppContext.BaseDirectory, "Migrations",
            "20261208_creator_course_lesson_progress.sql");
        var sql = File.ReadAllText(migrationPath);

        Assert.Contains(
            "ALTER TABLE creator_course_lesson_progress ENABLE ROW LEVEL SECURITY",
            sql,
            StringComparison.OrdinalIgnoreCase);
    }


    [Fact]
    public void CreatorLearningContentMigrationEnablesRowLevelSecurity()
    {
        var migrationPath = Path.Combine(
            AppContext.BaseDirectory, "Migrations",
            "20261210_creator_learning_content_rls.sql");
        var sql = File.ReadAllText(migrationPath);

        foreach (var table in new[]
        {
            "creator_courses",
            "creator_course_levels",
            "creator_course_prices",
            "creator_playlists",
            "creator_playlist_items"
        })
        {
            Assert.Contains(
                $"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY",
                sql,
                StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public void CreatorCourseEnrollmentsMigrationEnablesRowLevelSecurity()
    {
        var migrationPath = Path.Combine(
            AppContext.BaseDirectory, "Migrations",
            "20261207_creator_course_enrollments.sql");
        var sql = File.ReadAllText(migrationPath);

        Assert.Contains(
            "ALTER TABLE creator_course_enrollments ENABLE ROW LEVEL SECURITY",
            sql,
            StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void CreatorCourseEnrollmentsMigrationEnforcesLearnerCourseAndPaymentUniqueness()
    {
        var migrationPath = Path.Combine(
            AppContext.BaseDirectory, "Migrations",
            "20261207_creator_course_enrollments.sql");
        var sql = File.ReadAllText(migrationPath);

        Assert.Contains("UNIQUE (learner_user_id, course_id)", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("payment_transaction_id uuid NOT NULL UNIQUE", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("CHECK (status IN ('active','revoked'))", sql, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("REFERENCES marketplace_payment_transactions(id) ON DELETE RESTRICT", sql, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task CourseReviewFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorCourseStore(configuration);

        Assert.Equal("database_unavailable",
            await store.ReviewAsync(Guid.NewGuid(), Guid.NewGuid(), "published",
                CancellationToken.None));
    }

    [Fact]
    public async Task AssessmentAttemptStoreFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorCourseStore(configuration);

        var attemptId = await store.RecordLearnerAssessmentAttemptAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "assessment_1",
            new AssessmentGrade(1, 1m, 1m, true, 60m, "{}"),
            CancellationToken.None);

        Assert.Null(attemptId);
    }

    [Fact]
    public async Task AssessmentAttemptHistoryFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorCourseStore(configuration);

        Assert.Null(await store.ListLearnerAssessmentAttemptsAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "assessment_1",
            CancellationToken.None));
    }

    [Fact]
    public void AssessmentAttemptsMigrationEnablesRowLevelSecurity()
    {
        var migrationPath = Path.Combine(
            AppContext.BaseDirectory, "Migrations",
            "20261209_creator_course_assessment_attempts.sql");
        var sql = File.ReadAllText(migrationPath);

        Assert.Contains(
            "ALTER TABLE creator_course_assessment_attempts ENABLE ROW LEVEL SECURITY",
            sql,
            StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void StudentLevelProjectionKeepsLessonContentAndDoesNotExposeAssetIds()
    {
        var source = JsonNode.Parse("""
            {
              "id": "level-1",
              "media": [{"assetId":"private-level-asset"}],
              "units": [{
                "id": "unit-1",
                "media": [{"assetId":"private-unit-asset"}],
                "lessons": [{
                  "id": "lesson-1",
                  "media": [{"assetId":"private-lesson-asset"}],
                  "content": {"blocks": [
                    {"type":"text","text":{"ar":"درس آمن","en":"Safe lesson"}},
                    {"type":"image","assetId":"private-image-asset"},
                    {"type":"code","code":"print(1)"}
                  ]}
                }]
              }]
            }
            """)!.AsObject();

        var projected = CreatorCourseStore.ToStudentLevelDocument(source);
        var lesson = projected["units"]![0]!["lessons"]![0]!;
        var blocks = lesson["content"]!["blocks"]!.AsArray();

        Assert.Equal(2, blocks.Count);
        Assert.Equal("text", blocks[0]!["type"]!.GetValue<string>());
        Assert.Equal("code", blocks[1]!["type"]!.GetValue<string>());
        Assert.Null(projected["media"]);
        Assert.Null(projected["units"]![0]!["media"]);
        Assert.Null(lesson["media"]);
        Assert.False(projected.ToJsonString().Contains("private-", StringComparison.Ordinal));
    }
    [Fact]
    public async Task CreatorAuthoringMutationsFailClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorCourseStore(configuration);
        var userId = Guid.NewGuid();
        var courseId = Guid.NewGuid();
        var document = JsonNode.Parse("""
            {
              "documentType": "course",
              "id": "course-1",
              "slug": "course-1",
              "title": {"en":"Course"},
              "description": {"en":"Description"},
              "language": "en",
              "academic": {"stage":"basic","subjectId":"math"},
              "delivery": {"mode":"self_paced"},
              "visibility": "private",
              "levelRefs": [],
              "contentVersion": 1,
              "provenance": {"license":"all_rights_reserved","reviewStatus":"needs_review"}
            }
            """)!.AsObject();

        var (created, createError) = await store.CreateAsync(
            userId, (JsonObject)document.DeepClone(), CancellationToken.None);
        Assert.Null(created);
        Assert.Equal("database_unavailable", createError);

        var (updated, updateError) = await store.UpdateAsync(
            userId, courseId, 1, (JsonObject)document.DeepClone(), CancellationToken.None);
        Assert.Null(updated);
        Assert.Equal("database_unavailable", updateError);

        Assert.Equal("database_unavailable", await store.SubmitAsync(
            userId, courseId, CancellationToken.None));
        Assert.Equal("database_unavailable", await store.SetCoursePriceAsync(
            userId, courseId, "US", "USD", 1000, CancellationToken.None));
        Assert.Equal("database_unavailable", await store.CreateAssessmentAsync(
            userId, courseId, new JsonObject(), CancellationToken.None));
        Assert.Equal("database_unavailable", await store.CreateLevelAsync(
            userId, courseId, new JsonObject(), CancellationToken.None));
        Assert.Equal("database_unavailable", await store.UpdateLevelAsync(
            userId, courseId, "level-1", 1, new JsonObject(), CancellationToken.None));
    }

}
