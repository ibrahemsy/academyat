using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class LocalCourseRecommendationEngineTests
{
    [Fact]
    public void Ranks_title_matches_above_summary_only_matches()
    {
        CourseRecommendationCandidate[] candidates =
        [
            new("academy-a", "summary-match", "أساسيات الحاسوب", "مقدمة في البرمجة", [], "beginner"),
            new("academy-a", "title-match", "تعلم البرمجة بلغة C Sharp", "تطبيقات عملية", [], "beginner")
        ];

        var result = LocalCourseRecommendationEngine.Rank(
            "أريد تعلم البرمجة",
            [],
            candidates);

        Assert.Equal("built-in-keyword-v1", result.RankingMethod);
        Assert.Equal("title-match", result.Recommendations[0].CourseId);
    }

    [Fact]
    public void Uses_interest_terms_and_returns_only_matching_courses()
    {
        CourseRecommendationCandidate[] candidates =
        [
            new("academy-a", "ai", "الذكاء الاصطناعي", "تعلم الآلة", [], "intermediate"),
            new("academy-a", "accounting", "المحاسبة المالية", "قيود يومية", [], "beginner")
        ];

        var result = LocalCourseRecommendationEngine.Rank(
            "أريد التعلم",
            ["الذكاء الاصطناعي"],
            candidates);

        var item = Assert.Single(result.Recommendations);
        Assert.Equal("ai", item.CourseId);
        Assert.Contains("الذكاء", item.MatchedTerms);
    }

    [Fact]
    public void Returns_empty_result_when_no_course_matches()
    {
        CourseRecommendationCandidate[] candidates =
        [
            new("academy-a", "math", "الرياضيات", "الجبر والهندسة", [], "beginner")
        ];

        var result = LocalCourseRecommendationEngine.Rank("تعلم الطهي", [], candidates);

        Assert.Empty(result.Recommendations);
    }

    [Fact]
    public void Ignores_generic_request_words_without_subject_terms()
    {
        CourseRecommendationCandidate[] candidates =
        [
            new("academy-a", "generic", "دورة تعليمية للمبتدئين", "تعلم أساسيات عامة", [], "beginner")
        ];

        var result = LocalCourseRecommendationEngine.Rank("أريد تعلم دورة", [], candidates);

        Assert.Empty(result.Recommendations);
    }

    [Fact]
    public void Limits_recommendations_to_ten()
    {
        var candidates = Enumerable.Range(1, 15)
            .Select(index => new CourseRecommendationCandidate(
                "academy-a", $"course-{index:00}", $"برمجة الحاسوب {index}", "تعلم البرمجة", [], "beginner"))
            .ToArray();

        var result = LocalCourseRecommendationEngine.Rank("برمجة", [], candidates);

        Assert.Equal(10, result.Recommendations.Count);
    }
}
