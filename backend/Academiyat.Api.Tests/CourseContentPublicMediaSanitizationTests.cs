using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseContentPublicMediaSanitizationTests : IDisposable
{
    private readonly string _root = Path.Combine(
        Path.GetTempPath(), "academiyat-public-media-tests-" + Guid.NewGuid().ToString("N"));

    public CourseContentPublicMediaSanitizationTests()
    {
        Directory.CreateDirectory(Path.Combine(_root, "academies", "academy-1", "courses", "course-1", "levels"));
        File.WriteAllText(CoursePath, """
        {
          "id":"course-1",
          "status":"published",
          "visibility":"public",
          "provenance":{"reviewStatus":"approved"},
          "media":{"pdfs":[{"assetId":"private-course-asset","storageKey":"private/course.pdf"}]},
          "levelRefs":[{"id":"level-1","status":"published","reviewStatus":"approved"}]
        }
        """);
        File.WriteAllText(LevelPath, """
        {
          "id":"level-1",
          "status":"published",
          "provenance":{"reviewStatus":"approved"},
          "media":{"videos":[{"assetId":"private-level-asset"}]},
          "units":[{
            "id":"unit-1",
            "media":{"pdfs":[{"assetId":"private-unit-asset"}]},
            "lessons":[{
              "id":"lesson-1",
              "status":"published",
              "reviewStatus":"approved",
              "media":{"videos":[{"assetId":"private-lesson-asset","signedUrl":"https://private.invalid/video"}]},
              "content":{"blocks":[
                {"type":"text","text":"visible","assetId":"private-text-asset","storageKey":"private/text"},
                {"type":"image","assetId":"private-inline-image"},
                {"type":"code","code":"print(1)","downloadUrl":"https://private.invalid/file"}
              ]}
            }]
          }]
        }
        """);
    }

    private string CoursePath => Path.Combine(_root, "academies", "academy-1", "courses", "course-1", "course.json");
    private string LevelPath => Path.Combine(_root, "academies", "academy-1", "courses", "course-1", "levels", "level-1.json");

    [Fact]
    public async Task Public_course_and_level_responses_do_not_disclose_private_media_references()
    {
        var environment = new TestEnvironment(_root);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        var store = new CourseContentStore(environment, configuration);

        var course = await store.ReadCourseAsync("academy-1", "course-1", CancellationToken.None);
        var level = await store.ReadLevelAsync("academy-1", "course-1", "level-1", CancellationToken.None);

        Assert.NotNull(course);
        Assert.NotNull(level);
        Assert.DoesNotContain("private-course-asset", course);
        Assert.DoesNotContain("private-course-asset", level);
        Assert.DoesNotContain("private-level-asset", level);
        Assert.DoesNotContain("private-unit-asset", level);
        Assert.DoesNotContain("private-lesson-asset", level);
        Assert.DoesNotContain("private-inline-image", level);
        Assert.DoesNotContain("private-text-asset", level);
        Assert.DoesNotContain("private/text", level);
        Assert.DoesNotContain("private.invalid", level);
        Assert.DoesNotContain("\"media\"", level);
        Assert.DoesNotContain("\"type\":\"image\"", level);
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
