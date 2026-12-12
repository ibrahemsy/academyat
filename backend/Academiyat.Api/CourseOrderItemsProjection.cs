using System.Text.Json;

namespace Academiyat.Api;

public sealed record CourseOrderItemsProjection(
    JsonElement Items,
    string FirstCourseId,
    JsonElement FirstCourseTitle)
{
    public static CourseOrderItemsProjection Parse(string json)
    {
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Array || root.GetArrayLength() == 0)
            throw new JsonException("A course order must contain at least one item.");

        string? firstCourseId = null;
        JsonElement firstCourseTitle = default;
        foreach (var item in root.EnumerateArray())
        {
            if (item.ValueKind != JsonValueKind.Object
                || !item.TryGetProperty("courseId", out var courseId)
                || courseId.ValueKind != JsonValueKind.String
                || string.IsNullOrWhiteSpace(courseId.GetString())
                || !item.TryGetProperty("courseTitle", out var courseTitle)
                || courseTitle.ValueKind != JsonValueKind.Object)
                throw new JsonException("The course order item projection is invalid.");

            if (firstCourseId is null)
            {
                firstCourseId = courseId.GetString();
                firstCourseTitle = courseTitle.Clone();
            }
        }

        return new CourseOrderItemsProjection(root.Clone(), firstCourseId!, firstCourseTitle);
    }
}
