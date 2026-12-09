using System.Text;

namespace Academiyat.Api;

/// <summary>
/// Deterministic, in-process course ranking used when the optional intelligence service is not configured.
/// It has no network, model-download, or runtime package dependencies.
/// </summary>
public static class LocalCourseRecommendationEngine
{
    private static readonly HashSet<string> StopWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "أريد", "اريد", "أرغب", "ارغب", "تعلم", "التعلم", "دورة", "دورات",
        "من", "في", "على", "عن", "إلى", "الى", "مع", "هذا", "هذه",
        "learn", "learning", "course", "courses", "want", "need", "please", "the", "for"
    };

    public static CourseRecommendationResponse Rank(
        string goal,
        IReadOnlyList<string> interests,
        IReadOnlyList<CourseRecommendationCandidate> candidates)
    {
        var terms = Tokenize(goal)
            .Concat(interests.SelectMany(Tokenize))
            .Where(term => !StopWords.Contains(term))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(80)
            .ToArray();

        var ranked = candidates
            .Select(candidate =>
            {
                var title = candidate.Title ?? string.Empty;
                var summary = candidate.Summary ?? string.Empty;
                var matched = terms
                    .Where(term => title.Contains(term, StringComparison.OrdinalIgnoreCase)
                        || summary.Contains(term, StringComparison.OrdinalIgnoreCase))
                    .Distinct(StringComparer.OrdinalIgnoreCase)
                    .ToArray();

                var score = matched.Sum(term =>
                    (title.Contains(term, StringComparison.OrdinalIgnoreCase) ? 5 : 0)
                    + (summary.Contains(term, StringComparison.OrdinalIgnoreCase) ? 2 : 0));

                var rationale = matched.Length == 0
                    ? "لم نعثر على تطابق نصي مباشر؛ راجع تفاصيل الدورة قبل التسجيل."
                    : "تطابق محتوى الدورة مع هدفك أو اهتماماتك: " + string.Join("، ", matched.Take(5));

                return new CourseRecommendationItem(
                    candidate.AcademyId,
                    candidate.CourseId,
                    score,
                    matched,
                    rationale);
            })
            .Where(item => item.Score > 0)
            .OrderByDescending(item => item.Score)
            .ThenBy(item => item.CourseId, StringComparer.Ordinal)
            .Take(10)
            .ToArray();

        return new CourseRecommendationResponse("built-in-keyword-v1", ranked);
    }

    private static IEnumerable<string> Tokenize(string value)
    {
        var builder = new StringBuilder();
        foreach (var character in value)
        {
            if (char.IsLetterOrDigit(character))
            {
                builder.Append(char.ToLowerInvariant(character));
            }
            else if (builder.Length >= 2)
            {
                yield return builder.ToString();
                builder.Clear();
            }
            else
            {
                builder.Clear();
            }
        }

        if (builder.Length >= 2)
            yield return builder.ToString();
    }
}
