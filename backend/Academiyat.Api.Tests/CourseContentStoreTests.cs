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
    private readonly CourseContentStore _store;

    public CourseContentStoreTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-public-content-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Content:Root"] = _root
            })
            .Build();
        _store = new CourseContentStore(new TestEnvironment(_root), configuration);
    }

    [Fact]
    public async Task Public_level_hides_draft_lessons_and_assessment_answers()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        var levelDirectory = Path.Combine(courseDirectory, "levels");
        Directory.CreateDirectory(levelDirectory);

        var course = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = "course-one",
            ["status"] = "published",
            ["visibility"] = "public",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["levelRefs"] = new JsonArray
            {
                new JsonObject { ["id"] = "level-one", ["status"] = "published", ["reviewStatus"] = "approved" }
            }
        };
        var level = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-one",
            ["courseId"] = "course-one",
            ["status"] = "published",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "unit-one",
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "published-lesson",
                            ["status"] = "published",
                            ["reviewStatus"] = "approved",
                            ["review"] = new JsonObject { ["internalNote"] = "private" }
                        },
                        new JsonObject { ["id"] = "draft-lesson", ["status"] = "draft", ["reviewStatus"] = "needs_review" }
                    }
                }
            },
            ["assessments"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "quiz-one",
                    ["status"] = "published",
                    ["questions"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "question-one",
                            ["prompt"] = "Question",
                            ["correctOptionIds"] = new JsonArray("option-a"),
                            ["correctTextAnswers"] = new JsonArray("secret"),
                            ["explanation"] = "private explanation",
                            ["options"] = new JsonArray()
                        }
                    }
                }
            }
        };

        await File.WriteAllTextAsync(
            Path.Combine(courseDirectory, "course.json"), course.ToJsonString());
        await File.WriteAllTextAsync(
            Path.Combine(levelDirectory, "level-one.json"), level.ToJsonString());

        var json = await _store.ReadLevelAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None);

        Assert.NotNull(json);
        var visible = JsonNode.Parse(json)!.AsObject();
        var lessons = visible["units"]![0]!["lessons"]!.AsArray();
        Assert.Single(lessons);
        Assert.Equal("published-lesson", lessons[0]!["id"]!.GetValue<string>());
        Assert.Null(lessons[0]!["review"]);
        var question = visible["assessments"]![0]!["questions"]![0]!.AsObject();
        Assert.Null(question["correctOptionIds"]);
        Assert.Null(question["correctTextAnswers"]);
        Assert.Null(question["explanation"]);
        Assert.Equal("Question", question["prompt"]!.GetValue<string>());
    }

    [Fact]
    public async Task Oversized_course_document_is_rejected_before_json_parsing()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(courseDirectory);
        var path = Path.Combine(courseDirectory, "course.json");
        await using (var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            stream.SetLength(32L * 1024 * 1024 + 1);

        var json = await _store.ReadCourseAsync(
            "academy-one", "course-one", CancellationToken.None);

        Assert.Null(json);
    }

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private sealed class TestEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = Path.Combine(contentRoot, "wwwroot");
        public string EnvironmentName { get; set; } = "Production";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
