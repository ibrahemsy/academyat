using Academiyat.Api;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AssessmentGradingServiceTests : IDisposable
{
    private readonly string _root;
    private readonly AssessmentGradingService _service;

    public AssessmentGradingServiceTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "academiyat-assessment-tests", Guid.NewGuid().ToString("N"));
        var directory = Path.Combine(_root, "academies", "academy-one", "courses", "course-one");
        Directory.CreateDirectory(directory);
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
            .Build();
        _service = new AssessmentGradingService(new TestEnvironment(_root), configuration);
        File.WriteAllText(Path.Combine(directory, "course.json"), """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "assessments": [{
            "id": "assessment-one",
            "status": "published",
            "reviewStatus": "approved",
            "version": 1,
            "questions": [{
              "id": "question-one",
              "type": "short_answer",
              "correctTextAnswers": ["READY"]
            }]
          }]
        }
        """);
    }

    [Fact]
    public async Task Rejects_submission_with_too_many_answer_entries()
    {
        var answers = Enumerable.Range(0, 501)
            .ToDictionary(index => $"question-{index}", _ => new[] { "answer" });
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one", answers, CancellationToken.None);
        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Rejects_submission_with_oversized_answer_text()
    {
        var answers = new Dictionary<string, string[]>
        {
            ["question-one"] = [new string('A', 2049)]
        };
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one", answers, CancellationToken.None);
        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Rejects_submission_with_excessive_total_answer_text()
    {
        var answers = Enumerable.Range(0, 33)
            .ToDictionary(index => $"question-{index}", _ => new[] { new string('A', 2048) });
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one", answers, CancellationToken.None);
        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Rejects_submission_with_too_many_values_for_one_question()
    {
        var answers = new Dictionary<string, string[]>
        {
            ["question-one"] = Enumerable.Repeat("READY", 21).ToArray()
        };
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one", answers, CancellationToken.None);
        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Rejects_null_answer_collection_without_throwing()
    {
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one", null!, CancellationToken.None);
        Assert.Null(result.Grade);
        Assert.Equal("invalid_answers", result.Error);
    }

    [Fact]
    public async Task Grades_true_false_questions_using_the_selected_boolean_option()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        File.WriteAllText(coursePath, """
        {
          "documentType": "course",
          "id": "course-one",
          "status": "published",
          "visibility": "public",
          "provenance": { "reviewStatus": "approved" },
          "assessments": [{
            "id": "assessment-one",
            "status": "published",
            "reviewStatus": "approved",
            "version": 1,
            "passThresholdPercent": 70,
            "questions": [{
              "id": "question-one",
              "type": "true_false",
              "points": 1,
              "options": [
                { "id": "true", "text": "صح" },
                { "id": "false", "text": "خطأ" }
              ],
              "correctOptionIds": ["true"]
            }]
          }]
        }
        """);

        var correct = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]> { ["question-one"] = ["true"] },
            CancellationToken.None);
        Assert.NotNull(correct.Grade);
        Assert.True(correct.Grade!.Passed);
        Assert.Equal(1m, correct.Grade.Score);

        var incorrect = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]> { ["question-one"] = ["false"] },
            CancellationToken.None);
        Assert.NotNull(incorrect.Grade);
        Assert.False(incorrect.Grade!.Passed);
        Assert.Equal(0m, incorrect.Grade.Score);
    }


    [Fact]
    public async Task Rejects_assessment_attempt_when_a_required_question_is_unanswered()
    {
        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("required_question_unanswered", result.Error);
    }

    [Fact]
    public async Task Allows_an_explicitly_optional_question_to_be_unanswered()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        var document = JsonNode.Parse(await File.ReadAllTextAsync(coursePath))!.AsObject();
        document["assessments"]![0]!["questions"]![0]!["required"] = false;
        await File.WriteAllTextAsync(coursePath, document.ToJsonString());

        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.NotNull(result.Grade);
        Assert.Null(result.Error);
        Assert.Equal(0m, result.Grade!.Score);
        Assert.Equal(1m, result.Grade.MaxScore);
        Assert.False(result.Grade.Passed);
    }

    [Fact]
    public async Task Rejects_a_non_boolean_required_question_flag()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        var document = JsonNode.Parse(await File.ReadAllTextAsync(coursePath))!.AsObject();
        document["assessments"]![0]!["questions"]![0]!["required"] = "false";
        await File.WriteAllTextAsync(coursePath, document.ToJsonString());

        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]> { ["question-one"] = ["READY"] },
            CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("invalid_question_required_flag", result.Error);
    }

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }


    [Fact]
    public async Task Rejects_course_document_whose_identity_does_not_match_requested_course()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        var content = await File.ReadAllTextAsync(coursePath);
        await File.WriteAllTextAsync(coursePath, content.Replace("\"id\": \"course-one\"", "\"id\": \"different-course\"", StringComparison.Ordinal));

        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("course_not_published", result.Error);
    }

    [Fact]
    public async Task Rejects_level_document_whose_identity_does_not_match_requested_level()
    {
        var levels = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "levels");
        Directory.CreateDirectory(levels);
        await File.WriteAllTextAsync(Path.Combine(levels, "level-one.json"), """
        {
          "id": "different-level",
          "status": "published",
          "provenance": { "reviewStatus": "approved" },
          "assessments": []
        }
        """);

        var result = await _service.GradeLevelAssessmentAsync(
            "academy-one", "course-one", "level-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("level_not_published", result.Error);
    }


    [Fact]
    public async Task Rejects_oversized_assessment_content_document_before_parsing()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        await File.AppendAllTextAsync(coursePath, new string(' ', 5 * 1024 * 1024));

        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("content_document_too_large", result.Error);
    }

    [Fact]
    public async Task Rejects_assessment_with_more_than_500_questions()
    {
        var coursePath = Path.Combine(_root, "academies", "academy-one", "courses", "course-one", "course.json");
        var document = JsonNode.Parse(await File.ReadAllTextAsync(coursePath))!.AsObject();
        var questions = new JsonArray();
        for (var index = 0; index < 501; index++)
        {
            questions.Add(new JsonObject
            {
                ["id"] = $"question-{index}",
                ["type"] = "short_answer",
                ["correctTextAnswers"] = new JsonArray("READY")
            });
        }
        document["assessments"]![0]!["questions"] = questions;
        await File.WriteAllTextAsync(coursePath, document.ToJsonString());

        var result = await _service.GradeCourseAssessmentAsync(
            "academy-one", "course-one", "assessment-one",
            new Dictionary<string, string[]>(), CancellationToken.None);

        Assert.Null(result.Grade);
        Assert.Equal("assessment_has_too_many_questions", result.Error);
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
