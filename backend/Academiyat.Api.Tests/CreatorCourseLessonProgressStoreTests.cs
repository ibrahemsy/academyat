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
}
