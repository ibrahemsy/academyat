using System.Text.Json;

namespace Academiyat.Api;

/// <summary>
/// Direct enrollment is permitted only when the public course document is
/// explicitly published and explicitly marked isFree=true. Missing prices,
/// draft content, and malformed documents must fail closed.
/// </summary>
public static class CourseEnrollmentPolicy
{
    public static bool IsExplicitlyFree(string courseJson)
    {
        if (string.IsNullOrWhiteSpace(courseJson)) return false;
        try
        {
            using var document = JsonDocument.Parse(courseJson);
            var root = document.RootElement;
            return root.ValueKind == JsonValueKind.Object
                && root.TryGetProperty("status", out var status)
                && status.ValueKind == JsonValueKind.String
                && string.Equals(status.GetString(), "published", StringComparison.Ordinal)
                && root.TryGetProperty("isFree", out var isFree)
                && isFree.ValueKind == JsonValueKind.True;
        }
        catch (JsonException)
        {
            return false;
        }
    }
}
