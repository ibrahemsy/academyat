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

    public async Task<string?> ReadCourseForEditingAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId)) return null;
        var path = CoursePath(academyId, courseId);
        if (!File.Exists(path)) return null;
        return await File.ReadAllTextAsync(path, cancellationToken);
    }

    public async Task<string?> ReadLevelForEditingAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)) return null;
        var path = LevelPath(academyId, courseId, levelId);
        if (!File.Exists(path)) return null;
        return await File.ReadAllTextAsync(path, cancellationToken);
    }

    public async Task<ContentWriteResult> CreateAcademyAsync(
        string academyId, JsonObject title, string stage, string registrationMode,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId)) return Fail("invalid_identifier");
        if (stage is not ("basic" or "secondary" or "university" or "professional"))
            return Fail("invalid_academic_stage");
        if (registrationMode is not ("open" or "approval" or "invite_only"))
            return Fail("invalid_registration_mode");
        var path = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        var gate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var catalog = await ReadObjectAsync(path, cancellationToken);
            if (catalog is null) return Fail("catalog_not_found");
            if (catalog["academies"] is not JsonArray academies) return Fail("catalog_academies_missing");
            if (academies.OfType<JsonObject>().Any(item => item["id"]?.GetValue<string>() == academyId))
                return Fail("academy_already_exists");
            academies.Add(new JsonObject
            {
                ["id"] = academyId,
                ["title"] = title.DeepClone(),
                ["stage"] = stage,
                ["registrationMode"] = registrationMode
            });
            catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            await WriteAtomicallyAsync(path, catalog, cancellationToken);
            return new ContentWriteResult(true, null, catalog);
        }
        catch (JsonException)
        {
            return Fail("catalog_invalid_json");
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<ContentWriteResult> CreateCourseAsync(
        string academyId, JsonObject course, CancellationToken cancellationToken)
    {
        var courseId = course["id"]?.GetValue<string>() ?? "";
        if (!Safe(academyId) || !Safe(courseId)) return Fail("invalid_identifier");
        if (course["documentType"]?.GetValue<string>() != "course") return Fail("invalid_course_document");
        if (course["isFree"] is not null
            && (course["isFree"] is not JsonValue freeValue || !freeValue.TryGetValue<bool>(out _)))
            return Fail("invalid_course_pricing");
        var coursePath = CoursePath(academyId, courseId);
        var gate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            if (File.Exists(coursePath)) return Fail("course_already_exists");
            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["academies"] is not JsonArray academies
                    || !academies.OfType<JsonObject>().Any(item => item["id"]?.GetValue<string>() == academyId))
                    return Fail("academy_not_found");
                if (catalog["courses"] is not JsonArray courses) return Fail("catalog_courses_missing");
                if (courses.OfType<JsonObject>().Any(item =>
                    item["academyId"]?.GetValue<string>() == academyId
                    && item["id"]?.GetValue<string>() == courseId))
                    return Fail("course_already_exists");

                var document = (JsonObject)course.DeepClone();
                document["schemaVersion"] ??= "1.0.0";
                document["status"] = "draft";
                document["visibility"] = "private";
                document["isFree"] ??= JsonValue.Create(false);
                document["contentVersion"] = 1;
                document["createdAt"] ??= DateTimeOffset.UtcNow.ToString("O");
                document["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                document["levelRefs"] ??= new JsonArray();
                document["provenance"] ??= new JsonObject
                {
                    ["license"] = "unknown",
                    ["reviewStatus"] = "needs_review"
                };
                await WriteAtomicallyAsync(coursePath, document, cancellationToken);

                var academy = academies.OfType<JsonObject>()
                    .First(item => item["id"]?.GetValue<string>() == academyId);
                var academyStage = academy["stage"]?.GetValue<string>();
                var courseStage = document["academic"]?["stage"]?.GetValue<string>();
                if (academyStage is null || courseStage != academyStage)
                {
                    File.Delete(coursePath);
                    return Fail("academy_stage_mismatch");
                }
                courses.Add(new JsonObject
                {
                    ["id"] = courseId,
                    ["academyId"] = academyId,
                    ["title"] = document["title"]?.DeepClone(),
                    ["description"] = document["description"]?.DeepClone(),
                    ["path"] = $"academies/{academyId}/courses/{courseId}/course.json",
                    ["levelCount"] = 0,
                    ["stage"] = academy["stage"]?.DeepClone(),
                    ["status"] = "draft",
                    ["visibility"] = "private",
                    ["reviewStatus"] = "needs_review"
                });
                catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                return new ContentWriteResult(true, null, document);
            }
            finally
            {
                catalogGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("course_document_invalid");
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<ContentWriteResult> CreateLevelAsync(
        string academyId, string courseId, JsonObject level, int expectedCourseVersion,
        CancellationToken cancellationToken)
    {
        var levelId = level["id"]?.GetValue<string>() ?? "";
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)) return Fail("invalid_identifier");
        if (level["documentType"]?.GetValue<string>() != "level"
            || level["courseId"]?.GetValue<string>() != courseId)
            return Fail("invalid_level_document");

        var coursePath = CoursePath(academyId, courseId);
        var gate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var course = await ReadObjectAsync(coursePath, cancellationToken);
            if (course is null) return Fail("course_not_found");
            var version = course["contentVersion"]?.GetValue<int>() ?? 1;
            if (version != expectedCourseVersion) return Fail("version_conflict");
            if (course["levelRefs"] is not JsonArray references) return Fail("course_levels_missing");
            if (references.OfType<JsonObject>().Any(item => item["id"]?.GetValue<string>() == levelId))
                return Fail("level_already_exists");

            var levelPath = LevelPath(academyId, courseId, levelId);
            if (File.Exists(levelPath)) return Fail("level_already_exists");
            var document = (JsonObject)level.DeepClone();
            document["schemaVersion"] ??= "1.0.0";
            document["status"] = "draft";
            document["version"] = 1;
            document["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            document["units"] ??= new JsonArray();
            document["assessments"] ??= new JsonArray();
            document["provenance"] ??= new JsonObject
            {
                ["license"] = "unknown",
                ["reviewStatus"] = "needs_review"
            };
            var order = references.OfType<JsonObject>()
                .Select(item => item["order"]?.GetValue<int>() ?? 0)
                .DefaultIfEmpty(0).Max() + 1000;
            await WriteAtomicallyAsync(levelPath, document, cancellationToken);
            references.Add(new JsonObject
            {
                ["id"] = levelId,
                ["path"] = $"levels/{levelId}.json",
                ["title"] = document["title"]?.DeepClone(),
                ["order"] = order,
                ["status"] = "draft",
                ["reviewStatus"] = "needs_review",
                ["version"] = 1
            });
            course["contentVersion"] = version + 1;
            course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            await WriteAtomicallyAsync(coursePath, course, cancellationToken);

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["courses"] is JsonArray courses)
                {
                    var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                        item["academyId"]?.GetValue<string>() == academyId
                        && item["id"]?.GetValue<string>() == courseId);
                    if (entry is not null)
                    {
                        entry["levelCount"] = (entry["levelCount"]?.GetValue<int>() ?? 0) + 1;
                        entry["status"] = course["status"]?.DeepClone();
                        entry["visibility"] = course["visibility"]?.DeepClone();
                        await WriteAtomicallyAsync(catalogPath, catalog!, cancellationToken);
                    }
                }
            }
            finally
            {
                catalogGate.Release();
            }
            return new ContentWriteResult(true, null, document);
        }
        catch (JsonException)
        {
            return Fail("course_document_invalid");
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<ContentWriteResult> UpdateCourseAsync(
        string academyId, string courseId, JsonObject replacement, int expectedVersion,
        CancellationToken cancellationToken)
    {
        if (replacement["isFree"] is not null
            && (replacement["isFree"] is not JsonValue freeValue || !freeValue.TryGetValue<bool>(out _)))
            return Fail("invalid_course_pricing");
        var currentCourse = await ReadObjectAsync(CoursePath(academyId, courseId), cancellationToken);
        if (currentCourse is null) return Fail("course_not_found");
        // Older clients may omit isFree on edits; preserve the stored value.
        replacement["isFree"] ??= currentCourse["isFree"]?.DeepClone() ?? JsonValue.Create(false);

        var catalogSnapshot = await ReadObjectAsync(
            Path.Combine(ContentRoot, "catalog", "courses-index.json"), cancellationToken);
        if (catalogSnapshot?["academies"] is not JsonArray academyEntries)
            return Fail("catalog_academies_missing");
        var academy = academyEntries.OfType<JsonObject>()
            .FirstOrDefault(item => item["id"]?.GetValue<string>() == academyId);
        var academyStage = academy?["stage"]?.GetValue<string>();
        var requestedStage = replacement["academic"]?["stage"]?.GetValue<string>();
        if (academyStage is null || requestedStage != academyStage)
            return Fail("academy_stage_mismatch");

        var result = await UpdateDocumentAsync(
            CoursePath(academyId, courseId), "course", courseId, "contentVersion",
            replacement, expectedVersion, cancellationToken);
        if (!result.Success) return result;

        var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        var gate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
            if (catalog?["courses"] is not JsonArray courses) return Fail("catalog_courses_missing");
            var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                item["academyId"]?.GetValue<string>() == academyId
                && item["id"]?.GetValue<string>() == courseId);
            if (entry is null) return Fail("catalog_course_missing");
            entry["title"] = result.Document?["title"]?.DeepClone();
            entry["description"] = result.Document?["description"]?.DeepClone();
            entry["stage"] = result.Document?["academic"]?["stage"]?.DeepClone();
            entry["status"] = result.Document?["status"]?.DeepClone();
            entry["visibility"] = result.Document?["visibility"]?.DeepClone();
            entry["reviewStatus"] = result.Document?["provenance"]?["reviewStatus"]?.DeepClone();
            entry["levelCount"] = (result.Document?["levelRefs"] as JsonArray)?.Count ?? 0;
            await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
            return result;
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<ContentWriteResult> UpdateLevelAsync(
        string academyId, string courseId, string levelId, JsonObject replacement,
        int expectedVersion, CancellationToken cancellationToken)
    {
        var result = await UpdateDocumentAsync(
            LevelPath(academyId, courseId, levelId), "level", levelId, "version",
            replacement, expectedVersion, cancellationToken, courseId);
        if (!result.Success) return result;

        var coursePath = CoursePath(academyId, courseId);
        var gate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var course = await ReadObjectAsync(coursePath, cancellationToken);
            if (course?["levelRefs"] is not JsonArray references) return Fail("course_levels_missing");
            var reference = references.OfType<JsonObject>()
                .FirstOrDefault(item => item["id"]?.GetValue<string>() == levelId);
            if (reference is null) return Fail("course_level_reference_missing");
            reference["title"] = result.Document?["title"]?.DeepClone();
            reference["status"] = result.Document?["status"]?.DeepClone();
            reference["version"] = result.Document?["version"]?.DeepClone();
            reference["reviewStatus"] = result.Document?["provenance"]?["reviewStatus"]?.DeepClone();
            course["contentVersion"] = (course["contentVersion"]?.GetValue<int>() ?? 1) + 1;
            course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            await WriteAtomicallyAsync(coursePath, course, cancellationToken);
            return result;
        }
        finally
        {
            gate.Release();
        }
    }

    public async Task<ContentWriteResult> AttachCourseMediaAssetAsync(
        string academyId, string courseId, Guid assetId, string kind,
        int expectedVersion, CancellationToken cancellationToken)
    {
        if (kind is not ("video" or "pdf")) return Fail("invalid_media_kind");
        var path = CoursePath(academyId, courseId);
        var current = await ReadObjectAsync(path, cancellationToken);
        if (current is null) return Fail("course_not_found");
        if (current["contentVersion"]?.GetValue<int>() != expectedVersion)
            return Fail("version_conflict", 409);

        if (current["media"] is not JsonObject media)
        {
            media = new JsonObject { ["videos"] = new JsonArray(), ["pdfs"] = new JsonArray() };
            current["media"] = media;
        }
        media["videos"] ??= new JsonArray();
        media["pdfs"] ??= new JsonArray();
        var collection = media[kind == "video" ? "videos" : "pdfs"] as JsonArray;
        if (collection is null) return Fail("invalid_media_collection");
        var assetIdText = assetId.ToString("N");
        if (collection.OfType<JsonObject>().Any(item => item["assetId"]?.GetValue<string>() == assetIdText))
            return Fail("media_asset_already_attached");
        if (kind == "video")
        {
            collection.Add(new JsonObject
            {
                ["assetId"] = assetIdText,
                ["provider"] = "private_storage",
                ["streamingOnly"] = true,
                ["watermark"] = true
            });
        }
        else
        {
            collection.Add(new JsonObject
            {
                ["assetId"] = assetIdText,
                ["placement"] = "course_resource",
                ["allowDownload"] = false,
                ["watermark"] = true
            });
        }
        return await UpdateDocumentAsync(
            path, current, "course", courseId, expectedVersion, "contentVersion", cancellationToken);
    }

    public Task<ContentWriteResult> AttachMediaAssetAsync(
        string academyId, string courseId, string levelId, string? unitId, string? lessonId,
        Guid assetId, string kind, int expectedVersion, CancellationToken cancellationToken)
    {
        var path = LevelPath(academyId, courseId, levelId);
        return MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (kind is not ("video" or "pdf") || (unitId is not null && lessonId is not null))
                return "invalid_media_target";
            JsonObject target = root;
            var placement = "level_resource";
            if (lessonId is not null)
            {
                var lesson = (root["units"] as JsonArray)?.OfType<JsonObject>()
                    .SelectMany(unit => (unit["lessons"] as JsonArray)?.OfType<JsonObject>()
                        ?? Enumerable.Empty<JsonObject>())
                    .FirstOrDefault(item => item["id"]?.GetValue<string>() == lessonId);
                if (lesson is null) return "lesson_not_found";
                target = lesson;
                placement = "lesson_resource";
            }
            else if (unitId is not null)
            {
                var unit = (root["units"] as JsonArray)?.OfType<JsonObject>()
                    .FirstOrDefault(item => item["id"]?.GetValue<string>() == unitId);
                if (unit is null) return "unit_not_found";
                target = unit;
                placement = "unit_resource";
            }

            if (target["media"] is not JsonObject media)
            {
                media = new JsonObject
                {
                    ["videos"] = new JsonArray(),
                    ["pdfs"] = new JsonArray()
                };
                target["media"] = media;
            }
            media["videos"] ??= new JsonArray();
            media["pdfs"] ??= new JsonArray();
            var collection = media[kind == "video" ? "videos" : "pdfs"] as JsonArray;
            if (collection is null) return "invalid_media_collection";
            var assetIdText = assetId.ToString("N");
            if (collection.OfType<JsonObject>().Any(item =>
                item["assetId"]?.GetValue<string>() == assetIdText))
                return "media_asset_already_attached";

            if (kind == "video")
            {
                collection.Add(new JsonObject
                {
                    ["assetId"] = assetIdText,
                    ["provider"] = "private_storage",
                    ["streamingOnly"] = true,
                    ["watermark"] = true
                });
            }
            else
            {
                collection.Add(new JsonObject
                {
                    ["assetId"] = assetIdText,
                    ["placement"] = placement,
                    ["allowDownload"] = false,
                    ["watermark"] = true
                });
            }
            return null;
        }, cancellationToken);
    }

    public Task<ContentWriteResult> AddLiveSessionAsync(
        string academyId, string courseId, string levelId, JsonObject session,
        int expectedVersion, CancellationToken cancellationToken)
    {
        var sessionId = session["id"]?.GetValue<string>() ?? "";
        var meetingUrl = session["meetingUrl"]?.GetValue<string>() ?? "";
        var startsAtText = session["startsAt"]?.GetValue<string>() ?? "";
        var endsAtText = session["endsAt"]?.GetValue<string>() ?? "";
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId) || !Safe(sessionId))
            return Task.FromResult(Fail("invalid_identifier"));
        if (session["provider"]?.GetValue<string>() != "google_meet")
            return Task.FromResult(Fail("unsupported_live_provider"));
        if (!Uri.TryCreate(meetingUrl, UriKind.Absolute, out var meetingUri)
            || meetingUri.Scheme != Uri.UriSchemeHttps
            || !meetingUri.Host.Equals("meet.google.com", StringComparison.OrdinalIgnoreCase))
            return Task.FromResult(Fail("invalid_google_meet_url"));
        if (!DateTimeOffset.TryParse(startsAtText, out var startsAt)
            || !DateTimeOffset.TryParse(endsAtText, out var endsAt)
            || endsAt <= startsAt)
            return Task.FromResult(Fail("invalid_live_session_time"));
        if (session["title"] is not JsonObject title
            || (string.IsNullOrWhiteSpace(title["ar"]?.GetValue<string>())
                && string.IsNullOrWhiteSpace(title["en"]?.GetValue<string>())))
            return Task.FromResult(Fail("live_session_title_required"));

        var path = LevelPath(academyId, courseId, levelId);
        return MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (root["liveSessions"] is not JsonArray sessions)
            {
                sessions = new JsonArray();
                root["liveSessions"] = sessions;
            }
            if (sessions.OfType<JsonObject>().Any(item => item["id"]?.GetValue<string>() == sessionId))
                return "live_session_id_exists";
            sessions.Add(new JsonObject
            {
                ["id"] = sessionId,
                ["provider"] = "google_meet",
                ["title"] = title.DeepClone(),
                ["startsAt"] = startsAt.ToUniversalTime().ToString("O"),
                ["endsAt"] = endsAt.ToUniversalTime().ToString("O"),
                ["meetingUrl"] = meetingUri.ToString(),
                ["status"] = "scheduled"
            });
            return null;
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> AddLessonAsync(
        string academyId, string courseId, string levelId, AddLessonRequest request,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)
            || !Safe(request.UnitId) || !Safe(request.Lesson["id"]?.GetValue<string>() ?? ""))
            return Fail("invalid_identifier");

        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, request.ExpectedVersion, root =>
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
            // Instructors may create content, but publication and approval remain an admin action.
            lesson["status"] = "draft";
            lesson["reviewStatus"] = "needs_review";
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
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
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

    public async Task<ContentWriteResult> AddAssessmentAsync(
        string academyId, string courseId, string levelId,
        JsonObject assessment, int expectedVersion, CancellationToken cancellationToken)
    {
        var assessmentId = assessment["id"] is JsonValue idValue
            && idValue.TryGetValue<string>(out var parsedId) ? parsedId : string.Empty;
        if (!Safe(assessmentId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (root["assessments"] is not JsonArray assessments)
                root["assessments"] = assessments = new JsonArray();
            if (assessments.Any(item => item is JsonObject existing
                && existing["id"]?.ToString() == assessmentId))
                return "assessment_already_exists";
            if (assessment["questions"] is not JsonArray questions || questions.Count == 0)
                return "questions_required";
            if (questions.Any(question => question is not JsonObject))
                return "invalid_assessment_question";
            if (assessment["maxAttempts"] is not null
                && (assessment["maxAttempts"] is not JsonValue maxAttemptsValue
                    || !maxAttemptsValue.TryGetValue<int>(out var maxAttempts)
                    || maxAttempts is < 1 or > 100))
                return "invalid_max_attempts";
            if (assessment["passThresholdPercent"] is not null
                && (assessment["passThresholdPercent"] is not JsonValue thresholdValue
                    || !thresholdValue.TryGetValue<decimal>(out var threshold)
                    || threshold is < 0 or > 100))
                return "invalid_pass_threshold";
            var questionIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var question in questions.OfType<JsonObject>())
            {
                var questionId = question["id"] is JsonValue questionIdValue
                    && questionIdValue.TryGetValue<string>(out var parsedQuestionId)
                    ? parsedQuestionId : string.Empty;
                if (!Safe(questionId) || !questionIds.Add(questionId))
                    return "question_ids_must_be_unique";
            }
            var created = (JsonObject)assessment.DeepClone();
            created["version"] = 1;
            created["status"] = "draft";
            created["reviewStatus"] = "needs_review";
            assessments.Add(created);
            return null;
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> UpdateAssessmentAsync(
        string academyId, string courseId, string levelId, string assessmentId,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken)
    {
        if (!Safe(assessmentId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (replacement["id"]?.GetValue<string>() != assessmentId) return "assessment_id_mismatch";
            if (replacement["questions"] is not JsonArray questions || questions.Count == 0)
                return "questions_required";
            if (questions.Any(question => question is not JsonObject))
                return "invalid_assessment_question";

            var questionIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var question in questions.OfType<JsonObject>())
            {
                var questionId = question["id"] is JsonValue idValue
                    && idValue.TryGetValue<string>(out var parsedId) ? parsedId : string.Empty;
                if (!Safe(questionId) || !questionIds.Add(questionId))
                    return "question_ids_must_be_unique";

                var type = "single_choice";
                if (question["type"] is not null
                    && (question["type"] is not JsonValue typeValue
                        || !typeValue.TryGetValue<string>(out type)))
                    return "invalid_assessment_question";

                if (question["points"] is not null
                    && (question["points"] is not JsonValue pointsValue
                        || !pointsValue.TryGetValue<decimal>(out var points)
                        || points <= 0))
                    return "invalid_question_points";

                if (type == "short_answer")
                {
                    if (question["correctTextAnswers"] is not JsonArray answers
                        || answers.Count == 0
                        || answers.Any(answer => answer is not JsonValue answerValue
                            || !answerValue.TryGetValue<string>(out var textAnswer)
                            || string.IsNullOrWhiteSpace(textAnswer)))
                        return "question_has_no_answer_key";
                    continue;
                }

                if (type is not ("single_choice" or "multiple_choice")
                    || question["options"] is not JsonArray options
                    || options.Count < 2
                    || options.Any(option => option is not JsonObject))
                    return "invalid_assessment_question";

                var optionIds = new HashSet<string>(StringComparer.Ordinal);
                foreach (var option in options.OfType<JsonObject>())
                {
                    var optionId = option["id"] is JsonValue optionValue
                        && optionValue.TryGetValue<string>(out var parsedOptionId)
                        ? parsedOptionId : string.Empty;
                    if (!Safe(optionId) || !optionIds.Add(optionId))
                        return "invalid_assessment_options";
                }

                var correctIds = new HashSet<string>(StringComparer.Ordinal);
                if (question["correctOptionIds"] is JsonArray correctOptions)
                {
                    foreach (var correctOption in correctOptions)
                    {
                        if (correctOption is not JsonValue correctValue
                            || !correctValue.TryGetValue<string>(out var correctId)
                            || !correctIds.Add(correctId))
                            return "invalid_assessment_answer_key";
                    }
                }
                else if (question["correctOptionId"] is JsonValue correctValue
                    && correctValue.TryGetValue<string>(out var correctId))
                {
                    correctIds.Add(correctId);
                }

                if (correctIds.Count == 0 || correctIds.Any(id => !optionIds.Contains(id))
                    || (type == "single_choice" && correctIds.Count != 1))
                    return "invalid_assessment_answer_key";
            }

            if (replacement["passThresholdPercent"] is not null
                && (replacement["passThresholdPercent"] is not JsonValue thresholdValue
                    || !thresholdValue.TryGetValue<decimal>(out var threshold)
                    || threshold is < 0 or > 100))
                return "invalid_pass_threshold";
            if (replacement["maxAttempts"] is not null
                && (replacement["maxAttempts"] is not JsonValue maxAttemptsValue
                    || !maxAttemptsValue.TryGetValue<int>(out var maxAttempts)
                    || maxAttempts is < 1 or > 100))
                return "invalid_max_attempts";
            if (root["assessments"] is not JsonArray assessments) return "assessments_missing";
            var index = assessments.ToList().FindIndex(item =>
                item is JsonObject assessment && assessment["id"]?.GetValue<string>() == assessmentId);
            if (index < 0) return "assessment_not_found";
            var old = (JsonObject)assessments[index]!;
            var updated = (JsonObject)replacement.DeepClone();
            updated["version"] = (old["version"]?.GetValue<int>() ?? 1) + 1;
            updated["status"] = "draft";
            updated["reviewStatus"] = "needs_review";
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

    public async Task<ContentWriteResult> ApproveLevelAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId))
            return Fail("invalid_identifier");

        var levelPath = LevelPath(academyId, courseId, levelId);
        var levelGate = Locks.GetOrAdd(levelPath, _ => new SemaphoreSlim(1, 1));
        await levelGate.WaitAsync(cancellationToken);
        try
        {
            var level = await ReadObjectAsync(levelPath, cancellationToken);
            if (level is null) return Fail("level_not_found");
            if (level["documentType"]?.GetValue<string>() != "level"
                || level["id"]?.GetValue<string>() != levelId
                || level["courseId"]?.GetValue<string>() != courseId)
                return Fail("document_identity_mismatch");
            if (level["units"] is not JsonArray units) return Fail("units_missing");

            // Validate the complete assessment bank before approving the level.
            // The learner grading service accepts only published assessments with valid answer keys.
            var assessmentIds = new HashSet<string>(StringComparer.Ordinal);
            if (level["assessments"] is JsonArray assessments)
            {
                if (assessments.Any(assessment => assessment is not JsonObject))
                    return Fail("invalid_assessment_document");
                foreach (var assessment in assessments.OfType<JsonObject>())
                {
                    var assessmentId = assessment["id"] is JsonValue assessmentIdValue
                        && assessmentIdValue.TryGetValue<string>(out var parsedAssessmentId)
                        ? parsedAssessmentId : string.Empty;
                    if (!Safe(assessmentId) || !assessmentIds.Add(assessmentId))
                        return Fail("invalid_assessment_identifier");

                    if (assessment["questions"] is not JsonArray questions || questions.Count == 0)
                        return Fail("assessment_has_no_questions");
                    if (assessment["passThresholdPercent"] is not null
                        && (assessment["passThresholdPercent"] is not JsonValue thresholdValue
                            || !thresholdValue.TryGetValue<decimal>(out var threshold)
                            || threshold is < 0 or > 100))
                        return Fail("invalid_pass_threshold");
                    if (assessment["version"] is not null
                        && (assessment["version"] is not JsonValue versionValue
                            || !versionValue.TryGetValue<int>(out var parsedVersion)
                            || parsedVersion < 1))
                        return Fail("invalid_assessment_version");
                    if (questions.Any(question => question is not JsonObject))
                        return Fail("invalid_assessment_question");

                    var questionIds = new HashSet<string>(StringComparer.Ordinal);
                    decimal totalQuestionPoints = 0;
                    foreach (var question in questions.OfType<JsonObject>())
                    {
                        var questionId = question["id"] is JsonValue questionIdValue
                            && questionIdValue.TryGetValue<string>(out var parsedQuestionId)
                            ? parsedQuestionId : string.Empty;
                        if (!Safe(questionId) || !questionIds.Add(questionId))
                            return Fail("invalid_assessment_question");

                        var questionPoints = 1m;
                        if (question["points"] is not null
                            && (question["points"] is not JsonValue pointsValue
                                || !pointsValue.TryGetValue<decimal>(out questionPoints)
                                || questionPoints < 0))
                            return Fail("invalid_question_points");
                        totalQuestionPoints += questionPoints;

                        var questionType = "single_choice";
                        if (question["type"] is not null)
                        {
                            if (question["type"] is not JsonValue typeValue
                                || !typeValue.TryGetValue<string>(out questionType))
                                return Fail("invalid_assessment_question");
                        }
                        if (questionType == "short_answer")
                        {
                            if (question["correctTextAnswers"] is not JsonArray textAnswers
                                || textAnswers.Count == 0
                                || textAnswers.Any(item => item is not JsonValue textValue
                                    || !textValue.TryGetValue<string>(out var textAnswer)
                                    || string.IsNullOrWhiteSpace(textAnswer)))
                                return Fail("question_has_no_answer_key");
                            continue;
                        }
                        if (questionType is not ("single_choice" or "multiple_choice")
                            || question["options"] is not JsonArray options
                            || options.Count < 2
                            || options.Any(option => option is not JsonObject))
                            return Fail("invalid_assessment_question");

                        var optionIds = new HashSet<string>(StringComparer.Ordinal);
                        foreach (var option in options.OfType<JsonObject>())
                        {
                            var optionId = option["id"] is JsonValue optionIdValue
                                && optionIdValue.TryGetValue<string>(out var parsedOptionId)
                                ? parsedOptionId : string.Empty;
                            if (!Safe(optionId) || !optionIds.Add(optionId))
                                return Fail("invalid_assessment_options");
                        }
                        if (optionIds.Count < 2) return Fail("invalid_assessment_options");

                        var correctIds = new HashSet<string>(StringComparer.Ordinal);
                        if (question["correctOptionIds"] is JsonArray correctOptionIds)
                        {
                            foreach (var correctOption in correctOptionIds)
                            {
                                if (correctOption is not JsonValue correctValue
                                    || !correctValue.TryGetValue<string>(out var correctId)
                                    || !correctIds.Add(correctId))
                                    return Fail("invalid_assessment_answer_key");
                            }
                        }
                        else if (question["correctOptionId"] is JsonValue correctOptionIdValue
                            && correctOptionIdValue.TryGetValue<string>(out var correctOptionId))
                        {
                            correctIds.Add(correctOptionId);
                        }
                        if (correctIds.Count == 0 || correctIds.Any(id => !optionIds.Contains(id))
                            || (questionType == "single_choice" && correctIds.Count != 1))
                            return Fail("invalid_assessment_answer_key");
                    }
                    if (totalQuestionPoints <= 0) return Fail("invalid_assessment_score");
                    assessment["status"] = "published";
                    assessment["reviewStatus"] = "approved";
                    assessment["version"] = assessment["version"] is JsonValue assessmentVersionValue
                        && assessmentVersionValue.TryGetValue<int>(out var assessmentVersion)
                        ? Math.Max(1, assessmentVersion) : 1;
                }
            }

            foreach (var unit in units.OfType<JsonObject>())
            {
                if (unit["lessons"] is not JsonArray lessons) continue;
                foreach (var lesson in lessons.OfType<JsonObject>())
                {
                    if (lesson["assessmentRefs"] is not JsonArray refs) continue;
                    foreach (var reference in refs)
                    {
                        if (reference is not JsonValue refValue
                            || !refValue.TryGetValue<string>(out var referencedAssessment)
                            || !assessmentIds.Contains(referencedAssessment))
                            return Fail("lesson_assessment_reference_not_found");
                    }
                }
            }

            var lessonCount = 0;
            foreach (var unit in units.OfType<JsonObject>())
            {
                if (unit["lessons"] is not JsonArray lessons) continue;
                foreach (var lesson in lessons.OfType<JsonObject>())
                {
                    lesson["status"] = "published";
                    lesson["reviewStatus"] = "approved";
                    lessonCount++;
                }
            }
            if (lessonCount == 0) return Fail("level_has_no_lessons");

            var coursePath = CoursePath(academyId, courseId);
            var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
            await courseGate.WaitAsync(cancellationToken);
            try
            {
                var course = await ReadObjectAsync(coursePath, cancellationToken);
                if (course is null) return Fail("course_not_found");
                if (course["levelRefs"] is not JsonArray references) return Fail("course_levels_missing");
                var reference = references.OfType<JsonObject>()
                    .FirstOrDefault(item => item["id"]?.GetValue<string>() == levelId);
                if (reference is null) return Fail("level_reference_not_found");

                level["status"] = "published";
                if (level["provenance"] is not JsonObject provenance)
                {
                    provenance = new JsonObject();
                    level["provenance"] = provenance;
                }
                provenance["reviewStatus"] = "approved";
                level["version"] = (level["version"]?.GetValue<int>() ?? 1) + 1;
                level["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                reference["status"] = "published";
                reference["reviewStatus"] = "approved";
                reference["version"] = level["version"]!.DeepClone();
                course["contentVersion"] = (course["contentVersion"]?.GetValue<int>() ?? 1) + 1;
                course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                await WriteAtomicallyAsync(levelPath, level, cancellationToken);
                await WriteAtomicallyAsync(coursePath, course, cancellationToken);
                return new ContentWriteResult(true, null, level);
            }
            finally
            {
                courseGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("document_invalid_json");
        }
        finally
        {
            levelGate.Release();
        }
    }

    public async Task<ContentWriteResult> PublishCourseAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId)) return Fail("invalid_identifier");
        var coursePath = CoursePath(academyId, courseId);
        var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await courseGate.WaitAsync(cancellationToken);
        try
        {
            var course = await ReadObjectAsync(coursePath, cancellationToken);
            if (course is null) return Fail("course_not_found");
            if (course["documentType"]?.GetValue<string>() != "course"
                || course["id"]?.GetValue<string>() != courseId)
                return Fail("document_identity_mismatch");
            if (course["levelRefs"] is not JsonArray references || references.Count == 0)
                return Fail("course_has_no_levels");
            if (references.Any(reference => reference is not JsonObject))
                return Fail("invalid_level_reference");

            foreach (var reference in references.OfType<JsonObject>())
            {
                var referencedId = reference["id"]?.GetValue<string>() ?? "";
                if (!Safe(referencedId)) return Fail("invalid_level_reference");
                if (reference["status"]?.GetValue<string>() != "published"
                    || reference["reviewStatus"]?.GetValue<string>() != "approved")
                    return Fail("course_contains_unapproved_levels");
                var levelPath = LevelPath(academyId, courseId, referencedId);
                var level = await ReadObjectAsync(levelPath, cancellationToken);
                if (level is null
                    || level["documentType"]?.GetValue<string>() != "level"
                    || level["id"]?.GetValue<string>() != referencedId
                    || level["courseId"]?.GetValue<string>() != courseId
                    || level["status"]?.GetValue<string>() != "published"
                    || level["provenance"]?["reviewStatus"]?.GetValue<string>() != "approved")
                    return Fail("course_contains_unapproved_levels");
            }

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["courses"] is not JsonArray courses) return Fail("catalog_courses_missing");
                var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                    item["academyId"]?.GetValue<string>() == academyId
                    && item["id"]?.GetValue<string>() == courseId);
                if (entry is null) return Fail("catalog_course_not_found");

                course["status"] = "published";
                course["visibility"] = "public";
                if (course["provenance"] is not JsonObject provenance)
                {
                    provenance = new JsonObject();
                    course["provenance"] = provenance;
                }
                provenance["reviewStatus"] = "approved";
                course["contentVersion"] = (course["contentVersion"]?.GetValue<int>() ?? 1) + 1;
                course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                entry["status"] = "published";
                entry["visibility"] = "public";
                entry["reviewStatus"] = "approved";
                entry["levelCount"] = references.Count;
                entry["title"] = course["title"]?.DeepClone();
                entry["description"] = course["description"]?.DeepClone();
                catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                await WriteAtomicallyAsync(coursePath, course, cancellationToken);
                await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                return new ContentWriteResult(true, null, course);
            }
            finally
            {
                catalogGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("document_invalid_json");
        }
        finally
        {
            courseGate.Release();
        }
    }

    private async Task<ContentWriteResult> MutateLevelAsync(
        string path, string academyId, string courseId, string levelId, int expectedVersion,
        Func<JsonObject, string?> mutation, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId))
            return Fail("invalid_identifier");

        var levelGate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await levelGate.WaitAsync(cancellationToken);
        try
        {
            var coursePath = CoursePath(academyId, courseId);
            var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
            await courseGate.WaitAsync(cancellationToken);
            try
            {
                var root = await ReadObjectAsync(path, cancellationToken);
                if (root is null) return Fail("level_not_found");
                if (root["documentType"]?.GetValue<string>() != "level"
                    || root["id"]?.GetValue<string>() != levelId
                    || root["courseId"]?.GetValue<string>() != courseId)
                    return Fail("document_identity_mismatch");

                var course = await ReadObjectAsync(coursePath, cancellationToken);
                if (course is null) return Fail("course_not_found");
                if (course["documentType"]?.GetValue<string>() != "course"
                    || course["id"]?.GetValue<string>() != courseId)
                    return Fail("course_identity_mismatch");
                if (course["levelRefs"] is not JsonArray references)
                    return Fail("course_levels_missing");
                var reference = references.OfType<JsonObject>()
                    .FirstOrDefault(item => item["id"]?.GetValue<string>() == levelId);
                if (reference is null) return Fail("level_reference_not_found");

                var version = root["version"]?.GetValue<int>() ?? 1;
                if (version != expectedVersion) return Fail("version_conflict");
                var error = mutation(root);
                if (error is not null) return Fail(error);

                // Any edit invalidates the previous approval. Never leave changed
                // content publicly visible until an administrator reviews it again.
                root["status"] = "draft";
                if (root["provenance"] is not JsonObject levelProvenance)
                {
                    levelProvenance = new JsonObject();
                    root["provenance"] = levelProvenance;
                }
                levelProvenance["reviewStatus"] = "needs_review";

                root["version"] = version + 1;
                root["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                reference["version"] = version + 1;
                reference["status"] = "draft";
                reference["reviewStatus"] = "needs_review";
                reference["title"] = root["title"]?.DeepClone();

                course["status"] = "draft";
                course["visibility"] = "private";
                if (course["provenance"] is not JsonObject courseProvenance)
                {
                    courseProvenance = new JsonObject();
                    course["provenance"] = courseProvenance;
                }
                courseProvenance["reviewStatus"] = "needs_review";
                course["contentVersion"] = (course["contentVersion"]?.GetValue<int>() ?? 1) + 1;
                course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
                var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
                await catalogGate.WaitAsync(cancellationToken);
                try
                {
                    var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                    if (catalog?["courses"] is not JsonArray catalogCourses)
                        return Fail("catalog_courses_missing");
                    var catalogEntry = catalogCourses.OfType<JsonObject>().FirstOrDefault(item =>
                        item["academyId"]?.GetValue<string>() == academyId
                        && item["id"]?.GetValue<string>() == courseId);
                    if (catalogEntry is null) return Fail("catalog_course_not_found");

                    catalogEntry["status"] = "draft";
                    catalogEntry["visibility"] = "private";
                    catalogEntry["reviewStatus"] = "needs_review";
                    catalogEntry["levelCount"] = course["levelRefs"] is JsonArray levelReferences
                        ? levelReferences.Count : 0;
                    catalogEntry["title"] = course["title"]?.DeepClone();
                    catalogEntry["description"] = course["description"]?.DeepClone();
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                    await WriteAtomicallyAsync(path, root, cancellationToken);
                    await WriteAtomicallyAsync(coursePath, course, cancellationToken);
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                    return new ContentWriteResult(true, null, root);
                }
                finally
                {
                    catalogGate.Release();
                }
            }
            finally
            {
                courseGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("document_invalid_json");
        }
        finally
        {
            levelGate.Release();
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
