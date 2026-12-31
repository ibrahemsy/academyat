using System.Text.Json;

namespace Academiyat.Api;

public sealed class CourseContentStore(
    IWebHostEnvironment environment,
    IConfiguration configuration,
    PostgresContentDocumentReadStore? postgresDocuments = null)
{
    private const long MaxContentDocumentBytes = 32L * 1024 * 1024;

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
        var json = await ReadDocumentAsync(
            academyId, "course", courseId, courseId,
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json"),
            cancellationToken);
        if (!MatchesDocumentIdentity(json, "course", courseId, expectedCourseId: null)
            || !HasPublicationState(json, requirePublicVisibility: true, includeDrafts))
            return null;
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

        var json = await ReadDocumentAsync(
            academyId, "level", levelId, courseId,
            Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json"),
            cancellationToken);
        if (!MatchesDocumentIdentity(json, "level", levelId, courseId)
            || !HasPublicationState(json, requirePublicVisibility: false, includeDrafts))
            return null;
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
        var json = await ReadDocumentAsync(
            academyId, "level", levelId, courseId, path, cancellationToken);
        if (!MatchesDocumentIdentity(json, "level", levelId, courseId)
            || !HasPublicationState(json, requirePublicVisibility: false, includeDrafts: false))
            return null;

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

    private async Task<string?> ReadDocumentAsync(
        string academyId,
        string documentType,
        string documentKey,
        string courseId,
        string projectionPath,
        CancellationToken cancellationToken)
    {
        if (postgresDocuments?.IsEnabled == true)
        {
            var databaseDocument = await postgresDocuments.ReadLatestAsync(
                academyId, documentType, documentKey, courseId, cancellationToken);
            if (databaseDocument is not null)
                return databaseDocument;

            if (!postgresDocuments.AllowJsonFallbackForMissingDocuments)
                return null;
        }

        return await ReadJsonAsync(projectionPath, cancellationToken);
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

    private static System.Text.Json.Nodes.JsonArray SanitizeAssessments(
        System.Text.Json.Nodes.JsonArray assessments)
    {
        var visible = assessments
            .OfType<System.Text.Json.Nodes.JsonObject>()
            .Where(assessment =>
                assessment["status"]?.GetValue<string>() == "published"
                && assessment["reviewStatus"]?.GetValue<string>() == "approved")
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

    private static bool MatchesDocumentIdentity(
        string? json, string expectedType, string expectedId, string? expectedCourseId)
    {
        if (json is null) return false;
        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object
            || !root.TryGetProperty("documentType", out var type)
            || type.ValueKind != JsonValueKind.String
            || !string.Equals(type.GetString(), expectedType, StringComparison.Ordinal)
            || !root.TryGetProperty("id", out var id)
            || id.ValueKind != JsonValueKind.String
            || !string.Equals(id.GetString(), expectedId, StringComparison.Ordinal))
            return false;

        if (expectedCourseId is null) return true;
        return root.TryGetProperty("courseId", out var courseId)
            && courseId.ValueKind == JsonValueKind.String
            && string.Equals(courseId.GetString(), expectedCourseId, StringComparison.Ordinal);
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

        await using var stream = new FileStream(
            path, FileMode.Open, FileAccess.Read, FileShare.Read,
            bufferSize: 81_920, options: FileOptions.Asynchronous | FileOptions.SequentialScan);
        if (stream.Length > MaxContentDocumentBytes) return null;

        using var reader = new StreamReader(stream);
        var json = await reader.ReadToEndAsync(cancellationToken);
        using var parsed = JsonDocument.Parse(json);
        return json;
    }
}
