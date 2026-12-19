using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class LearningContentLookupTests
{
    [Fact]
    public void ContainsLesson_finds_a_lesson_in_a_valid_level_document()
    {
        const string json = """{"units":[{"id":"unit-1","lessons":[{"id":"lesson-1"}]}]}""";
        Assert.True(LearningContentLookup.ContainsLesson(json, "lesson-1"));
        Assert.False(LearningContentLookup.ContainsLesson(json, "missing"));
    }

    [Theory]
    [InlineData("""{"units":null}""")]
    [InlineData("""{"units":[{"lessons":{}}]}""")]
    [InlineData("""{"units":[{"lessons":[null,{"id":42}]}]}""")]
    [InlineData("""not-json""")]
    public void ContainsLesson_returns_false_for_malformed_document_shapes(string json)
    {
        Assert.False(LearningContentLookup.ContainsLesson(json, "lesson-1"));
    }

    [Fact]
    public void ContainsAssessment_checks_only_the_requested_assessment_id()
    {
        const string json = """{"assessments":[{"id":"quiz-1"},{"id":"quiz-2"}]}""";
        Assert.True(LearningContentLookup.ContainsAssessment(json, "quiz-2"));
        Assert.False(LearningContentLookup.ContainsAssessment(json, "quiz-3"));
    }

    [Fact]
    public void ContainsLevel_handles_missing_and_malformed_level_references()
    {
        Assert.True(LearningContentLookup.ContainsLevel(
            """{"levelRefs":[{"id":"beginner"}]}""", "beginner"));
        Assert.False(LearningContentLookup.ContainsLevel(
            """{"levelRefs":[{"name":"Beginner"},null]}""", "beginner"));
        Assert.False(LearningContentLookup.ContainsLevel("{}", "beginner"));
    }

    [Fact]
    public void CountLessons_counts_distinct_lesson_ids_across_units()
    {
        const string json = """
            {
              "units": [
                {"lessons": [{"id":"lesson-1"},{"id":"lesson-2"}]},
                {"lessons": [{"id":"lesson-2"},{"id":"lesson-3"}]}
              ]
            }
            """;

        Assert.Equal(3, LearningContentLookup.CountLessons(json));
    }

    [Theory]
    [InlineData("""{"units":null}""")]
    [InlineData("""{"units":[{"lessons":{}}]}""")]
    [InlineData("""{"units":[{"lessons":[null,{"id":42},{"name":"missing"}]}]}""")]
    [InlineData("""not-json""")]
    public void CountLessons_returns_zero_for_invalid_content(string json)
    {
        Assert.Equal(0, LearningContentLookup.CountLessons(json));
    }

    [Fact]
    public void Lookup_rejects_empty_identifiers_and_empty_documents()
    {
        Assert.False(LearningContentLookup.ContainsLesson("", "lesson-1"));
        Assert.False(LearningContentLookup.ContainsAssessment(
            """{"assessments":[{"id":"quiz-1"}]}""", ""));
    }
}
