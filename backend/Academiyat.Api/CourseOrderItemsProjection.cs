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

        var items = root.Clone();
        var first = root[0];
        if (first.ValueKind != JsonValueKind.Object
            || !first.TryGetProperty("courseId", out var courseId)
            || courseId.ValueKind != JsonValueKind.String
            || string.IsNullOrWhiteSpace(courseId.GetString())
            || !first.TryGetProperty("courseTitle", out var courseTitle))
            throw new JsonException("The course order item projection is invalid.");

        return new CourseOrderItemsProjection(items, courseId.GetString()!, courseTitle.Clone());
    }
}
