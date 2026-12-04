using System.Text.Json;

namespace Academiyat.Api;

public sealed class CourseContentStore(
    IWebHostEnvironment environment,
    IConfiguration configuration)
{
    private static readonly System.Text.RegularExpressions.Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    private string ContentRoot
    {
        get
        {
            var configuredRoot = configuration["Content:Root"];
            if (!string.IsNullOrWhiteSpace(configuredRoot))
                return Path.GetFullPath(configuredRoot);

            var candidates = new[]
            {
                Path.Combine(environment.ContentRootPath, "content"),
                Path.GetFullPath(Path.Combine(environment.ContentRootPath, "..", "..", "content")),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "content"))
            };
            return candidates.FirstOrDefault(Directory.Exists) ?? candidates[0];
        }
    }

    public async Task<string?> ReadCourseAsync(
        string academyId, string courseId, CancellationToken cancellationToken, bool includeDrafts = false)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId)) return null;
        var json = await ReadJsonAsync(
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json"),
            cancellationToken);
        return HasPublicationState(json, requirePublicVisibility: true, includeDrafts) ? json : null;
    }

    public async Task<string?> ReadLevelAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken, bool includeDrafts = false)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId) || !IsSafeId(levelId)) return null;

        // A published level is not public unless its parent course is public too.
        var courseJson = await ReadCourseAsync(academyId, courseId, cancellationToken, includeDrafts);
        if (courseJson is null) return null;
        using (var course = JsonDocument.Parse(courseJson))
        {
            if (!course.RootElement.TryGetProperty("levelRefs", out var levelRefs)
                || levelRefs.ValueKind != JsonValueKind.Array
                || !levelRefs.EnumerateArray().Any(reference =>
                    reference.ValueKind == JsonValueKind.Object
                    && reference.TryGetProperty("id", out var id)
                    && id.ValueKind == JsonValueKind.String
                    && id.GetString() == levelId))
                return null;
        }

        var json = await ReadJsonAsync(
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json"),
            cancellationToken);
        return HasPublicationState(json, requirePublicVisibility: false, includeDrafts) ? json : null;
    }

    public async Task<string?> ReadCatalogAsync(CancellationToken cancellationToken, bool includeDrafts = false)
    {
        var path = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        if (!File.Exists(path))
            path = Path.Combine(ContentRoot, "catalog", "courses.json");

        var json = await ReadJsonAsync(path, cancellationToken);
        if (json is null) return null;

        using var document = JsonDocument.Parse(json);
        if (document.RootElement.ValueKind != JsonValueKind.Object)
            throw new JsonException("Catalogue root must be a JSON object.");
        if (!document.RootElement.TryGetProperty("courses", out var courses)
            || courses.ValueKind != JsonValueKind.Array)
            return json;

        var publishedCourses = courses.EnumerateArray()
            .Where(course =>
                course.ValueKind == JsonValueKind.Object
                && (includeDrafts || (
                    course.TryGetProperty("status", out var status)
                    && status.ValueKind == JsonValueKind.String
                    && status.GetString() == "published"
                    && course.TryGetProperty("visibility", out var visibility)
                    && visibility.ValueKind == JsonValueKind.String
                    && visibility.GetString() == "public"
                    && course.TryGetProperty("reviewStatus", out var reviewStatus)
                    && reviewStatus.ValueKind == JsonValueKind.String
                    && reviewStatus.GetString() == "approved")))
            .Select(course => course.Clone())
            .ToArray();

        var academies = document.RootElement.TryGetProperty("academies", out var academyArray)
            && academyArray.ValueKind == JsonValueKind.Array
                ? academyArray.EnumerateArray().Select(academy => academy.Clone()).ToArray()
                : Array.Empty<JsonElement>();

        return JsonSerializer.Serialize(new
        {
            schemaVersion = document.RootElement.TryGetProperty("schemaVersion", out var schemaVersion)
                ? schemaVersion.ValueKind == JsonValueKind.String ? schemaVersion.GetString() : schemaVersion.ToString()
                : "1.0.0",
            documentType = "course_catalog",
            updatedAt = document.RootElement.TryGetProperty("updatedAt", out var updatedAt)
                ? updatedAt.GetString() : null,
            academies,
            courses = publishedCourses
        });
    }

    private static bool HasPublicationState(string? json, bool requirePublicVisibility, bool includeDrafts)
    {
        if (json is null) return false;
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        if (includeDrafts) return root.ValueKind == JsonValueKind.Object;
        if (root.ValueKind != JsonValueKind.Object
            || !root.TryGetProperty("status", out var status)
            || status.ValueKind != JsonValueKind.String
            || status.GetString() != "published")
            return false;
        if (requirePublicVisibility
            && (!root.TryGetProperty("visibility", out var visibility)
                || visibility.ValueKind != JsonValueKind.String
                || visibility.GetString() != "public"))
            return false;
        return root.TryGetProperty("provenance", out var provenance)
            && provenance.ValueKind == JsonValueKind.Object
            && provenance.TryGetProperty("reviewStatus", out var reviewStatus)
            && reviewStatus.ValueKind == JsonValueKind.String
            && reviewStatus.GetString() == "approved";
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
