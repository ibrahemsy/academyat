using System.Text.Json;

namespace Academiyat.Api;

public sealed class CourseContentStore(IWebHostEnvironment environment)
{
    private static readonly System.Text.RegularExpressions.Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    private string ContentRoot => Path.GetFullPath(
        Path.Combine(environment.ContentRootPath, "..", "..", "content"));

    public async Task<string?> ReadCourseAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId)) return null;
        var json = await ReadJsonAsync(
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json"),
            cancellationToken);
        return HasPublicationState(json, requirePublicVisibility: true) ? json : null;
    }

    public async Task<string?> ReadLevelAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId) || !IsSafeId(levelId)) return null;
        var json = await ReadJsonAsync(
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json"),
            cancellationToken);
        return HasPublicationState(json, requirePublicVisibility: false) ? json : null;
    }

    public async Task<string?> ReadCatalogAsync(CancellationToken cancellationToken)
    {
        var path = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        if (!File.Exists(path))
            path = Path.Combine(ContentRoot, "catalog", "courses.json");

        var json = await ReadJsonAsync(path, cancellationToken);
        if (json is null) return null;

        using var document = JsonDocument.Parse(json);
        if (!document.RootElement.TryGetProperty("courses", out var courses)
            || courses.ValueKind != JsonValueKind.Array)
            return json;

        var publishedCourses = courses.EnumerateArray()
            .Where(course =>
                course.TryGetProperty("status", out var status)
                && status.GetString() == "published"
                && course.TryGetProperty("visibility", out var visibility)
                && visibility.GetString() == "public")
            .ToArray();

        var academies = document.RootElement.TryGetProperty("academies", out var academyArray)
            ? academyArray
            : JsonDocument.Parse("[]").RootElement;

        return JsonSerializer.Serialize(new
        {
            schemaVersion = document.RootElement.TryGetProperty("schemaVersion", out var schemaVersion)
                ? schemaVersion.GetString() : "1.0.0",
            documentType = "course_catalog",
            updatedAt = document.RootElement.TryGetProperty("updatedAt", out var updatedAt)
                ? updatedAt.GetString() : null,
            academies,
            courses = publishedCourses
        });
    }

    private static bool HasPublicationState(string? json, bool requirePublicVisibility)
    {
        if (json is null) return false;
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        if (!root.TryGetProperty("status", out var status) || status.GetString() != "published")
            return false;
        return !requirePublicVisibility
            || (root.TryGetProperty("visibility", out var visibility) && visibility.GetString() == "public");
    }

    private static bool IsSafeId(string value) => SafeId.IsMatch(value);

    private static async Task<string?> ReadJsonAsync(string path, CancellationToken cancellationToken)
    {
        if (!File.Exists(path)) return null;
        var json = await File.ReadAllTextAsync(path, cancellationToken);
        using var parsed = JsonDocument.Parse(json);
        return json;
    }
}
