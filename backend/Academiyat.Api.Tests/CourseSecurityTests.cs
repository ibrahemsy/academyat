using System.Text.Json;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseSecurityTests : IDisposable
{
    private readonly string _root;
    private readonly TestEnvironment _environment;
    private readonly IConfiguration _configuration;

    public CourseSecurityTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        _environment = new TestEnvironment(_root);
        _configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Content:Root"] = _root
            })
            .Build();
        WriteDocuments();
    }

    [Fact]
    public async Task Course_assessment_is_graded_on_the_server()
    {
        var grader = new AssessmentGradingService(_environment, _configuration);
        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["option-1"] },
            CancellationToken.None);

        Assert.Null(result.Error);
        Assert.NotNull(result.Grade);
        Assert.True(result.Grade.Passed);
        Assert.Equal(10m, result.Grade.Score);
        Assert.Equal(1, result.Grade.AssessmentVersion);
    }

    [Fact]
    public async Task Level_assessment_rejects_unknown_answer_options()
    {
        var grader = new AssessmentGradingService(_environment, _configuration);
        var result = await grader.GradeLevelAssessmentAsync(
            "programming", "sample-course", "level-1", "level-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["not-an-option"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_answer_option", result.Error);
    }

    [Fact]
    public async Task Course_assessment_cannot_be_graded_before_course_approval()
    {
        WriteCourse(status: "draft");
        var grader = new AssessmentGradingService(_environment, _configuration);
        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["option-1"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("course_not_published", result.Error);
    }

    [Fact]
    public async Task Assessment_returns_validation_error_for_malformed_course_json()
    {
        var path = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");
        File.WriteAllText(path, "{ invalid json");
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]>(),
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_content_document", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_unknown_question_types_instead_of_grading_them_as_choice()
    {
        RewriteCourseQuestion(question => question["type"] = "essay");
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["option-1"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("unsupported_question_type", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_non_numeric_question_points_without_throwing()
    {
        RewriteCourseQuestion(question => question["points"] = "ten");
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]>(),
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_question_points", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_duplicate_options_in_a_multiple_choice_submission()
    {
        RewriteCourseQuestion(question =>
        {
            question["type"] = "multiple_choice";
            question["correctOptionIds"] = new System.Text.Json.Nodes.JsonArray("option-1", "option-2");
        });
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["option-1", "option-1"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("duplicate_answer_option", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_null_answer_arrays_with_a_validation_error()
    {
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = null! },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_malformed_text_answer_key_entries()
    {
        RewriteCourseQuestion(question =>
        {
            question["type"] = "short_answer";
            question["correctTextAnswers"] = new System.Text.Json.Nodes.JsonArray(
                System.Text.Json.Nodes.JsonValue.Create("correct"),
                System.Text.Json.Nodes.JsonValue.Create(42));
        });
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]>(),
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_answer_key", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_multiple_values_for_short_answer_question()
    {
        RewriteCourseQuestion(question =>
        {
            question["type"] = "short_answer";
            question["correctTextAnswers"] = new System.Text.Json.Nodes.JsonArray("correct");
        });
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]> { ["q-1"] = ["correct", "also-correct"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("short_answer_accepts_one_answer", result.Error);
    }

    [Fact]
    public async Task Assessment_rejects_non_array_multiple_choice_answer_key()
    {
        RewriteCourseQuestion(question =>
        {
            question["type"] = "multiple_choice";
            question["correctOptionIds"] = "option-1";
        });
        var grader = new AssessmentGradingService(_environment, _configuration);

        var result = await grader.GradeCourseAssessmentAsync(
            "programming", "sample-course", "course-quiz",
            new Dictionary<string, string[]>(),
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_answer_key", result.Error);
    }

    private void RewriteCourseQuestion(Action<System.Text.Json.Nodes.JsonObject> rewrite)
    {
        var path = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");
        var document = System.Text.Json.Nodes.JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        var question = document["assessments"]![0]!["questions"]![0]!.AsObject();
        rewrite(question);
        File.WriteAllText(path, document.ToJsonString());
    }

    [Fact]
    public async Task Course_media_attachment_uses_versioned_course_document()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var assetId = Guid.NewGuid();
        var result = await store.AttachCourseMediaAssetAsync(
            "programming", "sample-course", assetId, "pdf", 1, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(2, result.Document?["contentVersion"]?.GetValue<int>());
        var path = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");
        using var saved = JsonDocument.Parse(await File.ReadAllTextAsync(path));
        var asset = saved.RootElement.GetProperty("media").GetProperty("pdfs")[0];
        Assert.Equal(assetId.ToString("N"), asset.GetProperty("assetId").GetString());
        Assert.Equal("course_resource", asset.GetProperty("placement").GetString());

        var stale = await store.AttachCourseMediaAssetAsync(
            "programming", "sample-course", Guid.NewGuid(), "video", 1, CancellationToken.None);
        Assert.False(stale.Success);
        Assert.Equal("version_conflict", stale.Error);
    }


    [Fact]
    public async Task Level_media_can_be_attached_to_a_unit_or_lesson_with_version_checks()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var unitAssetId = Guid.NewGuid();
        var unitResult = await store.AttachMediaAssetAsync(
            "programming", "sample-course", "level-1", "unit-1", null,
            unitAssetId, "pdf", 1, CancellationToken.None);

        Assert.True(unitResult.Success);
        Assert.Equal(2, unitResult.Document?["version"]?.GetValue<int>());
        var levelPath = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");
        using (var saved = JsonDocument.Parse(await File.ReadAllTextAsync(levelPath)))
        {
            var media = saved.RootElement.GetProperty("units")[0].GetProperty("media");
            Assert.Equal(unitAssetId.ToString("N"), media.GetProperty("pdfs")[0].GetProperty("assetId").GetString());
            Assert.Equal("unit_resource", media.GetProperty("pdfs")[0].GetProperty("placement").GetString());
        }

        var lessonAssetId = Guid.NewGuid();
        var lessonResult = await store.AttachMediaAssetAsync(
            "programming", "sample-course", "level-1", null, "lesson-1",
            lessonAssetId, "video", 2, CancellationToken.None);

        Assert.True(lessonResult.Success);
        Assert.Equal(3, lessonResult.Document?["version"]?.GetValue<int>());
        using (var saved = JsonDocument.Parse(await File.ReadAllTextAsync(levelPath)))
        {
            var media = saved.RootElement.GetProperty("units")[0]
                .GetProperty("lessons")[0].GetProperty("media");
            Assert.Equal(lessonAssetId.ToString("N"), media.GetProperty("videos")[0].GetProperty("assetId").GetString());
            Assert.True(media.GetProperty("videos")[0].GetProperty("streamingOnly").GetBoolean());
        }

        var stale = await store.AttachMediaAssetAsync(
            "programming", "sample-course", "level-1", null, "lesson-1",
            Guid.NewGuid(), "pdf", 1, CancellationToken.None);
        Assert.False(stale.Success);
        Assert.Equal("version_conflict", stale.Error);
    }

    [Fact]
    public async Task Level_mutation_rejects_orphaned_level_without_changing_its_file()
    {
        var coursePath = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "course.json");
        var course = System.Text.Json.Nodes.JsonNode.Parse(await File.ReadAllTextAsync(coursePath))!.AsObject();
        course["levelRefs"] = new System.Text.Json.Nodes.JsonArray();
        await File.WriteAllTextAsync(coursePath, course.ToJsonString());

        var store = new ContentAuthoringStore(_environment, _configuration);
        var result = await store.AttachMediaAssetAsync(
            "programming", "sample-course", "level-1", null, null,
            Guid.NewGuid(), "pdf", 1, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("course_level_reference_missing", result.Error);
        var levelPath = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");
        using var saved = JsonDocument.Parse(await File.ReadAllTextAsync(levelPath));
        Assert.Equal(1, saved.RootElement.GetProperty("version").GetInt32());
        Assert.False(saved.RootElement.TryGetProperty("media", out _));

        var replacementDocument = System.Text.Json.Nodes.JsonNode.Parse(
            await File.ReadAllTextAsync(levelPath))!.AsObject();
        replacementDocument["title"]!["ar"] = "عنوان معدل";
        var updateResult = await store.UpdateLevelAsync(
            "programming", "sample-course", "level-1", replacementDocument,
            1, CancellationToken.None);

        Assert.False(updateResult.Success);
        Assert.Equal("course_level_reference_missing", updateResult.Error);
        using var afterUpdate = JsonDocument.Parse(await File.ReadAllTextAsync(levelPath));
        Assert.Equal("المستوى الأول", afterUpdate.RootElement
            .GetProperty("title").GetProperty("ar").GetString());
        Assert.Equal(1, afterUpdate.RootElement.GetProperty("version").GetInt32());
    }

    [Fact]
    public async Task Live_meeting_url_is_returned_only_by_the_enrollment_session_feed()
    {
        var store = new CourseContentStore(_environment, _configuration);
        var sessions = await store.ReadLiveSessionsForEnrollmentAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);
        var publicLevel = await store.ReadLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);

        Assert.NotNull(sessions);
        using var parsed = JsonDocument.Parse(sessions);
        Assert.Single(parsed.RootElement.EnumerateArray());
        Assert.Equal("https://meet.google.com/abc-defg-hij",
            parsed.RootElement[0].GetProperty("meetingUrl").GetString());
        Assert.NotNull(publicLevel);
        Assert.DoesNotContain("meetingUrl", publicLevel);
    }

    [Fact]
    public async Task Instructor_live_session_is_versioned_and_stored_as_scheduled()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var session = new System.Text.Json.Nodes.JsonObject
        {
            ["id"] = "meet-valid-1",
            ["provider"] = "google_meet",
            ["title"] = new System.Text.Json.Nodes.JsonObject { ["ar"] = "جلسة مباشرة", ["en"] = "Live session" },
            ["meetingUrl"] = "https://meet.google.com/abc-defg-hij",
            ["startsAt"] = "2026-12-06T10:00:00Z",
            ["endsAt"] = "2026-12-06T11:00:00Z"
        };
        var result = await store.AddLiveSessionAsync(
            "programming", "sample-course", "level-1", session, 1, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(2, result.Document?["version"]?.GetValue<int>());
        var path = Path.Combine(_root, "academies", "programming", "courses", "sample-course", "levels", "level-1.json");
        using var saved = JsonDocument.Parse(await File.ReadAllTextAsync(path));
        var added = saved.RootElement.GetProperty("liveSessions")
            .EnumerateArray().Single(item => item.GetProperty("id").GetString() == "meet-valid-1");
        Assert.Equal("scheduled", added.GetProperty("status").GetString());
        Assert.Equal("google_meet", added.GetProperty("provider").GetString());
    }

    [Fact]
    public async Task Live_session_creation_accepts_only_google_meet_https_links()
    {
        var store = new ContentAuthoringStore(_environment, _configuration);
        var invalid = new System.Text.Json.Nodes.JsonObject
        {
            ["id"] = "meet-invalid",
            ["provider"] = "google_meet",
            ["title"] = new System.Text.Json.Nodes.JsonObject { ["ar"] = "جلسة", ["en"] = "Session" },
            ["meetingUrl"] = "https://example.com/meeting",
            ["startsAt"] = "2026-12-06T10:00:00Z",
            ["endsAt"] = "2026-12-06T11:00:00Z"
        };
        var result = await store.AddLiveSessionAsync(
            "programming", "sample-course", "level-1", invalid, 1, CancellationToken.None);
        Assert.False(result.Success);
        Assert.Equal("invalid_google_meet_url", result.Error);
    }

    [Fact]
    public async Task Public_documents_never_expose_answer_keys_or_review_notes()
    {
        var store = new CourseContentStore(_environment, _configuration);
        var courseJson = await store.ReadCourseAsync(
            "programming", "sample-course", CancellationToken.None);
        var levelJson = await store.ReadLevelAsync(
            "programming", "sample-course", "level-1", CancellationToken.None);

        Assert.NotNull(courseJson);
        Assert.NotNull(levelJson);
        var sensitiveAnswerKeyFields = new[]
        {
            "correctOptionId", "correctOptionIds", "correctIndex", "answer", "answers",
            "correctAnswer", "correctAnswers", "correctTextAnswers", "solution", "explanation"
        };
        foreach (var field in sensitiveAnswerKeyFields)
        {
            Assert.DoesNotContain($"\\\"{field}\\\"", courseJson, StringComparison.Ordinal);
            Assert.DoesNotContain($"\\\"{field}\\\"", levelJson, StringComparison.Ordinal);
        }
        Assert.Contains("option-1", courseJson);
        Assert.Contains("option-2", courseJson);
        Assert.Contains("option-1", levelJson);
        Assert.Contains("option-2", levelJson);
        Assert.DoesNotContain("private reviewer note", levelJson);
        using var level = JsonDocument.Parse(levelJson);
        var lesson = level.RootElement.GetProperty("units")[0].GetProperty("lessons")[0];
        Assert.False(lesson.TryGetProperty("reviewStatus", out _));
        Assert.False(lesson.TryGetProperty("review", out _));
    }


    [Fact]
    public async Task Private_media_store_rejects_storage_inside_web_root()
    {
        var webRoot = Path.Combine(_root, "wwwroot");
        var environment = new TestEnvironment(_root) { WebRootPath = webRoot };
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Media:Root"] = Path.Combine(webRoot, "uploads")
            })
            .Build();
        var store = new PrivateMediaStore(environment, configuration);
        await using var stream = new MemoryStream("%PDF-test"u8.ToArray());
        var file = new FormFile(stream, 0, stream.Length, "file", "lesson.pdf")
        {
            Headers = new HeaderDictionary(),
            ContentType = "application/pdf"
        };

        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            store.SaveAsync(file, "programming", Guid.NewGuid(), ".pdf", CancellationToken.None));
    }

    private void WriteDocuments(string status = "published")
    {
        var coursePath = Path.Combine(_root, "academies", "programming", "courses", "sample-course");
        Directory.CreateDirectory(Path.Combine(coursePath, "levels"));
        WriteCourse(status);
        var level = new
        {
            schemaVersion = "1.0.0",
            documentType = "level",
            id = "level-1",
            courseId = "sample-course",
            title = new { ar = "المستوى الأول", en = "Level one" },
            status = "published",
            version = 1,
            units = new[]
            {
                new
                {
                    id = "unit-1",
                    title = new { ar = "الوحدة الأولى", en = "Unit one" },
                    lessons = new[]
                    {
                        new
                        {
                            id = "lesson-1",
                            title = new { ar = "الدرس الأول", en = "Lesson one" },
                            status = "published",
                            reviewStatus = "approved",
                            review = new { note = "private reviewer note" },
                            content = new { blocks = Array.Empty<object>() }
                        }
                    }
                }
            },
            assessments = new[] { Assessment("level-quiz") },
            liveSessions = new[]
            {
                new
                {
                    id = "meet-1",
                    provider = "google_meet",
                    title = new { ar = "جلسة مباشرة", en = "Live session" },
                    startsAt = "2026-12-06T10:00:00Z",
                    endsAt = "2026-12-06T11:00:00Z",
                    meetingUrl = "https://meet.google.com/abc-defg-hij",
                    status = "scheduled"
                },
                new
                {
                    id = "meet-draft",
                    provider = "google_meet",
                    title = new { ar = "مسودة", en = "Draft" },
                    startsAt = "2026-12-07T10:00:00Z",
                    endsAt = "2026-12-07T11:00:00Z",
                    meetingUrl = "https://meet.google.com/secret-room",
                    status = "draft"
                }
            },
            provenance = new { license = "owned", reviewStatus = "approved" }
        };
        File.WriteAllText(
            Path.Combine(coursePath, "levels", "level-1.json"),
            JsonSerializer.Serialize(level));
    }

    private void WriteCourse(string status)
    {
        var coursePath = Path.Combine(_root, "academies", "programming", "courses", "sample-course");
        Directory.CreateDirectory(Path.Combine(coursePath, "levels"));
        var course = new
        {
            schemaVersion = "1.0.0",
            documentType = "course",
            id = "sample-course",
            status,
            visibility = "public",
            contentVersion = 1,
            academic = new { stage = "professional" },
            levelRefs = new[]
            {
                new
                {
                    id = "level-1",
                    path = "levels/level-1.json",
                    title = new { ar = "المستوى الأول", en = "Level one" },
                    order = 1000,
                    status = "published",
                    reviewStatus = "approved",
                    version = 1
                }
            },
            assessments = new[] { Assessment("course-quiz") },
            provenance = new { license = "owned", reviewStatus = "approved" }
        };
        File.WriteAllText(Path.Combine(coursePath, "course.json"), JsonSerializer.Serialize(course));
    }

    private static object Assessment(string id) => new
    {
        id,
        title = new { ar = "اختبار", en = "Quiz" },
        status = "published",
        version = 1,
        passThresholdPercent = 70,
        questions = new[]
        {
            new
            {
                id = "q-1",
                type = "single_choice",
                prompt = new { ar = "اختر الإجابة", en = "Choose the answer" },
                options = new[]
                {
                    new { id = "option-1", text = new { ar = "صحيح", en = "Correct" } },
                    new { id = "option-2", text = new { ar = "خطأ", en = "Wrong" } }
                },
                correctOptionId = "option-1",
                correctOptionIds = new[] { "option-1" },
                correctIndex = 0,
                answer = "option-1",
                answers = new[] { "option-1" },
                correctAnswer = "option-1",
                correctAnswers = new[] { "option-1" },
                correctTextAnswers = new[] { "الإجابة السرية" },
                solution = new { ar = "حل داخلي", en = "Private solution" },
                explanation = new { ar = "شرح داخلي", en = "Private explanation" },
                points = 10
            }
        }
    };

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    private sealed class TestEnvironment(string contentRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = Path.Combine(contentRoot, "wwwroot");
        public string EnvironmentName { get; set; } = "Development";
        public string ContentRootPath { get; set; } = contentRoot;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
