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
    public async Task Course_document_with_mismatched_identity_is_not_served()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(courseDirectory);
        await File.WriteAllTextAsync(Path.Combine(courseDirectory, "course.json"), """
        {
          "documentType": "course",
          "id": "different-course",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "levelRefs": []
        }
        """);

        var json = await _store.ReadCourseAsync(
            "academy-one", "course-one", CancellationToken.None);

        Assert.Null(json);
    }

    [Fact]
    public async Task Level_document_with_mismatched_identity_is_not_served()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        var levelsDirectory = Path.Combine(courseDirectory, "levels");
        Directory.CreateDirectory(levelsDirectory);
        await File.WriteAllTextAsync(Path.Combine(courseDirectory, "course.json"), """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "levelRefs": [{ "id": "level-one", "status": "published", "reviewStatus": "approved" }]
        }
        """);
        await File.WriteAllTextAsync(Path.Combine(levelsDirectory, "level-one.json"), """
        {
          "documentType": "level",
          "id": "different-level",
          "courseId": "course-one",
          "status": "published",
          "provenance": { "reviewStatus": "approved" },
          "units": []
        }
        """);

        var json = await _store.ReadLevelAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None);

        Assert.Null(json);
    }

    [Fact]
    public async Task Level_document_bound_to_another_course_is_not_served()
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        var levelsDirectory = Path.Combine(courseDirectory, "levels");
        Directory.CreateDirectory(levelsDirectory);
        await File.WriteAllTextAsync(Path.Combine(courseDirectory, "course.json"), """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "levelRefs": [{ "id": "level-one", "status": "published", "reviewStatus": "approved" }]
        }
        """);
        await File.WriteAllTextAsync(Path.Combine(levelsDirectory, "level-one.json"), """
        {
          "documentType": "level",
          "id": "level-one",
          "courseId": "different-course",
          "status": "published",
          "provenance": { "reviewStatus": "approved" },
          "units": []
        }
        """);

        var json = await _store.ReadLevelAsync(
            "academy-one", "course-one", "level-one", CancellationToken.None);

        Assert.Null(json);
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

    [Fact]
    public async Task Course_without_explicit_free_price_requires_checkout()
    {
        await WritePublishedCourseAsync(new JsonObject());

        var isFree = await _store.IsExplicitlyFreeCourseAsync(
            "academy-one", "course-one", CancellationToken.None);

        Assert.False(isFree);
    }

    [Fact]
    public async Task Explicit_zero_price_course_uses_free_enrollment_path()
    {
        await WritePublishedCourseAsync(new JsonObject
        {
            ["isFree"] = true,
            ["amountMinor"] = 0
        });

        var isFree = await _store.IsExplicitlyFreeCourseAsync(
            "academy-one", "course-one", CancellationToken.None);

        Assert.True(isFree);
    }

    [Theory]
    [InlineData(false, 0)]
    [InlineData(true, 1)]
    [InlineData(true, 100)]
    public async Task Paid_or_inconsistent_price_never_uses_free_enrollment_path(
        bool isFree, long amountMinor)
    {
        await WritePublishedCourseAsync(new JsonObject
        {
            ["isFree"] = isFree,
            ["amountMinor"] = amountMinor
        });

        var canEnrollForFree = await _store.IsExplicitlyFreeCourseAsync(
            "academy-one", "course-one", CancellationToken.None);

        Assert.False(canEnrollForFree);
    }

    private async Task WritePublishedCourseAsync(JsonObject pricing)
    {
        var courseDirectory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(courseDirectory);
        var course = new JsonObject
        {
            ["documentType"] = "course",
            ["id"] = "course-one",
            ["status"] = "published",
            ["visibility"] = "public",
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["pricing"] = pricing,
            ["levelRefs"] = new JsonArray()
        };
        await File.WriteAllTextAsync(
            Path.Combine(courseDirectory, "course.json"), course.ToJsonString());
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
