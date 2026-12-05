using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AssessmentGradingServiceTests
{
    [Fact]
    public async Task GradeCourseAssessment_scores_single_choice_on_the_server()
    {
        using var fixture = new Fixture();
        fixture.WriteCourse("""
            {
              "status":"published",
              "visibility":"public",
              "provenance":{"reviewStatus":"approved"},
              "assessments":[{
                "id":"quiz-1","status":"published","version":3,"passThresholdPercent":70,
                "questions":[{
                  "id":"q1","type":"single_choice","points":2,
                  "options":[{"id":"a"},{"id":"b"}],
                  "correctOptionIds":["b"]
                }]
              }]
            }
            """);

        var (grade, error) = await fixture.Grader.GradeCourseAssessmentAsync(
            "academy-1", "course-1", "quiz-1",
            new Dictionary<string, string[]> { ["q1"] = ["b"] },
            CancellationToken.None);

        Assert.Null(error);
        Assert.NotNull(grade);
        Assert.Equal(3, grade.AssessmentVersion);
        Assert.Equal(2m, grade.Score);
        Assert.Equal(2m, grade.MaxScore);
        Assert.True(grade.Passed);
    }

    [Fact]
    public async Task GradeCourseAssessment_supports_multiple_choice_and_short_answers()
    {
        using var fixture = new Fixture();
        fixture.WriteCourse("""
            {
              "status":"published",
              "visibility":"public",
              "provenance":{"reviewStatus":"approved"},
              "assessments":[{
                "id":"quiz-2","status":"published",
                "questions":[
                  {"id":"q1","type":"multiple_choice","points":2,
                   "options":[{"id":"a"},{"id":"b"},{"id":"c"}],
                   "correctOptionIds":["a","c"]},
                  {"id":"q2","type":"short_answer","points":1,
                   "correctTextAnswers":["Open AI","Machine Learning"]}
                ]
              }]
            }
            """);

        var (grade, error) = await fixture.Grader.GradeCourseAssessmentAsync(
            "academy-1", "course-1", "quiz-2",
            new Dictionary<string, string[]>
            {
                ["q1"] = ["c", "a"],
                ["q2"] = ["  open   ai  "]
            },
            CancellationToken.None);

        Assert.Null(error);
        Assert.NotNull(grade);
        Assert.Equal(3m, grade.Score);
        Assert.Equal(3m, grade.MaxScore);
        Assert.True(grade.Passed);
    }

    [Fact]
    public async Task GradeCourseAssessment_rejects_unpublished_or_unapproved_content()
    {
        using var fixture = new Fixture();
        fixture.WriteCourse("""
            {
              "status":"published",
              "visibility":"public",
              "provenance":{"reviewStatus":"needs_review"},
              "assessments":[{
                "id":"quiz-3","status":"published",
                "questions":[{
                  "id":"q1","type":"single_choice","options":[{"id":"a"},{"id":"b"}],
                  "correctOptionIds":["a"]
                }]
              }]
            }
            """);

        var (grade, error) = await fixture.Grader.GradeCourseAssessmentAsync(
            "academy-1", "course-1", "quiz-3",
            new Dictionary<string, string[]> { ["q1"] = ["a"] },
            CancellationToken.None);

        Assert.Null(grade);
        Assert.Equal("course_not_published", error);
    }

    [Fact]
    public async Task GradeCourseAssessment_rejects_answers_for_unknown_questions()
    {
        using var fixture = new Fixture();
        fixture.WriteCourse("""
            {
              "status":"published",
              "visibility":"public",
              "provenance":{"reviewStatus":"approved"},
              "assessments":[{
                "id":"quiz-4","status":"published",
                "questions":[{
                  "id":"q1","type":"single_choice","options":[{"id":"a"},{"id":"b"}],
                  "correctOptionIds":["a"]
                }]
              }]
            }
            """);

        var (grade, error) = await fixture.Grader.GradeCourseAssessmentAsync(
            "academy-1", "course-1", "quiz-4",
            new Dictionary<string, string[]> { ["unknown"] = ["a"] },
            CancellationToken.None);

        Assert.Null(grade);
        Assert.Equal("unknown_question_answer", error);
    }

    private sealed class Fixture : IDisposable
    {
        private readonly string _root = Path.Combine(Path.GetTempPath(), "academiyat-assessment-tests-" + Guid.NewGuid().ToString("N"));

        public Fixture()
        {
            Directory.CreateDirectory(_root);
            var environment = new TestWebHostEnvironment { ContentRootPath = _root };
            var configuration = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?> { ["Content:Root"] = _root })
                .Build();
            Grader = new AssessmentGradingService(environment, configuration);
        }

        public AssessmentGradingService Grader { get; }

        public void WriteCourse(string json)
        {
            var directory = Path.Combine(_root, "academies", "academy-1", "courses", "course-1");
            Directory.CreateDirectory(directory);
            File.WriteAllText(Path.Combine(directory, "course.json"), json);
        }

        public void Dispose()
        {
            if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
        }
    }

    private sealed class TestWebHostEnvironment : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = string.Empty;
        public string EnvironmentName { get; set; } = Environments.Development;
        public string ContentRootPath { get; set; } = string.Empty;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
