using System.Collections.Concurrent;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public sealed record ContentWriteResult(bool Success, string? Error, JsonObject? Document);

public sealed class ContentAuthoringStore(
    IWebHostEnvironment environment,
    IConfiguration configuration)
{
    private static readonly System.Text.RegularExpressions.Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        System.Text.RegularExpressions.RegexOptions.Compiled);
    private static readonly ConcurrentDictionary<string, SemaphoreSlim> Locks = new();

    private string ContentRoot
    {
        get
        {
            var configured = configuration["Content:Root"];
            if (!string.IsNullOrWhiteSpace(configured)) return Path.GetFullPath(configured);
            var candidates = new[]
            {
                Path.Combine(environment.ContentRootPath, "content"),
                Path.GetFullPath(Path.Combine(environment.ContentRootPath, "..", "..", "content")),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "content"))
            };
            return candidates.FirstOrDefault(Directory.Exists) ?? candidates[0];
        }
    }

    public Task<ContentWriteResult> UpdateCourseAsync(
        string academyId, string courseId, JsonObject replacement, int expectedVersion,
        CancellationToken cancellationToken) =>
        UpdateDocumentAsync(
            CoursePath(academyId, courseId), "course", courseId, "contentVersion",
            replacement, expectedVersion, cancellationToken);

    public Task<ContentWriteResult> UpdateLevelAsync(
        string academyId, string courseId, string levelId, JsonObject replacement,
        int expectedVersion, CancellationToken cancellationToken) =>
        UpdateDocumentAsync(
            LevelPath(academyId, courseId, levelId), "level", levelId, "version",
            replacement, expectedVersion, cancellationToken, courseId);

    public async Task<ContentWriteResult> AddLessonAsync(
        string academyId, string courseId, string levelId, AddLessonRequest request,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)
            || !Safe(request.UnitId) || !Safe(request.Lesson["id"]?.GetValue<string>() ?? ""))
            return Fail("invalid_identifier");

        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, courseId, levelId, request.ExpectedVersion, root =>
        {
            if (root["units"] is not JsonArray units) return "units_missing";
            var unit = units.OfType<JsonObject>().FirstOrDefault(x => x["id"]?.GetValue<string>() == request.UnitId);
            if (unit is null) return "unit_not_found";
            if (unit["lessons"] is not JsonArray lessons) return "lessons_missing";

            var newId = request.Lesson["id"]!.GetValue<string>();
            if (units.OfType<JsonObject>().Any(x =>
                x["lessons"] is JsonArray list
                && list.OfType<JsonObject>().Any(item => item["id"]?.GetValue<string>() == newId)))
                return "lesson_id_exists";

            var insertAt = lessons.Count;
            if (request.Placement is "before" or "after")
            {
                if (string.IsNullOrWhiteSpace(request.AnchorLessonId)) return "anchor_required";
                var anchorIndex = lessons.ToList().FindIndex(item =>
                    item is JsonObject obj && obj["id"]?.GetValue<string>() == request.AnchorLessonId);
                if (anchorIndex < 0) return "anchor_not_found";
                insertAt = request.Placement == "before" ? anchorIndex : anchorIndex + 1;
            }
            else if (request.Placement != "end")
            {
                return "invalid_placement";
            }

            var lesson = (JsonObject)request.Lesson.DeepClone();
            lesson["status"] ??= "draft";
            lesson["contentVersion"] ??= 1;
            lessons.Insert(insertAt, lesson);
            for (var index = 0; index < lessons.Count; index++)
                if (lessons[index] is JsonObject item)
                    item["order"] = (index + 1) * 1000;
            return null;
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> UpdateLessonAsync(
        string academyId, string courseId, string levelId, string lessonId,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken)
    {
        if (!Safe(lessonId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, courseId, levelId, expectedVersion, root =>
        {
            if (replacement["id"]?.GetValue<string>() != lessonId) return "lesson_id_mismatch";
            if (root["units"] is not JsonArray units) return "units_missing";
            foreach (var unit in units.OfType<JsonObject>())
            {
                if (unit["lessons"] is not JsonArray lessons) continue;
                var index = lessons.ToList().FindIndex(item =>
                    item is JsonObject lesson && lesson["id"]?.GetValue<string>() == lessonId);
                if (index < 0) continue;
                var old = (JsonObject)lessons[index]!;
                var updated = (JsonObject)replacement.DeepClone();
                updated["order"] = old["order"]?.DeepClone();
                updated["contentVersion"] = (old["contentVersion"]?.GetValue<int>() ?? 1) + 1;
                lessons[index] = updated;
                return null;
            }
            return "lesson_not_found";
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> UpdateAssessmentAsync(
        string academyId, string courseId, string levelId, string assessmentId,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken)
    {
        if (!Safe(assessmentId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, courseId, levelId, expectedVersion, root =>
        {
            if (replacement["id"]?.GetValue<string>() != assessmentId) return "assessment_id_mismatch";
            if (replacement["questions"] is not JsonArray questions) return "questions_required";
            var questionIds = questions.OfType<JsonObject>()
                .Select(question => question["id"]?.GetValue<string>())
                .Where(id => !string.IsNullOrWhiteSpace(id))
                .ToArray();
            if (questionIds.Length != questions.Count || questionIds.Distinct(StringComparer.Ordinal).Count() != questionIds.Length)
                return "question_ids_must_be_unique";
            if (root["assessments"] is not JsonArray assessments) return "assessments_missing";
            var index = assessments.ToList().FindIndex(item =>
                item is JsonObject assessment && assessment["id"]?.GetValue<string>() == assessmentId);
            if (index < 0) return "assessment_not_found";
            var old = (JsonObject)assessments[index]!;
            var updated = (JsonObject)replacement.DeepClone();
            updated["version"] = (old["version"]?.GetValue<int>() ?? 1) + 1;
            assessments[index] = updated;
            return null;
        }, cancellationToken);
    }

    private async Task<ContentWriteResult> UpdateDocumentAsync(
        string path, string documentType, string id, string versionField,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken,
        string? courseId = null)
    {
        if (!Safe(id) || (courseId is not null && !Safe(courseId))) return Fail("invalid_identifier");
        var gate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var current = await ReadObjectAsync(path, cancellationToken);
            if (current is null) return Fail("document_not_found");
            if (current["documentType"]?.GetValue<string>() != documentType
                || current["id"]?.GetValue<string>() != id)
                return Fail("document_identity_mismatch");
            if (courseId is not null && current["courseId"]?.GetValue<string>() != courseId)
                return Fail("course_identity_mismatch");
            var version = current[versionField]?.GetValue<int>() ?? 1;
            if (version != expectedVersion) return Fail("version_conflict");
            if (replacement["documentType"]?.GetValue<string>() != documentType
                || replacement["id"]?.GetValue<string>() != id)
                return Fail("document_identity_mismatch");
            if (courseId is not null && replacement["courseId"]?.GetValue<string>() != courseId)
                return Fail("course_identity_mismatch");

            var updated = (JsonObject)replacement.DeepClone();
            updated[versionField] = version + 1;
            updated["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            await WriteAtomicallyAsync(path, updated, cancellationToken);
            return new ContentWriteResult(true, null, updated);
        }
        catch (JsonException)
        {
            return Fail("document_invalid_json");
        }
        finally
        {
            gate.Release();
        }
    }

    private async Task<ContentWriteResult> MutateLevelAsync(
        string path, string courseId, string levelId, int expectedVersion,
        Func<JsonObject, string?> mutation, CancellationToken cancellationToken)
    {
        if (!Safe(courseId) || !Safe(levelId)) return Fail("invalid_identifier");
        var gate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var root = await ReadObjectAsync(path, cancellationToken);
            if (root is null) return Fail("level_not_found");
            if (root["documentType"]?.GetValue<string>() != "level"
                || root["id"]?.GetValue<string>() != levelId
                || root["courseId"]?.GetValue<string>() != courseId)
                return Fail("document_identity_mismatch");
            var version = root["version"]?.GetValue<int>() ?? 1;
            if (version != expectedVersion) return Fail("version_conflict");
            var error = mutation(root);
            if (error is not null) return Fail(error);
            root["version"] = version + 1;
            root["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            await WriteAtomicallyAsync(path, root, cancellationToken);
            return new ContentWriteResult(true, null, root);
        }
        catch (JsonException)
        {
            return Fail("document_invalid_json");
        }
        finally
        {
            gate.Release();
        }
    }

    private static async Task<JsonObject?> ReadObjectAsync(string path, CancellationToken cancellationToken)
    {
        if (!File.Exists(path)) return null;
        var json = await File.ReadAllTextAsync(path, cancellationToken);
        return JsonNode.Parse(json) as JsonObject;
    }

    private static async Task WriteAtomicallyAsync(
        string path, JsonObject document, CancellationToken cancellationToken)
    {
        var directory = Path.GetDirectoryName(path)!;
        Directory.CreateDirectory(directory);
        var temporary = Path.Combine(directory, $".{Path.GetFileName(path)}.{Guid.NewGuid():N}.tmp");
        try
        {
            await File.WriteAllTextAsync(
                temporary,
                document.ToJsonString(new JsonSerializerOptions { WriteIndented = true }),
                cancellationToken);
            File.Move(temporary, path, overwrite: true);
        }
        finally
        {
            if (File.Exists(temporary)) File.Delete(temporary);
        }
    }

    private string CoursePath(string academyId, string courseId) =>
        Safe(academyId) && Safe(courseId)
            ? Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json")
            : Path.Combine(ContentRoot, "__invalid__");

    private string LevelPath(string academyId, string courseId, string levelId) =>
        Safe(academyId) && Safe(courseId) && Safe(levelId)
            ? Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "levels", $"{levelId}.json")
            : Path.Combine(ContentRoot, "__invalid__");

    private static bool Safe(string value) => SafeId.IsMatch(value);
    private static ContentWriteResult Fail(string error) => new(false, error, null);
}

public sealed record AddLessonRequest(
    string UnitId,
    string Placement,
    string? AnchorLessonId,
    JsonObject Lesson,
    int ExpectedVersion);
