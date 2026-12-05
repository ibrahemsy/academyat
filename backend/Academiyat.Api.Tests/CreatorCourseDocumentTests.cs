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
    public void IsValidCourseDocument_RejectsMissingRightsProvenance()
    {
        var document = ValidDocument();
        document.Remove("provenance");

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }
}
