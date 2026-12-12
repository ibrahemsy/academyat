using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class CourseReviewQueueProjection
{
    public const int DefaultLimit = 50;
    public const int MaximumLimit = 100;
    public const int MaximumOffset = 1_000_000;

    public static bool TryResolvePage(int? requestedLimit, int? requestedOffset,
        out int limit, out int offset)
    {
        limit = requestedLimit ?? DefaultLimit;
        offset = requestedOffset ?? 0;
        return limit is >= 1 and <= MaximumLimit
            && offset is >= 0 and <= MaximumOffset;
    }

    public static JsonObject Build(JsonObject catalog, string? academyId, int limit, int offset)
    {
        var matching = (catalog["courses"] as JsonArray ?? new JsonArray())
            .OfType<JsonObject>()
            .Where(course =>
                string.Equals(course["status"]?.GetValue<string>(), "review", StringComparison.Ordinal)
                && string.Equals(course["reviewStatus"]?.GetValue<string>(), "in_review", StringComparison.Ordinal)
                && (string.IsNullOrWhiteSpace(academyId)
                    || string.Equals(course["academyId"]?.GetValue<string>(), academyId, StringComparison.Ordinal)))
            .OrderBy(course => course["academyId"]?.GetValue<string>(), StringComparer.Ordinal)
            .ThenBy(course => course["id"]?.GetValue<string>(), StringComparer.Ordinal)
            .ToArray();

        var items = new JsonArray();
        foreach (var course in matching.Skip(offset).Take(limit))
        {
            var item = new JsonObject();
            foreach (var field in new[] { "id", "academyId", "title", "description", "stage", "status", "reviewStatus" })
            {
                if (course[field] is { } value)
                    item[field] = value.DeepClone();
            }
            items.Add(item);
        }

        return new JsonObject
        {
            ["items"] = items,
            ["total"] = matching.Length,
            ["limit"] = limit,
            ["offset"] = offset
        };
    }
}
