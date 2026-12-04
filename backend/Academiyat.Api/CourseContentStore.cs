using System.Text.RegularExpressions;

namespace Academiyat.Api;

public sealed class CourseContentStore(IWebHostEnvironment environment)
{
    private static readonly Regex SafeId = new("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$", RegexOptions.Compiled);

    private string ContentRoot => Path.GetFullPath(Path.Combine(environment.ContentRootPath, "..", "..", "content"));

    public async Task<string?> ReadCourseAsync(string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId)) return null;
        return await ReadJsonAsync(Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json"), cancellationToken);
    }

    public async Task<string?> ReadLevelAsync(string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId) || !IsSafeId(levelId)) return null;
        return await ReadJsonAsync(Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json"), cancellationToken);
    }

    public async Task<string?> ReadCatalogAsync(CancellationToken cancellationToken)
    {
        var path = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        if (!File.Exists(path))
            path = Path.Combine(ContentRoot, "catalog", "courses.json");
        return await ReadJsonAsync(path, cancellationToken);
    }

    private static bool IsSafeId(string value) => SafeId.IsMatch(value);

    private static async Task<string?> ReadJsonAsync(string path, CancellationToken cancellationToken)
    {
        if (!File.Exists(path)) return null;
        var json = await File.ReadAllTextAsync(path, cancellationToken);
        // Fail closed: never return malformed content to clients as a successful document.
        using var parsed = System.Text.Json.JsonDocument.Parse(json);
        return json;
    }
}
