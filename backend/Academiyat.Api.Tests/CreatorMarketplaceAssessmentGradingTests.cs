using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorMarketplaceAssessmentGradingTests
{
    [Fact]
    public void GradesPublishedCreatorCourseAssessmentUsingServerAnswerKey()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "approved"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "version": 3,
                "passThresholdPercent": 60,
                "questions": [{
                  "id": "question_01",
                  "type": "single_choice",
                  "points": 2,
                  "options": [
                    {"id":"option_01","text":{"ar":"أ","en":"A"}},
                    {"id":"option_02","text":{"ar":"ب","en":"B"}}
                  ],
                  "correctOptionIds": ["option_02"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1",
            new Dictionary<string, string[]> { ["question_01"] = ["option_02"] });

        Assert.Null(error);
        Assert.NotNull(grade);
        Assert.Equal(3, grade.AssessmentVersion);
        Assert.Equal(2m, grade.Score);
        Assert.Equal(2m, grade.MaxScore);
        Assert.True(grade.Passed);
    }

    [Fact]
    public void DoesNotGradeUnpublishedOrUnapprovedCreatorCourseAssessments()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "pending"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "questions": [{
                  "id": "question_01",
                  "type": "short_answer",
                  "correctTextAnswers": ["safe"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1",
            new Dictionary<string, string[]> { ["question_01"] = ["safe"] });

        Assert.Null(grade);
        Assert.Equal("course_not_published", error);
    }

    [Fact]
    public void RejectsUnknownQuestionAndAnswerIdentifiers()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "approved"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "questions": [{
                  "id": "question_01",
                  "type": "short_answer",
                  "correctTextAnswers": ["safe"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1",
            new Dictionary<string, string[]> { ["unknown_question"] = ["safe"] });

        Assert.Null(grade);
        Assert.Equal("unknown_question_answer", error);
    }
    [Fact]
    public void RejectsOversizedAssessmentAnswerPayload()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "approved"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "questions": [{
                  "id": "question_01",
                  "type": "short_answer",
                  "correctTextAnswers": ["safe"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1",
            new Dictionary<string, string[]> {
                ["question_01"] = [new string('x', 2049)]
            });

        Assert.Null(grade);
        Assert.Equal("invalid_answers", error);
    }

    [Fact]
    public void RejectsTooManyAnswersAndEmptyAnswerArrays()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "approved"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "questions": [{
                  "id": "question_01",
                  "type": "short_answer",
                  "correctTextAnswers": ["safe"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1",
            new Dictionary<string, string[]> { ["question_01"] = [] });

        Assert.Null(grade);
        Assert.Equal("invalid_answers", error);
    }


    [Fact]
    public void RejectsEmptyAssessmentAnswerMap()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        var grader = new AssessmentGradingService(
            builder.Environment, new ConfigurationBuilder().Build());
        var course = JsonNode.Parse("""
            {
              "status": "published",
              "visibility": "public",
              "provenance": {"reviewStatus": "approved"},
              "assessments": [{
                "id": "assessment_1",
                "status": "published",
                "questions": [{
                  "id": "question_01",
                  "type": "short_answer",
                  "correctTextAnswers": ["safe"]
                }]
              }]
            }
            """)!.AsObject();

        var (grade, error) = grader.GradeCreatorCourseAssessment(
            course, "assessment_1", new Dictionary<string, string[]>());

        Assert.Null(grade);
        Assert.Equal("invalid_answers", error);
    }


    [Fact]
    public void StudentAssessmentProjectionRemovesPrivateAnswerKeysWithoutMutatingSource()
    {
        var source = JsonNode.Parse("""
            {
              "id": "assessment_1",
              "questions": [
                {
                  "id": "choice_1",
                  "correctOptionId": "option_2",
                  "correctOptionIds": ["option_2"],
                  "options": [{"id":"option_1"},{"id":"option_2"}]
                },
                {
                  "id": "text_1",
                  "correctTextAnswers": ["private answer"]
                }
              ]
            }
            """)!.AsObject();

        var projected = CreatorCourseStore.ToStudentAssessment(source);

        Assert.Null(projected["questions"]![0]!["correctOptionId"]);
        Assert.Null(projected["questions"]![0]!["correctOptionIds"]);
        Assert.Null(projected["questions"]![1]!["correctTextAnswers"]);
        Assert.Equal("option_2", source["questions"]![0]!["correctOptionId"]!.GetValue<string>());
        Assert.Equal("private answer",
            source["questions"]![1]!["correctTextAnswers"]![0]!.GetValue<string>());
    }


}
