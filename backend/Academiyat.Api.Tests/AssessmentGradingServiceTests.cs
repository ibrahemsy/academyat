using Academiyat.Api;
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
