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
        if (!HasPublicationState(json, requirePublicVisibility: true, includeDrafts)) return null;
        if (includeDrafts) return json;
        return FilterPublicCourse(json!);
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
        if (!HasPublicationState(json, requirePublicVisibility: false, includeDrafts)) return null;
        if (includeDrafts) return json;
        return FilterPublicLevel(json!);
    }

    public async Task<string?> ReadLiveSessionsForEnrollmentAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!IsSafeId(academyId) || !IsSafeId(courseId) || !IsSafeId(levelId)) return null;
        var courseJson = await ReadCourseAsync(academyId, courseId, cancellationToken);
        if (courseJson is null) return null;
        using (var course = JsonDocument.Parse(courseJson))
        {
            if (!course.RootElement.TryGetProperty("levelRefs", out var refs)
                || refs.ValueKind != JsonValueKind.Array
                || !refs.EnumerateArray().Any(item =>
                    item.ValueKind == JsonValueKind.Object
                    && item.TryGetProperty("id", out var id)
                    && id.ValueKind == JsonValueKind.String
                    && id.GetString() == levelId))
                return null;
        }

        var path = Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json");
        var json = await ReadJsonAsync(path, cancellationToken);
        if (!HasPublicationState(json, requirePublicVisibility: false, includeDrafts: false)) return null;

        using var document = JsonDocument.Parse(json!);
        if (!document.RootElement.TryGetProperty("liveSessions", out var sessions)
            || sessions.ValueKind != JsonValueKind.Array)
            return JsonSerializer.Serialize(Array.Empty<object>());

        var visible = new List<Dictionary<string, object?>>();
        foreach (var session in sessions.EnumerateArray())
        {
            if (session.ValueKind != JsonValueKind.Object
                || !session.TryGetProperty("status", out var status)
                || status.ValueKind != JsonValueKind.String
                || status.GetString() != "scheduled"
                || !session.TryGetProperty("provider", out var provider)
                || provider.ValueKind != JsonValueKind.String
                || provider.GetString() != "google_meet"
                || !session.TryGetProperty("id", out var sessionId)
                || sessionId.ValueKind != JsonValueKind.String
                || !session.TryGetProperty("title", out var title)
                || title.ValueKind != JsonValueKind.Object
                || !session.TryGetProperty("startsAt", out var startsAt)
                || startsAt.ValueKind != JsonValueKind.String
                || !session.TryGetProperty("endsAt", out var endsAt)
                || endsAt.ValueKind != JsonValueKind.String
                || !DateTimeOffset.TryParse(startsAt.GetString(), out var startTime)
                || !DateTimeOffset.TryParse(endsAt.GetString(), out var endTime)
                || endTime <= startTime
                || !session.TryGetProperty("meetingUrl", out var meetingUrl)
                || meetingUrl.ValueKind != JsonValueKind.String
                || !Uri.TryCreate(meetingUrl.GetString(), UriKind.Absolute, out var uri)
                || uri.Scheme != Uri.UriSchemeHttps
                || !uri.Host.Equals("meet.google.com", StringComparison.OrdinalIgnoreCase))
                continue;

            visible.Add(new Dictionary<string, object?>
            {
                ["id"] = sessionId.Clone(),
                ["provider"] = "google_meet",
                ["title"] = title.Clone(),
                ["startsAt"] = startsAt.Clone(),
                ["endsAt"] = endsAt.Clone(),
                ["meetingUrl"] = uri.ToString()
            });
        }
        return JsonSerializer.Serialize(visible);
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
            throw new JsonException("Catalogue courses must be an array.");

        // Course identifiers are scoped to their academy. A multi-academy
        // catalogue may legitimately contain the same course id in different
        // academies, while duplicates inside one academy remain invalid.
        var courseIdentities = new HashSet<string>(StringComparer.Ordinal);
        foreach (var course in courses.EnumerateArray())
        {
            if (course.ValueKind != JsonValueKind.Object
                || !course.TryGetProperty("id", out var courseId)
                || courseId.ValueKind != JsonValueKind.String
                || string.IsNullOrWhiteSpace(courseId.GetString()))
                throw new JsonException("Every catalogue course must be an object with a non-empty string id.");
            var academyId = course.TryGetProperty("academyId", out var academy)
                && academy.ValueKind == JsonValueKind.String
                ? academy.GetString() ?? string.Empty
                : string.Empty;
            var identity = $"{academyId}::{courseId.GetString()}";
            if (!courseIdentities.Add(identity))
                throw new JsonException($"Duplicate course id '{courseId.GetString()}' in academy '{academyId}'.");
        }

        var publishedCourses = courses.EnumerateArray()
            .Where(course => includeDrafts || (
                course.TryGetProperty("status", out var status)
                && status.ValueKind == JsonValueKind.String
                && status.GetString() == "published"
                && course.TryGetProperty("visibility", out var visibility)
                && visibility.ValueKind == JsonValueKind.String
                && visibility.GetString() == "public"
                && course.TryGetProperty("reviewStatus", out var reviewStatus)
                && reviewStatus.ValueKind == JsonValueKind.String
                && reviewStatus.GetString() == "approved"))
            .Select(course => course.Clone())
            .ToArray();

        JsonElement[] academies;
        if (document.RootElement.TryGetProperty("academies", out var academyArray))
        {
            if (academyArray.ValueKind != JsonValueKind.Array)
                throw new JsonException("Catalogue academies must be an array.");
            var academyItems = academyArray.EnumerateArray().ToArray();
            var academyIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var academy in academyItems)
            {
                if (academy.ValueKind != JsonValueKind.Object
                    || !academy.TryGetProperty("id", out var academyId)
                    || academyId.ValueKind != JsonValueKind.String
                    || string.IsNullOrWhiteSpace(academyId.GetString()))
                    throw new JsonException("Every catalogue academy must be an object with a non-empty string id.");
                if (!academyIds.Add(academyId.GetString()!))
                    throw new JsonException($"Duplicate academy id '{academyId.GetString()}' in catalogue.");
            }
            foreach (var course in courses.EnumerateArray())
            {
                if (!course.TryGetProperty("academyId", out var academyId)) continue;
                if (academyId.ValueKind != JsonValueKind.String
                    || string.IsNullOrWhiteSpace(academyId.GetString())
                    || !academyIds.Contains(academyId.GetString()!))
                    throw new JsonException("Every course academyId must reference an academy in the catalogue.");
            }
            academies = academyItems.Select(academy => academy.Clone()).ToArray();
        }
        else
        {
            academies = Array.Empty<JsonElement>();
        }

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


    public async Task<string?> ReadAcademyCatalogAsync(
        string academyId, CancellationToken cancellationToken,
        IReadOnlyCollection<string>? allowedCourseIds = null)
    {
        if (!SafeId.IsMatch(academyId)) return null;
        var json = await ReadCatalogAsync(cancellationToken, includeDrafts: true);
        if (json is null) return null;
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        var academies = root.GetProperty("academies").EnumerateArray()
            .Where(item => item.TryGetProperty("id", out var id)
                && id.ValueKind == JsonValueKind.String && id.GetString() == academyId)
            .Select(item => item.Clone()).ToArray();
        var courses = root.GetProperty("courses").EnumerateArray()
            .Where(item => item.TryGetProperty("academyId", out var id)
                && id.ValueKind == JsonValueKind.String && id.GetString() == academyId
                && (allowedCourseIds is null
                    || (item.TryGetProperty("id", out var courseId)
                        && courseId.ValueKind == JsonValueKind.String
                        && allowedCourseIds.Contains(courseId.GetString()!, StringComparer.Ordinal))))
            .Select(item => item.Clone()).ToArray();
        return JsonSerializer.Serialize(new
        {
            schemaVersion = "1.0.0",
            documentType = "course_catalog",
            academies,
            courses
        });
    }

    private static string FilterPublicCourse(string json)
    {
        var document = System.Text.Json.Nodes.JsonNode.Parse(json)!.AsObject();
        RemovePrivateMedia(document);
        if (document["levelRefs"] is System.Text.Json.Nodes.JsonArray levels)
        {
            var visible = levels
                .OfType<System.Text.Json.Nodes.JsonObject>()
                .Where(level =>
                    level["status"]?.GetValue<string>() == "published"
                    && level["reviewStatus"]?.GetValue<string>() == "approved")
                .Select(level => level.DeepClone())
                .ToArray();
            document["levelRefs"] = new System.Text.Json.Nodes.JsonArray(visible);
        }
        if (document["assessments"] is System.Text.Json.Nodes.JsonArray assessments)
            document["assessments"] = SanitizeAssessments(assessments);
        return document.ToJsonString();
    }

    private static string FilterPublicLevel(string json)
    {
        var document = System.Text.Json.Nodes.JsonNode.Parse(json)!.AsObject();
        RemovePrivateMedia(document);
        if (document["units"] is System.Text.Json.Nodes.JsonArray units)
        {
            foreach (var unit in units.OfType<System.Text.Json.Nodes.JsonObject>())
            {
                if (unit["lessons"] is not System.Text.Json.Nodes.JsonArray lessons) continue;
                var visible = lessons
                    .OfType<System.Text.Json.Nodes.JsonObject>()
                    .Where(lesson =>
                        lesson["status"]?.GetValue<string>() == "published"
                        && lesson["reviewStatus"]?.GetValue<string>() == "approved")
                    .Select(lesson => lesson.DeepClone())
                    .ToArray();
                unit["lessons"] = new System.Text.Json.Nodes.JsonArray(visible);
            }
        }
        if (document["assessments"] is System.Text.Json.Nodes.JsonArray assessments)
            document["assessments"] = SanitizeAssessments(assessments);

        if (document["liveSessions"] is System.Text.Json.Nodes.JsonArray sessions)
        {
            var publicSessions = sessions.OfType<System.Text.Json.Nodes.JsonObject>()
                .Select(session => new System.Text.Json.Nodes.JsonObject
                {
                    ["id"] = session["id"]?.DeepClone(),
                    ["provider"] = session["provider"]?.DeepClone(),
                    ["title"] = session["title"]?.DeepClone(),
                    ["startsAt"] = session["startsAt"]?.DeepClone(),
                    ["endsAt"] = session["endsAt"]?.DeepClone()
                }).ToArray();
            document["liveSessions"] = new System.Text.Json.Nodes.JsonArray(publicSessions);
        }

        if (document["units"] is System.Text.Json.Nodes.JsonArray visibleUnits)
            foreach (var lesson in visibleUnits.OfType<System.Text.Json.Nodes.JsonObject>()
                .SelectMany(unit => (unit["lessons"] as System.Text.Json.Nodes.JsonArray
                    ?? new System.Text.Json.Nodes.JsonArray()).OfType<System.Text.Json.Nodes.JsonObject>()))
                {
                    lesson.Remove("review");
                    lesson.Remove("reviewStatus");
                }

        return document.ToJsonString();
    }


    private static void RemovePrivateMedia(System.Text.Json.Nodes.JsonObject document)
    {
        document.Remove("media");
        if (document["units"] is not System.Text.Json.Nodes.JsonArray units) return;

        foreach (var unit in units.OfType<System.Text.Json.Nodes.JsonObject>())
        {
            unit.Remove("media");
            if (unit["lessons"] is not System.Text.Json.Nodes.JsonArray lessons) continue;

            foreach (var lesson in lessons.OfType<System.Text.Json.Nodes.JsonObject>())
            {
                lesson.Remove("media");
                if (lesson["content"]?["blocks"] is not System.Text.Json.Nodes.JsonArray blocks) continue;

                var safeBlocks = blocks.OfType<System.Text.Json.Nodes.JsonObject>()
                    .Where(block => !IsPrivateImageBlock(block))
                    .Select(block =>
                    {
                        var safeBlock = (System.Text.Json.Nodes.JsonObject)block.DeepClone();
                        safeBlock.Remove("assetId");
                        safeBlock.Remove("storageKey");
                        safeBlock.Remove("signedUrl");
                        safeBlock.Remove("downloadUrl");
                        return (System.Text.Json.Nodes.JsonNode?)safeBlock;
                    }).ToArray();
                lesson["content"]!["blocks"] = new System.Text.Json.Nodes.JsonArray(safeBlocks);
            }
        }
    }

    private static bool IsPrivateImageBlock(System.Text.Json.Nodes.JsonObject block) =>
        block["type"] is System.Text.Json.Nodes.JsonValue value
        && value.TryGetValue<string>(out var type)
        && string.Equals(type, "image", StringComparison.OrdinalIgnoreCase);

    private static System.Text.Json.Nodes.JsonArray SanitizeAssessments(
        System.Text.Json.Nodes.JsonArray assessments)
    {
        var visible = assessments
            .OfType<System.Text.Json.Nodes.JsonObject>()
            .Where(assessment => assessment["status"]?.GetValue<string>() == "published")
            .Select(assessment => (System.Text.Json.Nodes.JsonObject)assessment.DeepClone())
            .ToArray();
        foreach (var assessment in visible)
        {
            if (assessment["questions"] is not System.Text.Json.Nodes.JsonArray questions) continue;
            foreach (var question in questions.OfType<System.Text.Json.Nodes.JsonObject>())
            {
                question.Remove("correctOptionId");
                question.Remove("correctOptionIds");
                question.Remove("correctIndex");
                question.Remove("answer");
                question.Remove("answers");
                question.Remove("correctAnswer");
                question.Remove("correctAnswers");
                question.Remove("correctTextAnswers");
                question.Remove("solution");
                question.Remove("explanation");
            }
        }
        return new System.Text.Json.Nodes.JsonArray(visible);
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
