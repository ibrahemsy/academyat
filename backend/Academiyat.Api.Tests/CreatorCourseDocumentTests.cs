using System.Text.Json.Nodes;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorCourseDocumentTests
{
    private static JsonObject ValidDocument() => JsonNode.Parse("""
    {
      "schemaVersion": "1.0.0",
      "documentType": "course",
      "id": "intro-programming",
      "slug": "intro-programming",
      "title": { "ar": "مقدمة البرمجة", "en": "Introduction to Programming" },
      "description": { "ar": "وصف الدورة", "en": "Course description" },
      "academic": { "stage": "professional", "subjectId": "programming" },
      "delivery": { "mode": "self_paced" },
      "status": "draft",
      "visibility": "private",
      "language": "ar",
      "levelRefs": [],
      "contentVersion": 1,
      "provenance": { "license": "CC-BY-4.0", "reviewStatus": "needs_review" }
    }
    """)!.AsObject();

    [Fact]
    public void IsValidCourseDocument_AcceptsCanonicalLocalizedCourseDocument()
    {
        Assert.True(CreatorCourseStore.IsValidCourseDocument(ValidDocument()));
    }

    [Fact]
    public void IsValidCourseDocument_RejectsMissingLevelReferences()
    {
        var document = ValidDocument();
        document.Remove("levelRefs");

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Theory]
    [InlineData("unsupported")]
    [InlineData("EN-us")]
    [InlineData("")]
    public void IsValidCourseDocument_RejectsInvalidLanguageCode(string language)
    {
        var document = ValidDocument();
        document["language"] = language;

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Fact]
    public void IsValidCourseDocument_RejectsWrongJsonValueTypesWithoutThrowing()
    {
        var document = ValidDocument();
        document["language"] = 42;
        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));

        document = ValidDocument();
        document["academic"] = "not-an-object";
        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Fact]
    public void IsValidAssessmentDocument_AcceptsMultipleChoiceWithCorrectOptionIds()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار", "en": "Quiz" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "prompt": { "ar": "اختر الإجابة", "en": "Choose the answer" },
              "options": [
                { "id": "a", "text": { "ar": "أ", "en": "A" } },
                { "id": "b", "text": { "ar": "ب", "en": "B" } }
              ],
              "correctOptionIds": ["a"]
            }
          ]
        }
        """)!.AsObject();

        Assert.True(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsUnknownCorrectOptionAndDuplicateQuestionIds()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "prompt": { "ar": "سؤال" },
              "options": [{ "id": "a" }, { "id": "b" }],
              "correctOptionIds": ["missing"]
            }
          ]
        }
        """)!.AsObject();
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));

        var questions = assessment["questions"]!.AsArray();
        questions.Add(questions[0]!.DeepClone());
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsMultipleCorrectAnswersForSingleChoice()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "prompt": { "ar": "سؤال" },
              "options": [{ "id": "a" }, { "id": "b" }],
              "correctOptionIds": ["a", "b"]
            }
          ]
        }
        """)!.AsObject();

        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
        assessment["passThresholdPercent"] = 120;
        assessment["questions"]![0]!["correctOptionIds"] = new JsonArray("a");
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidLevelDocument_AcceptsLocalizedLevelWithUnits()
    {
        var document = JsonNode.Parse("""
        {
          "id": "beginner",
          "title": { "ar": "المبتدئ", "en": "Beginner" },
          "units": []
        }
        """)!.AsObject();

        Assert.True(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Theory]
    [InlineData("")]
    [InlineData("../outside")]
    [InlineData("level with spaces")]
    public void IsValidLevelDocument_RejectsUnsafeIds(string id)
    {
        var document = JsonNode.Parse("""
        {
          "id": "beginner",
          "title": { "ar": "المبتدئ" },
          "units": []
        }
        """)!.AsObject();
        document["id"] = id;

        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Fact]
    public void IsValidLevelDocument_RejectsMissingUnitsOrLocalizedTitle()
    {
        var document = JsonNode.Parse("""
        { "id": "beginner", "title": { "ar": "المبتدئ" } }
        """)!.AsObject();
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));

        document["units"] = new JsonArray();
        document["title"] = new JsonObject();
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Fact]
    public void IsValidCourseDocument_RejectsMissingRightsProvenance()
    {
        var document = ValidDocument();
        document.Remove("provenance");

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }
}
