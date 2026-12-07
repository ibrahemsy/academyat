using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ContentAuthoringStoreLessonTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "academiyat-lesson-authoring-" + Guid.NewGuid().ToString("N"));

    public ContentAuthoringStoreLessonTests() => Directory.CreateDirectory(LevelDirectory());

    [Fact]
    public async Task Update_lesson_preserves_order_and_increments_content_and_level_versions()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"lesson-a","title":{"ar":"عنوان جديد","en":"attacker-title"},"content":{"blocks":[{"type":"text","text":{"ar":"محتوى جديد","en":"attacker-body"}},{"type":"code","code":"injected-code"}]},"media":{"videos":["attacker-video"]},"assessmentRefs":["attacker-quiz"],"prerequisites":["attacker-prerequisite"],"status":"published","reviewStatus":"approved"}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync("academy-a", "course-a", "level-a", "lesson-a", replacement, 4, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(5, result.Document!["version"]!.GetValue<int>());
        var savedLesson = result.Document["units"]![0]!["lessons"]![0]!;
        Assert.Equal(2000, savedLesson["order"]!.GetValue<int>());
        Assert.Equal(3, savedLesson["contentVersion"]!.GetValue<int>());
        Assert.Equal("needs_review", savedLesson["reviewStatus"]!.GetValue<string>());
        Assert.Equal("Original English title", savedLesson["title"]!["en"]!.GetValue<string>());
        Assert.Equal("video-original", savedLesson["media"]!["videos"]![0]!.GetValue<string>());
        Assert.Equal("pdf-original", savedLesson["media"]!["pdfs"]![0]!.GetValue<string>());
        Assert.Equal("quiz-original", savedLesson["assessmentRefs"]![0]!.GetValue<string>());
        Assert.Equal("prerequisite-original", savedLesson["prerequisites"]![0]!.GetValue<string>());
        Assert.Equal("draft", savedLesson["status"]!.GetValue<string>());
        Assert.Equal("محتوى جديد", savedLesson["content"]!["blocks"]![0]!["text"]!["ar"]!.GetValue<string>());
        Assert.Equal("Original English body", savedLesson["content"]!["blocks"]![0]!["text"]!["en"]!.GetValue<string>());
        Assert.Equal("code", savedLesson["content"]!["blocks"]![1]!["type"]!.GetValue<string>());
        Assert.Equal("original-code", savedLesson["content"]!["blocks"]![1]!["code"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_rejects_stale_level_version_without_writing()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"lesson-a","title":{"ar":"تعديل"},"content":{"blocks":[{"type":"text","text":{"ar":"نص صالح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync("academy-a", "course-a", "level-a", "lesson-a", replacement, 3, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("version_conflict", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath()))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("العنوان القديم", saved["units"]![0]!["lessons"]![0]!["title"]!["ar"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_selects_arabic_text_when_an_earlier_block_contains_only_english()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse(
            """{"id":"lesson-a","title":{"ar":"عنوان جديد"},"content":{"blocks":[{"type":"text","text":{"en":"English-only block"}},{"type":"text","text":{"ar":"النص العربي الصحيح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync(
            "academy-a", "course-a", "level-a", "lesson-a", replacement, 4, CancellationToken.None);

        Assert.True(result.Success);
        var savedLesson = result.Document!["units"]![0]!["lessons"]![0]!;
        Assert.Equal("النص العربي الصحيح", savedLesson["content"]!["blocks"]![0]!["text"]!["ar"]!.GetValue<string>());
        Assert.Equal("Original English body", savedLesson["content"]!["blocks"]![0]!["text"]!["en"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_updates_existing_arabic_block_after_english_only_block()
    {
        WriteLevel(4);
        var path = LevelPath();
        var level = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        var blocks = level["units"]![0]!["lessons"]![0]!["content"]!["blocks"]!.AsArray();
        blocks.Clear();
        blocks.Add(new JsonObject
        {
            ["type"] = "text",
            ["text"] = new JsonObject { ["en"] = "English-only introduction" }
        });
        blocks.Add(new JsonObject
        {
            ["type"] = "text",
            ["text"] = new JsonObject { ["ar"] = "النص العربي السابق", ["en"] = "Original English paragraph" }
        });
        File.WriteAllText(path, level.ToJsonString());

        var replacement = JsonNode.Parse(
            """{"id":"lesson-a","title":{"ar":"عنوان جديد"},"content":{"blocks":[{"type":"text","text":{"ar":"النص العربي المحدّث"}}]}}""")!.AsObject();
        var result = await CreateStore().UpdateLessonAsync(
            "academy-a", "course-a", "level-a", "lesson-a", replacement, 4, CancellationToken.None);

        Assert.True(result.Success);
        var savedBlocks = result.Document!["units"]![0]!["lessons"]![0]!["content"]!["blocks"]!.AsArray();
        Assert.Null(savedBlocks[0]!["text"]!["ar"]);
        Assert.Equal("English-only introduction", savedBlocks[0]!["text"]!["en"]!.GetValue<string>());
        Assert.Equal("النص العربي المحدّث", savedBlocks[1]!["text"]!["ar"]!.GetValue<string>());
        Assert.Equal("Original English paragraph", savedBlocks[1]!["text"]!["en"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_rejects_missing_content_without_writing()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"lesson-a","title":{"ar":"عنوان فقط"}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync(
            "academy-a", "course-a", "level-a", "lesson-a", replacement, 4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("lesson_content_required", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath()))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("العنوان القديم", saved["units"]![0]!["lessons"]![0]!["title"]!["ar"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_rejects_unknown_lesson_without_writing()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"lesson-missing","title":{"ar":"تعديل"},"content":{"blocks":[{"type":"text","text":{"ar":"نص صالح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync(
            "academy-a", "course-a", "level-a", "lesson-missing", replacement, 4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("lesson_not_found", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath()))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("العنوان القديم", saved["units"]![0]!["lessons"]![0]!["title"]!["ar"]!.GetValue<string>());
    }

    [Fact]
    public async Task Update_lesson_rejects_unsafe_identifier_without_writing()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"../outside","title":{"ar":"تعديل"},"content":{"blocks":[{"type":"text","text":{"ar":"نص صالح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync(
            "academy-a", "course-a", "level-a", "../outside", replacement, 4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_identifier", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath()))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
    }

    [Fact]
    public async Task Update_lesson_rejects_replacement_with_a_different_identifier()
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse("""{"id":"lesson-other","title":{"ar":"تعديل"},"content":{"blocks":[{"type":"text","text":{"ar":"نص صالح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync("academy-a", "course-a", "level-a", "lesson-a", replacement, 4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("lesson_id_mismatch", result.Error);
    }

    [Theory]
    [InlineData("../academy", "course-a", "level-a")]
    [InlineData("academy-a", "../course", "level-a")]
    [InlineData("academy-a", "course-a", "../level")]
    [InlineData(" academy-a", "course-a", "level-a")]
    public async Task Update_lesson_rejects_unsafe_parent_identifiers_without_writing(
        string academyId, string courseId, string levelId)
    {
        WriteLevel(4);
        var replacement = JsonNode.Parse(
            """{"id":"lesson-a","title":{"ar":"تعديل"},"content":{"blocks":[{"type":"text","text":{"ar":"نص صالح"}}]}}""")!.AsObject();

        var result = await CreateStore().UpdateLessonAsync(
            academyId, courseId, levelId, "lesson-a", replacement, 4, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_identifier", result.Error);
        var saved = JsonNode.Parse(File.ReadAllText(LevelPath()))!;
        Assert.Equal(4, saved["version"]!.GetValue<int>());
        Assert.Equal("العنوان القديم", saved["units"]![0]!["lessons"]![0]!["title"]!["ar"]!.GetValue<string>());
    }

    private void WriteLevel(int version)
    {
        var lesson = new JsonObject
        {
            ["id"] = "lesson-a",
            ["order"] = 2000,
            ["contentVersion"] = 2,
            ["title"] = new JsonObject { ["ar"] = "العنوان القديم", ["en"] = "Original English title" },
            ["content"] = new JsonObject
            {
                ["blocks"] = new JsonArray(
                    new JsonObject { ["type"] = "text", ["text"] = new JsonObject { ["ar"] = "النص القديم", ["en"] = "Original English body" } },
                    new JsonObject { ["type"] = "code", ["code"] = "original-code" })
            },
            ["media"] = new JsonObject
            {
                ["videos"] = new JsonArray("video-original"),
                ["pdfs"] = new JsonArray("pdf-original")
            },
            ["assessmentRefs"] = new JsonArray("quiz-original"),
            ["prerequisites"] = new JsonArray("prerequisite-original"),
            ["status"] = "draft",
            ["reviewStatus"] = "approved"
        };
        var document = new JsonObject
        {
            ["documentType"] = "level",
            ["id"] = "level-a",
            ["courseId"] = "course-a",
            ["version"] = version,
            ["status"] = "draft",
            ["units"] = new JsonArray(new JsonObject
            {
                ["id"] = "unit-a",
                ["lessons"] = new JsonArray(lesson)
            })
        };
        File.WriteAllText(LevelPath(), document.ToJsonString());
    }

    private string LevelDirectory() => Path.Combine(_root, "academies", "academy-a", "courses", "course-a", "levels");
    private string LevelPath() => Path.Combine(LevelDirectory(), "level-a.json");

    private ContentAuthoringStore CreateStore()
    {
        var environment = new TestEnvironment(_root);
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root }).Build();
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