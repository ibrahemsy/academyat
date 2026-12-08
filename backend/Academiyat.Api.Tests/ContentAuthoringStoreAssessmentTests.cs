using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentAuthoringStoreAssessmentTests : IDisposable
{
    private readonly string _root = Path.Combine(
        Path.GetTempPath(), "academiyat-assessment-authoring-" + Guid.NewGuid().ToString("N"));

    public ContentAuthoringStoreAssessmentTests()
    {
        Directory.CreateDirectory(Path.Combine(_root, "academies", "academy-a", "courses", "course-a", "levels"));
    }

    [Fact]
    public async Task Update_assessment_updates_level_and_assessment_versions()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"status":"draft","reviewStatus":"needs_review","questions":[{"id":"q-1","prompt":"old"}]}""");

        var result = await CreateStore().UpdateAssessmentAsync(
            "academy-a", "course-a", "level-a", "quiz-a",
            JsonNode.Parse("""
            {"id":"quiz-a","version":999,"status":"published","reviewStatus":"approved","questions":[{"id":"q-1","prompt":"new"}]}
            """)!.AsObject(),
            4, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(5, result.Document!["version"]!.GetValue<int>());
        Assert.Equal(3, result.Document["assessments"]![0]!["version"]!.GetValue<int>());
        Assert.Equal("draft", result.Document["assessments"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("needs_review", result.Document["assessments"]![0]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("new", result.Document["assessments"]![0]!["questions"]![0]!["prompt"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_assessment_rejects_duplicate_question_ids_without_writing()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");

        var result = await CreateStore().UpdateAssessmentAsync(
            "academy-a", "course-a", "level-a", "quiz-a",
            JsonNode.Parse("""
            {"id":"quiz-a","questions":[{"id":"same"},{"id":"same"}]}
            """)!.AsObject(),
            4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("question_ids_must_be_unique", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath("level-a")))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal(2, saved["assessments"]![0]!["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_assessment_rejects_questions_without_identifiers_without_writing()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");

        var result = await CreateStore().UpdateAssessmentAsync(
            "academy-a", "course-a", "level-a", "quiz-a",
            JsonNode.Parse("""{"id":"quiz-a","questions":[{"prompt":"missing id"}]}""")!.AsObject(),
            4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("question_ids_must_be_unique", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath("level-a")))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("q-1", saved["assessments"]![0]!["questions"]![0]!["id"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_assessment_rejects_invalid_academy_identifier()
    {
        var result = await CreateStore().UpdateAssessmentAsync(
            "academy/a", "course-a", "level-a", "quiz-a",
            JsonNode.Parse("""{"id":"quiz-a","questions":[{"id":"q-1"}]}""")!.AsObject(),
            4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_identifier", result.Error);
    }

    [Fact]
    public async Task Update_assessment_rejects_stale_level_version()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");

        var result = await CreateStore().UpdateAssessmentAsync(
            "academy-a", "course-a", "level-a", "quiz-a",
            JsonNode.Parse("""{"id":"quiz-a","questions":[{"id":"q-1"}]}""")!.AsObject(),
            3, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("version_conflict", result.Error);
    }

    [Fact]
    public async Task Update_course_cannot_forge_publication_or_replace_server_owned_levels()
    {
        WriteCourse("""
        {"documentType":"course","id":"course-a","contentVersion":3,"status":"draft","visibility":"private","createdAt":"2026-01-01T00:00:00Z","provenance":{"license":"cc-by","reviewStatus":"needs_review"},"academic":{"stage":"professional"},"levelRefs":[{"id":"level-existing","version":2}]}
        """);
        var catalogDirectory = Path.Combine(_root, "catalog");
        Directory.CreateDirectory(catalogDirectory);
        File.WriteAllText(Path.Combine(catalogDirectory, "courses-index.json"), """
        {"academies":[{"id":"academy-a","stage":"professional"}],"courses":[{"id":"course-a","academyId":"academy-a","levelCount":1}]}
        """);

        var result = await CreateStore().UpdateCourseAsync(
            "academy-a", "course-a",
            JsonNode.Parse("""
            {"documentType":"course","id":"course-a","contentVersion":999,"status":"published","visibility":"public","createdAt":"2030-01-01T00:00:00Z","provenance":{"license":"public-domain","reviewStatus":"approved"},"academic":{"stage":"professional"},"levelRefs":[{"id":"attacker-level"}],"title":{"ar":"عنوان محدث"}}
            """)!.AsObject(),
            3, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(4, result.Document!["contentVersion"]!.GetValue<int>());
        Assert.Equal("draft", result.Document["status"]!.GetValue<string>());
        Assert.Equal("private", result.Document["visibility"]!.GetValue<string>());
        Assert.Equal("cc-by", result.Document["provenance"]!["license"]!.GetValue<string>());
        Assert.Equal("needs_review", result.Document["provenance"]!["reviewStatus"]!.GetValue<string>());
        Assert.Equal("2026-01-01T00:00:00Z", result.Document["createdAt"]!.GetValue<string>());
        Assert.Equal("level-existing", result.Document["levelRefs"]![0]!["id"]!.GetValue<string>());
        Assert.Equal("عنوان محدث", result.Document["title"]!["ar"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_level_updates_parent_reference_and_versions_together()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");
        WriteCourse("""{"documentType":"course","id":"course-a","contentVersion":7,"levelRefs":[{"id":"level-a","title":"Old title","version":4,"status":"draft"}]}""");

        var result = await CreateStore().UpdateLevelAsync(
            "academy-a", "course-a", "level-a",
            JsonNode.Parse("""
            {"documentType":"level","id":"level-a","courseId":"course-a","version":4,"status":"draft","title":{"ar":"عنوان جديد"},"provenance":{"reviewStatus":"needs_review"},"units":[],"assessments":[]}
            """)!.AsObject(),
            4, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(5, result.Document!["version"]!.GetValue<int>());
        var savedCourse = JsonNode.Parse(File.ReadAllText(CoursePath()))!;
        Assert.Equal(8, savedCourse["contentVersion"]!.GetValue<int>());
        Assert.Equal(5, savedCourse["levelRefs"]![0]!["version"]!.GetValue<int>());
        Assert.Equal("عنوان جديد", savedCourse["levelRefs"]![0]!["title"]!["ar"]!.GetValue<string>());
        Assert.Equal("needs_review", savedCourse["levelRefs"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_level_cannot_forge_publication_or_provenance_metadata()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");
        var levelPath = LevelPath("level-a");
        var stored = JsonNode.Parse(File.ReadAllText(levelPath))!.AsObject();
        stored["provenance"] = new JsonObject
        {
            ["license"] = "cc-by",
            ["reviewStatus"] = "needs_review"
        };
        File.WriteAllText(levelPath, stored.ToJsonString());
        WriteCourse("""{"documentType":"course","id":"course-a","contentVersion":7,"levelRefs":[{"id":"level-a","title":"Old title","version":4,"status":"draft","reviewStatus":"needs_review"}]}""");

        var result = await CreateStore().UpdateLevelAsync(
            "academy-a", "course-a", "level-a",
            JsonNode.Parse("""
            {"documentType":"level","id":"level-a","courseId":"course-a","version":4,"status":"published","title":{"ar":"عنوان معدل"},"provenance":{"license":"public-domain","reviewStatus":"approved"},"units":[],"assessments":[]}
            """)!.AsObject(),
            4, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("draft", result.Document!["status"]!.GetValue<string>());
        Assert.Equal("cc-by", result.Document["provenance"]!["license"]!.GetValue<string>());
        Assert.Equal("needs_review", result.Document["provenance"]!["reviewStatus"]!.GetValue<string>());
        var savedCourse = JsonNode.Parse(File.ReadAllText(CoursePath()))!;
        Assert.Equal("draft", savedCourse["levelRefs"]![0]!["status"]!.GetValue<string>());
        Assert.Equal("needs_review", savedCourse["levelRefs"]![0]!["reviewStatus"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_level_rejects_missing_parent_reference_without_writing_level()
    {
        WriteLevel(4, """{"id":"quiz-a","version":2,"questions":[{"id":"q-1"}]}""");
        WriteCourse("""{"documentType":"course","id":"course-a","contentVersion":1,"levelRefs":[]}""");

        var result = await CreateStore().UpdateLevelAsync(
            "academy-a", "course-a", "level-a",
            JsonNode.Parse("""
            {"documentType":"level","id":"level-a","courseId":"course-a","version":4,"status":"published","units":[],"assessments":[]}
            """)!.AsObject(),
            4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("course_level_reference_missing", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath("level-a")))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("quiz-a", saved["assessments"]![0]!["id"]!.GetValue<string>());
    }

    private string CoursePath() =>
        Path.Combine(_root, "academies", "academy-a", "courses", "course-a", "course.json");

    private void WriteCourse(string course)
    {
        var path = Path.Combine(_root, "academies", "academy-a", "courses", "course-a", "course.json");
        File.WriteAllText(path, JsonNode.Parse(course)!.ToJsonString());
    }

    private void WriteLevel(int version, string assessment)
    {
        var path = LevelPath("level-a");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var document = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-a",
            ["courseId"] = "course-a",
            ["version"] = version,
            ["status"] = "draft",
            ["provenance"] = new JsonObject
            {
                ["license"] = "unknown",
                ["reviewStatus"] = "needs_review"
            },
            ["assessments"] = new JsonArray(JsonNode.Parse(assessment)),
            ["units"] = new JsonArray()
        };
        File.WriteAllText(path, document.ToJsonString());
    }

    private string LevelPath(string levelId) =>
        Path.Combine(_root, "academies", "academy-a", "courses", "course-a", "levels", levelId + ".json");

    private ContentAuthoringStore CreateStore()
    {
        var environment = new TestEnvironment(_root);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        return new ContentAuthoringStore(environment, configuration);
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
