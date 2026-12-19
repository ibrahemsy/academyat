using System.Text.Json;

namespace Academiyat.Api;

/// <summary>
/// Safely checks identifiers in published learning documents without assuming
/// that optional or externally imported JSON nodes have the expected shape.
/// </summary>
public static class LearningContentLookup
{
    public static bool ContainsLesson(string json, string lessonId) =>
        FindInArray(json, "units", "lessons", lessonId);

    public static bool ContainsAssessment(string json, string assessmentId) =>
        FindInArray(json, "assessments", null, assessmentId);

    public static bool ContainsLevel(string json, string levelId) =>
        FindInArray(json, "levelRefs", null, levelId);

    public static int CountLessons(string json) => GetLessonIds(json).Count;

    public static IReadOnlyList<string> GetLessonIds(string json)
    {
        if (string.IsNullOrWhiteSpace(json)) return Array.Empty<string>();
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty("units", out var units)
                || units.ValueKind != JsonValueKind.Array)
                return Array.Empty<string>();

            var ids = new HashSet<string>(StringComparer.Ordinal);
            foreach (var unit in units.EnumerateArray())
            {
                if (unit.ValueKind != JsonValueKind.Object
                    || !unit.TryGetProperty("lessons", out var lessons)
                    || lessons.ValueKind != JsonValueKind.Array)
                    continue;
                foreach (var lesson in lessons.EnumerateArray())
                {
                    if (lesson.ValueKind == JsonValueKind.Object
                        && lesson.TryGetProperty("id", out var id)
                        && id.ValueKind == JsonValueKind.String
                        && !string.IsNullOrWhiteSpace(id.GetString()))
                        ids.Add(id.GetString()!);
                }
            }
            return ids.ToArray();
        }
        catch (JsonException)
        {
            return Array.Empty<string>();
        }
    }

    private static bool FindInArray(string json, string parentArray, string? childArray, string expectedId)
    {
        if (string.IsNullOrWhiteSpace(json) || string.IsNullOrWhiteSpace(expectedId))
            return false;

        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object
                || !root.TryGetProperty(parentArray, out var parents)
                || parents.ValueKind != JsonValueKind.Array)
                return false;

            foreach (var parent in parents.EnumerateArray())
            {
                if (childArray is null)
                {
                    if (HasId(parent, expectedId)) return true;
                    continue;
                }

                if (parent.ValueKind != JsonValueKind.Object
                    || !parent.TryGetProperty(childArray, out var children)
                    || children.ValueKind != JsonValueKind.Array)
                    continue;

                if (children.EnumerateArray().Any(child => HasId(child, expectedId)))
                    return true;
            }
        }
        catch (JsonException)
        {
            return false;
        }

        return false;
    }

    private static bool HasId(JsonElement element, string expectedId) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty("id", out var id)
        && id.ValueKind == JsonValueKind.String
        && string.Equals(id.GetString(), expectedId, StringComparison.Ordinal);
}
