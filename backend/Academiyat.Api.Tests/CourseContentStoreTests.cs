using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseContentStoreTests : IDisposable
{
    private readonly string _root;
    private readonly TestEnvironment _environment;
    private readonly IConfiguration _configuration;

    public CourseContentStoreTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-public-content-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        _environment = new TestEnvironment(_root);
        _configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        WriteFixtures();
    }

    [Fact]
    public async Task Public_level_hides_answer_keys_and_explanations_but_keeps_questions()
    {
        var store = new CourseContentStore(_environment, _configuration);

        var json = await store.ReadLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);

        Assert.NotNull(json);
        var level = JsonNode.Parse(json!)!.AsObject();
        var assessment = level["assessments"]![0]!.AsObject();
        var question = assessment["questions"]![0]!.AsObject();

        Assert.Equal("quiz-1", assessment["id"]!.GetValue<string>());
        Assert.Equal("question-1", question["id"]!.GetValue<string>());
        Assert.NotNull(question["options"]);
        Assert.Null(question["correctOptionId"]);
        Assert.Null(question["correctOptionIds"]);
        Assert.Null(question["correctTextAnswers"]);
        Assert.Null(question["answer"]);
        Assert.Null(question["solution"]);
        Assert.Null(question["explanation"]);
    }

    [Fact]
    public async Task Public_level_excludes_unpublished_assessments_and_lessons()
    {
        var levelPath = LevelPath();
        var level = JsonNode.Parse(await File.ReadAllTextAsync(levelPath))!.AsObject();
        level["assessments"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "draft-quiz",
            ["status"] = "draft",
            ["questions"] = new JsonArray()
        });
        level["units"]![0]!["lessons"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "draft-lesson",
            ["status"] = "draft",
            ["reviewStatus"] = "needs_review"
        });
        level["assessments"]!.AsArray().Add(new JsonObject
        {
            ["id"] = "unreviewed-quiz",
            ["status"] = "published",
            ["reviewStatus"] = "needs_review",
            ["questions"] = new JsonArray()
        });
        File.WriteAllText(levelPath, level.ToJsonString());

        var store = new CourseContentStore(_environment, _configuration);
        var json = await store.ReadLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);

        Assert.NotNull(json);
        var visible = JsonNode.Parse(json!)!.AsObject();
        Assert.Single(visible["assessments"]!.AsArray());
        Assert.DoesNotContain(visible["assessments"]!.AsArray(),
            item => item?["id"]?.GetValue<string>() == "draft-quiz");
        Assert.DoesNotContain(visible["assessments"]!.AsArray(),
            item => item?["id"]?.GetValue<string>() == "unreviewed-quiz");
        Assert.DoesNotContain(visible["units"]![0]!["lessons"]!.AsArray(),
            item => item?["id"]?.GetValue<string>() == "draft-lesson");
    }

    private void WriteFixtures()
    {
        var directory = Path.GetDirectoryName(LevelPath())!;
        Directory.CreateDirectory(directory);

        var course = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = "sample-course",
            ["status"] = "published",
            ["visibility"] = "public",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["levelRefs"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "level-1",
                    ["status"] = "published",
                    ["reviewStatus"] = "approved"
                }
            },
            ["assessments"] = new JsonArray()
        };
        File.WriteAllText(CoursePath(), course.ToJsonString());

        var level = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-1",
            ["courseId"] = "sample-course",
            ["status"] = "published",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "unit-1",
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "lesson-1",
                            ["status"] = "published",
                            ["reviewStatus"] = "approved"
                        }
                    }
                }
            },
            ["assessments"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "quiz-1",
                    ["status"] = "published",
                    ["reviewStatus"] = "approved",
                    ["questions"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "question-1",
                            ["type"] = "single_choice",
                            ["prompt"] = new JsonObject { ["ar"] = "اختر الإجابة" },
                            ["options"] = new JsonArray
                            {
                                new JsonObject { ["id"] = "a", ["text"] = new JsonObject { ["ar"] = "أ" } },
                                new JsonObject { ["id"] = "b", ["text"] = new JsonObject { ["ar"] = "ب" } }
                            },
                            ["correctOptionId"] = "a",
                            ["correctOptionIds"] = new JsonArray("a"),
                            ["correctTextAnswers"] = new JsonArray(JsonValue.Create("answer")),
                            ["answer"] = "secret",
                            ["solution"] = "secret solution",
                            ["explanation"] = "secret explanation"
                        }
                    }
                }
            }
        };
        File.WriteAllText(LevelPath(), level.ToJsonString());
    }

    private string CoursePath() =>
        Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");

    private string LevelPath() =>
        Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");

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
