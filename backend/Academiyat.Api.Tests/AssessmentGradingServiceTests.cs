using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AssessmentGradingServiceTests : IDisposable
{
    private readonly string _root;
    private readonly AssessmentGradingService _grader;

    public AssessmentGradingServiceTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-assessment-grading-tests", Guid.NewGuid().ToString("N"));
        var directory = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels");
        Directory.CreateDirectory(directory);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        _grader = new AssessmentGradingService(new TestEnvironment(_root), configuration);
        WriteLevel(directory);
    }

    [Fact]
    public async Task Grades_only_published_and_approved_assessments()
    {
        var (grade, error) = await _grader.GradeLevelAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            new Dictionary<string, string[]> { ["question-1"] = ["option-a"] },
            CancellationToken.None);

        Assert.Null(error);
        Assert.NotNull(grade);
        Assert.Equal(1m, grade!.Score);
        Assert.Equal(1m, grade.MaxScore);
        Assert.True(grade.Passed);
    }

    [Fact]
    public async Task Returns_configured_maximum_attempts_with_grade()
    {
        var (grade, error) = await _grader.GradeLevelAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            new Dictionary<string, string[]> { ["question-1"] = ["option-a"] },
            CancellationToken.None);

        Assert.Null(error);
        Assert.Equal(3, grade!.MaxAttempts);
    }

    [Fact]
    public async Task Rejects_invalid_maximum_attempt_setting()
    {
        var path = LevelPath();
        var level = JsonNode.Parse(await File.ReadAllTextAsync(path))!.AsObject();
        level["assessments"]![0]!["maxAttempts"] = 0;
        await File.WriteAllTextAsync(path, level.ToJsonString());

        var (grade, error) = await _grader.GradeLevelAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            new Dictionary<string, string[]> { ["question-1"] = ["option-a"] },
            CancellationToken.None);

        Assert.Null(grade);
        Assert.Equal("invalid_max_attempts", error);
    }

    [Fact]
    public async Task Rejects_published_assessment_that_has_not_been_approved()
    {
        var path = LevelPath();
        var level = JsonNode.Parse(await File.ReadAllTextAsync(path))!.AsObject();
        level["assessments"]![0]!["reviewStatus"] = "needs_review";
        await File.WriteAllTextAsync(path, level.ToJsonString());

        var (grade, error) = await _grader.GradeLevelAssessmentAsync(
            "programming", "sample-course", "level-1", "quiz-1",
            new Dictionary<string, string[]> { ["question-1"] = ["option-a"] },
            CancellationToken.None);

        Assert.Null(grade);
        Assert.Equal("assessment_not_published", error);
    }

    private string LevelPath() => Path.Combine(
        _root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");

    private void WriteLevel(string directory)
    {
        var level = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-1",
            ["courseId"] = "sample-course",
            ["status"] = "published",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["assessments"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "quiz-1",
                    ["status"] = "published",
                    ["reviewStatus"] = "approved",
                    ["version"] = 1,
                    ["passThresholdPercent"] = 70,
                    ["maxAttempts"] = 3,
                    ["questions"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "question-1",
                            ["type"] = "single_choice",
                            ["points"] = 1,
                            ["options"] = new JsonArray
                            {
                                new JsonObject { ["id"] = "option-a" },
                                new JsonObject { ["id"] = "option-b" }
                            },
                            ["correctOptionId"] = "option-a"
                        }
                    }
                }
            }
        };
        File.WriteAllText(LevelPath(), level.ToJsonString());
    }

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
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
