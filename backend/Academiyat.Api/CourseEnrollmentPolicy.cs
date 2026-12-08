using System.Text.Json;

namespace Academiyat.Api;

/// <summary>
/// Enrollment must never infer that a course is free from a missing price.
/// Only an explicit isFree=true flag in the published course document enables
/// direct enrollment. Paid/unpriced courses remain blocked until payment capture
/// or a reviewed manual-payment workflow is integrated.
/// </summary>
public static class CourseEnrollmentPolicy
{
    public static bool IsExplicitlyFree(string courseJson)
    {
        if (string.IsNullOrWhiteSpace(courseJson)) return false;
        try
        {
            using var document = JsonDocument.Parse(courseJson);
            return document.RootElement.ValueKind == JsonValueKind.Object
                && document.RootElement.TryGetProperty("isFree", out var isFree)
                && isFree.ValueKind == JsonValueKind.True;
        }
        catch (JsonException)
        {
            return false;
        }
    }
}
