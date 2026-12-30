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
        if (!IsSafeContentPath(path)) return null;
        return await ReadTextBoundedAsync(path, cancellationToken);
    }

    public async Task<bool> IsCoursePublishedForLearnersAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        var json = await ReadCourseForEditingAsync(academyId, courseId, cancellationToken);
        if (json is null) return false;
        try
        {
            var course = JsonNode.Parse(json) as JsonObject;
            var visibility = ReadString(course?["visibility"]);
            return ReadString(course?["documentType"]) == "course"
                && ReadString(course?["id"]) == courseId
                && ReadString(course?["status"]) == "published"
                && (visibility == "public" || visibility == "unlisted")
                && ReadString(course?["provenance"]?["reviewStatus"]) == "approved";
        }
        catch (JsonException)
        {
            return false;
        }
    }

    public async Task<string?> ReadLevelForEditingAsync(
        string academyId, string courseId, string levelId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)) return null;
        var path = LevelPath(academyId, courseId, levelId);
        if (!IsSafeContentPath(path)) return null;
        return await ReadTextBoundedAsync(path, cancellationToken);
    }

    public async Task<bool> IsLevelPublishedForLearnersAsync(
        string academyId, string courseId, string? levelId, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(levelId)) return true;
        var json = await ReadLevelForEditingAsync(academyId, courseId, levelId, cancellationToken);
        if (json is null) return false;
        try
        {
            var level = JsonNode.Parse(json) as JsonObject;
            var reviewStatus = ReadString(level?["provenance"]?["reviewStatus"])
                ?? ReadString(level?["reviewStatus"]);
            return ReadString(level?["documentType"]) == "level"
                && ReadString(level?["id"]) == levelId
                && ReadString(level?["courseId"]) == courseId
                && ReadString(level?["status"]) == "published"
                && reviewStatus == "approved";
        }
        catch (JsonException)
        {
            return false;
        }
    }

    public async Task<bool> IsLessonPublishedForLearnersAsync(
        string academyId, string courseId, string? levelId, string? lessonId,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(lessonId)) return true;
        if (string.IsNullOrWhiteSpace(levelId)) return false;
        var json = await ReadLevelForEditingAsync(academyId, courseId, levelId, cancellationToken);
        if (json is null) return false;
        try
        {
            var level = JsonNode.Parse(json) as JsonObject;
            if (ReadString(level?["documentType"]) != "level"
                || ReadString(level?["id"]) != levelId
                || ReadString(level?["courseId"]) != courseId)
                return false;
            var lesson = (level?["units"] as JsonArray ?? new JsonArray())
                .OfType<JsonObject>()
                .SelectMany(unit => (unit["lessons"] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                .FirstOrDefault(item => ReadString(item["id"]) == lessonId);
            var reviewStatus = ReadString(lesson?["reviewStatus"]);
            return ReadString(lesson?["status"]) == "published"
                && reviewStatus == "approved";
        }
        catch (JsonException)
        {
            return false;
        }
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
            if (academies.OfType<JsonObject>().Any(item => ReadString(item["id"]) == academyId))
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


    public async Task<IReadOnlyCollection<string>> ListOwnedCourseIdsAsync(
        string academyId, Guid ownerUserId, CancellationToken cancellationToken)
    {
        if (!Safe(academyId)) return Array.Empty<string>();
        var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
        if (!IsSafeContentPath(catalogPath)) return Array.Empty<string>();
        var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
        if (catalog?["courses"] is not JsonArray courses) return Array.Empty<string>();

        var owned = new List<string>();
        foreach (var entry in courses.OfType<JsonObject>())
        {
            if (ReadString(entry["academyId"]) != academyId) continue;
            var courseId = ReadString(entry["id"]);
            if (courseId is null || !Safe(courseId)) continue;
            var coursePath = CoursePath(academyId, courseId);
            if (!IsSafeContentPath(coursePath)) continue;
            var course = await ReadObjectAsync(coursePath, cancellationToken);
            var creator = ReadString(course?["provenance"]?["createdByUserId"]);
            if (Guid.TryParse(creator, out var creatorId) && creatorId == ownerUserId)
                owned.Add(courseId);
        }
        return owned;
    }

    public async Task<ContentWriteResult> CreateCourseAsync(
        string academyId, JsonObject course, CancellationToken cancellationToken)
    {
        var courseId = ReadString(course["id"]) ?? "";
        if (!Safe(academyId) || !Safe(courseId)) return Fail("invalid_identifier");
        if (ReadString(course["documentType"]) != "course") return Fail("invalid_course_document");
        var coursePath = CoursePath(academyId, courseId);
        var gate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            if (!IsSafeContentPath(coursePath)) return Fail("unsafe_content_path");
            if (File.Exists(coursePath)) return Fail("course_already_exists");
            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["academies"] is not JsonArray academies
                    || catalog["courses"] is not JsonArray courses)
                    return Fail("catalog_invalid");
                var academy = academies.OfType<JsonObject>()
                    .FirstOrDefault(item => ReadString(item["id"]) == academyId);
                if (academy is null) return Fail("academy_not_found");
                if (courses.OfType<JsonObject>().Any(item =>
                    ReadString(item["academyId"]) == academyId
                    && ReadString(item["id"]) == courseId))
                    return Fail("course_already_exists");

                var document = (JsonObject)course.DeepClone();
                document["schemaVersion"] ??= "1.0.0";
                document["status"] = "draft";
                document["visibility"] = "private";
                document["contentVersion"] = 1;
                document["createdAt"] ??= DateTimeOffset.UtcNow.ToString("O");
                document["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                document["levelRefs"] ??= new JsonArray();
                document["provenance"] ??= new JsonObject
                {
                    ["license"] = "unknown",
                    ["reviewStatus"] = "needs_review"
                };

                if (!IsWithinDocumentLimit(document)) return Fail("document_too_large");

                var academyStage = ReadString(academy["stage"]);
                var courseStage = ReadString(document["academic"]?["stage"]);
                if (academyStage is null || courseStage != academyStage)
                    return Fail("academy_stage_mismatch");

                var originalCatalog = (JsonObject)catalog.DeepClone();
                var courseWritten = false;
                try
                {
                    await WriteAtomicallyAsync(coursePath, document, cancellationToken);
                    courseWritten = true;
                    var catalogEntry = new JsonObject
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
                    };
                    if (document["contentDomain"] is not null)
                        catalogEntry["contentDomain"] = document["contentDomain"]!.DeepClone();
                    if (document["learningProfile"] is not null)
                        catalogEntry["learningProfile"] = document["learningProfile"]!.DeepClone();
                    courses.Add(catalogEntry);
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                    return new ContentWriteResult(true, null, document);
                }
                catch
                {
                    // Keep the course file and catalog index atomic from the caller's perspective.
                    try
                    {
                        await WriteAtomicallyAsync(catalogPath, originalCatalog, CancellationToken.None);
                    }
                    catch
                    {
                        // Preserve the original failure; reconciliation can repair a failed rollback.
                    }
                    if (courseWritten)
                    {
                        try
                        {
                            if (IsSafeContentPath(coursePath) && File.Exists(coursePath)) File.Delete(coursePath);
                        }
                        catch
                        {
                            // Preserve the original failure; reconciliation can remove an orphan.
                        }
                    }
                    throw;
                }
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
        var levelId = ReadString(level["id"]) ?? "";
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)) return Fail("invalid_identifier");
        if (ReadString(level["documentType"]) != "level"
            || ReadString(level["courseId"]) != courseId)
            return Fail("invalid_level_document");

        var coursePath = CoursePath(academyId, courseId);
        var gate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var course = await ReadObjectAsync(coursePath, cancellationToken);
            if (course is null) return Fail("course_not_found");
            var version = ReadInt(course["contentVersion"], 1);
            if (version != expectedCourseVersion) return Fail("version_conflict");
            if (version < 1 || version == int.MaxValue) return Fail("version_exhausted");
            var originalCourse = (JsonObject)course.DeepClone();
            if (course["levelRefs"] is not JsonArray references) return Fail("course_levels_missing");
            var existingReferences = references.Select(item => item as JsonObject).ToArray();
            if (existingReferences.Any(item => item is null))
                return Fail("invalid_level_reference");
            var existingIds = existingReferences
                .Select(item => ReadString(item!["id"]))
                .ToArray();
            if (existingIds.Any(id => id is null || !Safe(id))
                || existingIds.Distinct(StringComparer.Ordinal).Count() != existingIds.Length)
                return Fail("invalid_level_reference");
            if (existingIds.Contains(levelId, StringComparer.Ordinal))
                return Fail("level_already_exists");

            var levelPath = LevelPath(academyId, courseId, levelId);
            if (!IsSafeContentPath(levelPath)) return Fail("unsafe_content_path");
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
            if (!IsWithinDocumentLimit(document)) return Fail("document_too_large");
            var existingOrders = existingReferences
                .Select(item => ReadInt(item!["order"], 0))
                .ToArray();
            if (existingOrders.Any(value => value < 0)
                || existingOrders.Distinct().Count() != existingOrders.Length)
                return Fail("invalid_level_order");
            var maximumOrder = existingOrders.DefaultIfEmpty(0).Max();
            if (maximumOrder > int.MaxValue - 1000)
                return Fail("level_order_exhausted");
            var order = maximumOrder + 1000;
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
            try
            {
                await WriteAtomicallyAsync(coursePath, course, cancellationToken);
            }
            catch
            {
                // The level file must not remain orphaned if the course reference
                // cannot be persisted. Preserve the original failure.
                try
                {
                    if (IsSafeContentPath(levelPath) && File.Exists(levelPath)) File.Delete(levelPath);
                }
                catch
                {
                    // Best-effort rollback; the original persistence error is authoritative.
                }
                throw;
            }

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            var catalogGateHeld = false;
            try
            {
                await catalogGate.WaitAsync(cancellationToken);
                catalogGateHeld = true;
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["courses"] is not JsonArray courses)
                    throw new InvalidDataException("catalog_courses_missing");
                var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                    ReadString(item["academyId"]) == academyId
                    && ReadString(item["id"]) == courseId);
                if (entry is null)
                    throw new InvalidDataException("catalog_course_missing");

                var existingLevelCount = ReadInt(entry["levelCount"], 0);
                if (existingLevelCount < 0)
                    throw new InvalidDataException("invalid_catalog_level_count");
                if (existingLevelCount == int.MaxValue)
                    throw new InvalidDataException("catalog_level_count_exhausted");
                entry["levelCount"] = existingLevelCount + 1;
                entry["status"] = course["status"]?.DeepClone();
                entry["visibility"] = course["visibility"]?.DeepClone();
                catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
            }
            catch (Exception exception)
            {
                // A level is not committed unless its course and catalog indexes agree.
                try
                {
                    await WriteAtomicallyAsync(coursePath, originalCourse, CancellationToken.None);
                    if (IsSafeContentPath(levelPath) && File.Exists(levelPath)) File.Delete(levelPath);
                }
                catch
                {
                    // Preserve the catalog persistence error; recovery can reconcile files.
                }

                if (exception is InvalidDataException)
                    return Fail(exception.Message);
                throw;
            }
            finally
            {
                if (catalogGateHeld) catalogGate.Release();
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

    /// <summary>
    /// Commits an imported curriculum to the file-backed learner catalogue while
    /// invoking the PostgreSQL transaction callback before returning success.
    /// New courses and every level remain private drafts pending review.
    /// If either the file writes or database callback fails, written files and
    /// the catalogue entry are rolled back best-effort.
    /// </summary>
    public async Task<ContentWriteResult> ImportCoursePackageAsync(
        string academyId,
        JsonObject sourceCourse,
        IReadOnlyList<JsonObject> sourceLevels,
        Guid importingUserId,
        Func<CancellationToken, Task> commitDatabaseAsync,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || importingUserId == Guid.Empty)
            return Fail("invalid_identifier");
        ArgumentNullException.ThrowIfNull(sourceCourse);
        ArgumentNullException.ThrowIfNull(sourceLevels);
        ArgumentNullException.ThrowIfNull(commitDatabaseAsync);

        var courseId = ReadString(sourceCourse["id"]) ?? "";
        if (!Safe(courseId) || ReadString(sourceCourse["documentType"]) != "course")
            return Fail("invalid_course_document");
        if (sourceLevels.Count == 0)
            return Fail("curriculum_requires_at_least_one_level");

        var levelIds = new HashSet<string>(StringComparer.Ordinal);
        foreach (var level in sourceLevels)
        {
            var levelId = ReadString(level["id"]) ?? "";
            if (!Safe(levelId) || !levelIds.Add(levelId)
                || ReadString(level["documentType"]) != "level"
                || ReadString(level["courseId"]) != courseId)
                return Fail("invalid_or_duplicate_level_document");
        }

        var coursePath = CoursePath(academyId, courseId);
        var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await courseGate.WaitAsync(cancellationToken);
        try
        {
            if (!IsSafeContentPath(coursePath))
                return Fail("unsafe_content_path");
            if (File.Exists(coursePath))
                return Fail("course_already_exists");

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["academies"] is not JsonArray academies
                    || catalog["courses"] is not JsonArray courses)
                    return Fail("catalog_invalid");

                var academy = academies.OfType<JsonObject>()
                    .FirstOrDefault(item => ReadString(item["id"]) == academyId);
                if (academy is null)
                    return Fail("academy_not_found");
                if (courses.OfType<JsonObject>().Any(item =>
                    ReadString(item["academyId"]) == academyId
                    && ReadString(item["id"]) == courseId))
                    return Fail("course_already_exists");

                var courseDocument = (JsonObject)sourceCourse.DeepClone();
                courseDocument["schemaVersion"] ??= "1.0.0";
                courseDocument["status"] = "draft";
                courseDocument["visibility"] = "private";
                courseDocument["contentVersion"] = 1;
                courseDocument["createdAt"] = DateTimeOffset.UtcNow.ToString("O");
                courseDocument["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                var provenance = courseDocument["provenance"] as JsonObject ?? new JsonObject();
                courseDocument["provenance"] = provenance;
                provenance["createdByUserId"] = importingUserId.ToString("D");
                provenance["reviewStatus"] = "needs_review";
                provenance["reviewedByUserId"] = null;
                provenance["reviewedAt"] = null;
                provenance["reviewNotes"] = null;
                provenance["license"] ??= "unknown";

                var academyStage = ReadString(academy["stage"]);
                var courseStage = ReadString(courseDocument["academic"]?["stage"]);
                if (academyStage is null || courseStage != academyStage)
                    return Fail("academy_stage_mismatch");

                var references = new JsonArray();
                var levelDocuments = new List<(string Id, string Path, JsonObject Document)>();
                var levelOrder = 0;
                foreach (var sourceLevel in sourceLevels)
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    var levelId = ReadString(sourceLevel["id"])!;
                    var levelPath = LevelPath(academyId, courseId, levelId);
                    if (!IsSafeContentPath(levelPath))
                        return Fail("unsafe_content_path");
                    if (File.Exists(levelPath))
                        return Fail("level_already_exists");

                    var levelDocument = (JsonObject)sourceLevel.DeepClone();
                    levelDocument["schemaVersion"] ??= "1.0.0";
                    levelDocument["status"] = "draft";
                    levelDocument["version"] = 1;
                    levelDocument["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    levelDocument["units"] ??= new JsonArray();
                    levelDocument["assessments"] ??= new JsonArray();

                    var levelProvenance = levelDocument["provenance"] as JsonObject ?? new JsonObject();
                    levelDocument["provenance"] = levelProvenance;
                    levelProvenance["createdByUserId"] = importingUserId.ToString("D");
                    levelProvenance["reviewStatus"] = "needs_review";
                    levelProvenance["reviewedByUserId"] = null;
                    levelProvenance["reviewedAt"] = null;
                    levelProvenance["reviewNotes"] = null;
                    levelProvenance["license"] ??= provenance["license"]?.DeepClone() ?? JsonValue.Create("unknown");

                    if (!IsWithinDocumentLimit(levelDocument))
                        return Fail("document_too_large");
                    levelOrder = checked(levelOrder + 1000);
                    references.Add(new JsonObject
                    {
                        ["id"] = levelId,
                        ["path"] = $"levels/{levelId}.json",
                        ["title"] = levelDocument["title"]?.DeepClone(),
                        ["order"] = levelOrder,
                        ["status"] = "draft",
                        ["reviewStatus"] = "needs_review",
                        ["version"] = 1
                    });
                    levelDocuments.Add((levelId, levelPath, levelDocument));
                }

                courseDocument["levelRefs"] = references;
                if (!IsWithinDocumentLimit(courseDocument))
                    return Fail("document_too_large");

                var originalCatalog = (JsonObject)catalog.DeepClone();
                var writtenPaths = new List<string>();
                var catalogWritten = false;
                try
                {
                    foreach (var level in levelDocuments)
                    {
                        await WriteAtomicallyAsync(level.Path, level.Document, cancellationToken);
                        writtenPaths.Add(level.Path);
                    }

                    await WriteAtomicallyAsync(coursePath, courseDocument, cancellationToken);
                    writtenPaths.Add(coursePath);

                    var catalogEntry = new JsonObject
                    {
                        ["id"] = courseId,
                        ["academyId"] = academyId,
                        ["title"] = courseDocument["title"]?.DeepClone(),
                        ["description"] = courseDocument["description"]?.DeepClone(),
                        ["path"] = $"academies/{academyId}/courses/{courseId}/course.json",
                        ["levelCount"] = levelDocuments.Count,
                        ["stage"] = academyStage,
                        ["status"] = "draft",
                        ["visibility"] = "private",
                        ["reviewStatus"] = "needs_review"
                    };
                    if (courseDocument["contentDomain"] is not null)
                        catalogEntry["contentDomain"] = courseDocument["contentDomain"]!.DeepClone();
                    if (courseDocument["learningProfile"] is not null)
                        catalogEntry["learningProfile"] = courseDocument["learningProfile"]!.DeepClone();
                    courses.Add(catalogEntry);
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                    catalogWritten = true;

                    // The caller inserts content, asset and import records in one
                    // PostgreSQL transaction and commits it only after all file
                    // projections have been written successfully.
                    await commitDatabaseAsync(cancellationToken);
                    return new ContentWriteResult(true, null, courseDocument);
                }
                catch
                {
                    if (catalogWritten)
                    {
                        try
                        {
                            await WriteAtomicallyAsync(catalogPath, originalCatalog, CancellationToken.None);
                        }
                        catch
                        {
                            // Preserve the original exception; reconciliation can repair a stale catalogue.
                        }
                    }
                    foreach (var writtenPath in writtenPaths.AsEnumerable().Reverse())
                    {
                        try
                        {
                            if (IsSafeContentPath(writtenPath) && File.Exists(writtenPath))
                                File.Delete(writtenPath);
                        }
                        catch
                        {
                            // Preserve the original exception; reconciliation can remove an orphan file.
                        }
                    }
                    throw;
                }
            }
            finally
            {
                catalogGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("curriculum_document_invalid_json");
        }
        catch (OverflowException)
        {
            return Fail("level_order_exhausted");
        }
        finally
        {
            courseGate.Release();
        }
    }

    public async Task<ContentWriteResult> UpdateCourseAsync(
        string academyId, string courseId, JsonObject replacement, int expectedVersion,
        CancellationToken cancellationToken)
    {
        if (replacement is null) return Fail("invalid_document");
        if (!Safe(academyId) || !Safe(courseId)) return Fail("invalid_identifier");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        if (ReadString(replacement["documentType"]) != "course"
            || ReadString(replacement["id"]) != courseId)
            return Fail("document_identity_mismatch");

        var coursePath = CoursePath(academyId, courseId);
        var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await courseGate.WaitAsync(cancellationToken);
        try
        {
            var originalCourse = await ReadObjectAsync(coursePath, cancellationToken);
            if (originalCourse is null) return Fail("document_not_found");
            if (ReadString(originalCourse["documentType"]) != "course"
                || ReadString(originalCourse["id"]) != courseId)
                return Fail("document_identity_mismatch");
            var currentVersion = ReadInt(originalCourse["contentVersion"], 1);
            if (currentVersion != expectedVersion) return Fail("version_conflict");
            if (currentVersion < 1 || currentVersion == int.MaxValue) return Fail("version_exhausted");

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            var updatedCourse = (JsonObject)replacement.DeepClone();
            // Editorial lifecycle is server-managed. General course editing must
            // never publish, unpublish, or silently approve a course by changing
            // fields in the submitted JSON document.
            updatedCourse["status"] = originalCourse["status"]?.DeepClone();
            updatedCourse["visibility"] = originalCourse["visibility"]?.DeepClone();
            if (originalCourse["provenance"] is JsonObject originalProvenance)
                updatedCourse["provenance"] = originalProvenance.DeepClone();
            else
                updatedCourse.Remove("provenance");
            // Level references are server-managed: a course edit must not be able to
            // detach existing level documents by submitting a shortened or empty array.
            updatedCourse["levelRefs"] = originalCourse["levelRefs"]?.DeepClone() ?? new JsonArray();
            updatedCourse["contentVersion"] = currentVersion + 1;
            updatedCourse["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            if (!IsWithinDocumentLimit(updatedCourse)) return Fail("document_too_large");
            var courseWritten = false;
            try
            {
                await WriteAtomicallyAsync(coursePath, updatedCourse, cancellationToken);
                courseWritten = true;

                await catalogGate.WaitAsync(cancellationToken);
                try
                {
                    var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                    if (catalog?["academies"] is not JsonArray academies)
                        throw new InvalidDataException("catalog_academies_missing");
                    if (catalog["courses"] is not JsonArray courses)
                        throw new InvalidDataException("catalog_courses_missing");

                    var academy = academies.OfType<JsonObject>()
                        .FirstOrDefault(item => ReadString(item["id"]) == academyId);
                    var academyStage = ReadString(academy?["stage"]);
                    var requestedStage = ReadString(updatedCourse["academic"]?["stage"]);
                    if (academyStage is null || requestedStage != academyStage)
                        throw new InvalidDataException("academy_stage_mismatch");

                    var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                        ReadString(item["academyId"]) == academyId
                        && ReadString(item["id"]) == courseId);
                    if (entry is null)
                        throw new InvalidDataException("catalog_course_missing");

                    entry["title"] = updatedCourse["title"]?.DeepClone();
                    entry["description"] = updatedCourse["description"]?.DeepClone();
                    entry["stage"] = updatedCourse["academic"]?["stage"]?.DeepClone();
                    entry["status"] = updatedCourse["status"]?.DeepClone();
                    entry["visibility"] = updatedCourse["visibility"]?.DeepClone();
                    entry["reviewStatus"] = updatedCourse["provenance"]?["reviewStatus"]?.DeepClone();
                    entry["levelCount"] = (updatedCourse["levelRefs"] as JsonArray)?.Count ?? 0;
                    // The academy catalogue is the teacher/admin discovery surface.
                    // Keep the course locale profile in sync with the authoritative
                    // document so every workspace can configure its editor correctly.
                    foreach (var property in new[] { "contentDomain", "learningProfile" })
                    {
                        if (updatedCourse[property] is not null)
                            entry[property] = updatedCourse[property]!.DeepClone();
                        else
                            entry.Remove(property);
                    }
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                }
                finally
                {
                    catalogGate.Release();
                }

                return new ContentWriteResult(true, null, updatedCourse);
            }
            catch (Exception exception)
            {
                if (courseWritten)
                {
                    try
                    {
                        await WriteAtomicallyAsync(coursePath, originalCourse, CancellationToken.None);
                    }
                    catch
                    {
                        // Preserve the catalog failure; recovery can reconcile a failed rollback.
                    }
                }

                if (exception is InvalidDataException)
                    return Fail(exception.Message);
                if (exception is JsonException)
                    return Fail("catalog_invalid_json");
                throw;
            }
        }
        finally
        {
            courseGate.Release();
        }
    }

    public async Task<ContentWriteResult> SubmitCourseForReviewAsync(
        string academyId, string courseId, string submitterId, int expectedVersion,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Guid.TryParse(submitterId, out _))
            return Fail("invalid_identifier");
        if (expectedVersion < 1) return Fail("invalid_expected_version");

        var coursePath = CoursePath(academyId, courseId);
        var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await courseGate.WaitAsync(cancellationToken);
        try
        {
            var original = await ReadObjectAsync(coursePath, cancellationToken);
            if (original is null) return Fail("document_not_found");
            if (ReadString(original["documentType"]) != "course"
                || ReadString(original["id"]) != courseId)
                return Fail("document_identity_mismatch");
            var version = ReadInt(original["contentVersion"], 1);
            if (version != expectedVersion) return Fail("version_conflict");
            if (version < 1 || version == int.MaxValue) return Fail("version_exhausted");

            var provenance = original["provenance"] as JsonObject;
            var reviewStatus = ReadString(provenance?["reviewStatus"])
                ?? ReadString(original["reviewStatus"]);
            if (ReadString(original["status"]) != "draft"
                || reviewStatus is not ("needs_review" or "rejected"))
                return Fail("course_not_resubmittable");

            var updated = (JsonObject)original.DeepClone();
            var updatedProvenance = updated["provenance"] as JsonObject;
            if (updatedProvenance is null)
            {
                updatedProvenance = new JsonObject();
                updated["provenance"] = updatedProvenance;
            }
            updatedProvenance["reviewStatus"] = "in_review";
            updatedProvenance["submittedByUserId"] = submitterId;
            updatedProvenance["submittedAt"] = DateTimeOffset.UtcNow.ToString("O");
            updatedProvenance["reviewedByUserId"] = null;
            updatedProvenance["reviewedAt"] = null;
            updatedProvenance["reviewNotes"] = null;
            updated["status"] = "review";
            updated["visibility"] = "private";
            updated["contentVersion"] = version + 1;
            updated["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            if (!IsWithinDocumentLimit(updated)) return Fail("document_too_large");

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["courses"] is not JsonArray courses)
                    return Fail("catalog_invalid");
                var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                    ReadString(item["academyId"]) == academyId
                    && ReadString(item["id"]) == courseId);
                if (entry is null) return Fail("catalog_course_missing");

                await WriteAtomicallyAsync(coursePath, updated, cancellationToken);
                try
                {
                    entry["status"] = "review";
                    entry["visibility"] = "private";
                    entry["reviewStatus"] = "in_review";
                    entry["reviewNotes"] = null;
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                }
                catch
                {
                    await WriteAtomicallyAsync(coursePath, original, CancellationToken.None);
                    throw;
                }
                return new ContentWriteResult(true, null, updated);
            }
            finally
            {
                catalogGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("catalog_invalid_json");
        }
        finally
        {
            courseGate.Release();
        }
    }

    public async Task<ContentWriteResult> ReviewCourseAsync(
        string academyId, string courseId, string decision, string reviewerId,
        string? notes, int expectedVersion, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Guid.TryParse(reviewerId, out _))
            return Fail("invalid_identifier");
        if (decision is not ("approve" or "reject")) return Fail("invalid_review_decision");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        var normalizedNotes = notes?.Trim();
        if (decision == "reject" && string.IsNullOrWhiteSpace(normalizedNotes))
            return Fail("review_rejection_reason_required");
        if (normalizedNotes is { Length: > 2000 }) return Fail("review_notes_too_long");

        var coursePath = CoursePath(academyId, courseId);
        var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
        await courseGate.WaitAsync(cancellationToken);
        try
        {
            var original = await ReadObjectAsync(coursePath, cancellationToken);
            if (original is null) return Fail("document_not_found");
            if (ReadString(original["documentType"]) != "course"
                || ReadString(original["id"]) != courseId)
                return Fail("document_identity_mismatch");
            var version = ReadInt(original["contentVersion"], 1);
            if (version != expectedVersion) return Fail("version_conflict");
            if (version < 1 || version == int.MaxValue) return Fail("version_exhausted");

            var provenance = original["provenance"] as JsonObject;
            var reviewStatus = ReadString(provenance?["reviewStatus"])
                ?? ReadString(original["reviewStatus"]);
            if (reviewStatus is not ("needs_review" or "in_review")
                || ReadString(original["status"]) is not ("draft" or "review"))
                return Fail("course_not_awaiting_review");

            var createdBy = ReadString(provenance?["createdByUserId"]);
            if (Guid.TryParse(createdBy, out var creatorId)
                && Guid.TryParse(reviewerId, out var reviewerGuid)
                && creatorId == reviewerGuid)
                return Fail("creator_cannot_review_own_course");

            var updated = (JsonObject)original.DeepClone();
            var updatedProvenance = updated["provenance"] as JsonObject;
            if (updatedProvenance is null)
            {
                updatedProvenance = new JsonObject();
                updated["provenance"] = updatedProvenance;
            }
            var approved = decision == "approve";
            updatedProvenance["reviewStatus"] = approved ? "approved" : "rejected";
            updatedProvenance["reviewedByUserId"] = reviewerId;
            updatedProvenance["reviewedAt"] = DateTimeOffset.UtcNow.ToString("O");
            updatedProvenance["reviewNotes"] = normalizedNotes;
            updated["status"] = approved ? "published" : "draft";
            updated["visibility"] = approved ? "public" : "private";
            updated["contentVersion"] = version + 1;
            updated["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            if (!IsWithinDocumentLimit(updated)) return Fail("document_too_large");

            var catalogPath = Path.Combine(ContentRoot, "catalog", "courses-index.json");
            var catalogGate = Locks.GetOrAdd(catalogPath, _ => new SemaphoreSlim(1, 1));
            await catalogGate.WaitAsync(cancellationToken);
            try
            {
                var catalog = await ReadObjectAsync(catalogPath, cancellationToken);
                if (catalog?["courses"] is not JsonArray courses)
                    return Fail("catalog_invalid");
                var entry = courses.OfType<JsonObject>().FirstOrDefault(item =>
                    ReadString(item["academyId"]) == academyId
                    && ReadString(item["id"]) == courseId);
                if (entry is null) return Fail("catalog_course_missing");

                await WriteAtomicallyAsync(coursePath, updated, cancellationToken);
                try
                {
                    entry["status"] = updated["status"]?.DeepClone();
                    entry["visibility"] = updated["visibility"]?.DeepClone();
                    entry["reviewStatus"] = updatedProvenance["reviewStatus"]?.DeepClone();
                    entry["reviewNotes"] = updatedProvenance["reviewNotes"]?.DeepClone();
                    entry["reviewedAt"] = updatedProvenance["reviewedAt"]?.DeepClone();
                    catalog["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                    await WriteAtomicallyAsync(catalogPath, catalog, cancellationToken);
                }
                catch
                {
                    await WriteAtomicallyAsync(coursePath, original, CancellationToken.None);
                    throw;
                }
                return new ContentWriteResult(true, null, updated);
            }
            finally
            {
                catalogGate.Release();
            }
        }
        catch (JsonException)
        {
            return Fail("catalog_invalid_json");
        }
        finally
        {
            courseGate.Release();
        }
    }

    public Task<ContentWriteResult> UpdateLevelAsync(
        string academyId, string courseId, string levelId, JsonObject replacement,
        int expectedVersion, CancellationToken cancellationToken)
    {
        if (replacement is null) return Task.FromResult(Fail("invalid_document"));
        if (expectedVersion < 1) return Task.FromResult(Fail("invalid_expected_version"));
        if (ReadString(replacement["documentType"]) != "level"
            || ReadString(replacement["id"]) != levelId
            || ReadString(replacement["courseId"]) != courseId)
            return Task.FromResult(Fail("document_identity_mismatch"));

        return MutateLevelAsync(
            LevelPath(academyId, courseId, levelId), academyId, courseId, levelId,
            expectedVersion, root =>
            {
                var updated = (JsonObject)replacement.DeepClone();
                PreserveEditorialMetadata(updated, root);
                root.Clear();
                foreach (var property in updated)
                    root[property.Key] = property.Value?.DeepClone();
                return null;
            }, cancellationToken);
    }

    public async Task<ContentWriteResult> AttachCourseMediaAssetAsync(
        string academyId, string courseId, Guid assetId, string kind,
        int expectedVersion, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || assetId == Guid.Empty || expectedVersion < 1)
            return Fail("invalid_media_target");
        if (kind is not ("video" or "pdf")) return Fail("invalid_media_kind");
        var path = CoursePath(academyId, courseId);
        var current = await ReadObjectAsync(path, cancellationToken);
        if (current is null) return Fail("course_not_found");
        if (ReadInt(current["contentVersion"], 1) != expectedVersion)
            return Fail("version_conflict");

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
        if (collection.OfType<JsonObject>().Any(item => ReadString(item["assetId"]) == assetIdText))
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
            path, "course", courseId, "contentVersion", current, expectedVersion, cancellationToken);
    }

    public Task<ContentWriteResult> AttachMediaAssetAsync(
        string academyId, string courseId, string levelId, string? unitId, string? lessonId,
        Guid assetId, string kind, int expectedVersion, CancellationToken cancellationToken) =>
        MutateLevelAsync(LevelPath(academyId, courseId, levelId), academyId, courseId, levelId, expectedVersion, root =>
        {
            if (kind is not ("video" or "pdf")
                || (unitId is not null && !Safe(unitId))
                || (lessonId is not null && !Safe(lessonId))
                || (unitId is not null && lessonId is not null)
                || assetId == Guid.Empty
                || expectedVersion < 1)
                return "invalid_media_target";
            JsonObject target = root;
            var placement = "level_resource";
            if (lessonId is not null)
            {
                var lesson = (root["units"] as JsonArray)?.OfType<JsonObject>()
                    .SelectMany(unit => (unit["lessons"] as JsonArray)?.OfType<JsonObject>()
                        ?? Enumerable.Empty<JsonObject>())
                    .FirstOrDefault(item => ReadString(item["id"]) == lessonId);
                if (lesson is null) return "lesson_not_found";
                target = lesson;
                placement = "lesson_resource";
            }
            else if (unitId is not null)
            {
                var unit = (root["units"] as JsonArray)?.OfType<JsonObject>()
                    .FirstOrDefault(item => ReadString(item["id"]) == unitId);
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
                ReadString(item["assetId"]) == assetIdText))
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

    public Task<ContentWriteResult> AddLiveSessionAsync(
        string academyId, string courseId, string levelId, JsonObject session,
        int expectedVersion, CancellationToken cancellationToken)
    {
        var sessionId = ReadString(session["id"]) ?? "";
        var meetingUrl = ReadString(session["meetingUrl"]) ?? "";
        var startsAtText = ReadString(session["startsAt"]) ?? "";
        var endsAtText = ReadString(session["endsAt"]) ?? "";
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId) || !Safe(sessionId))
            return Task.FromResult(Fail("invalid_identifier"));
        if (ReadString(session["provider"]) != "google_meet")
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
            || (string.IsNullOrWhiteSpace(ReadString(title["ar"]))
                && string.IsNullOrWhiteSpace(ReadString(title["en"]))))
            return Task.FromResult(Fail("live_session_title_required"));

        return MutateLevelAsync(LevelPath(academyId, courseId, levelId), academyId, courseId, levelId, expectedVersion, root =>
        {
            if (root["liveSessions"] is not JsonArray sessions)
            {
                sessions = new JsonArray();
                root["liveSessions"] = sessions;
            }
            if (sessions.OfType<JsonObject>().Any(item => ReadString(item["id"]) == sessionId))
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
        if (request is null || request.Lesson is null)
            return Fail("invalid_lesson_request");
        var lessonId = ReadString(request.Lesson["id"]);
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId)
            || !Safe(request.UnitId ?? "") || !Safe(lessonId ?? ""))
            return Fail("invalid_identifier");
        if (request.ExpectedVersion < 1) return Fail("invalid_expected_version");
        if (request.Placement is not ("end" or "before" or "after"))
            return Fail("invalid_placement");
        if (request.Placement is "before" or "after"
            && !Safe(request.AnchorLessonId ?? ""))
            return Fail("anchor_required");

        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, request.ExpectedVersion, root =>
        {
            if (root["units"] is not JsonArray units) return "units_missing";
            var unit = units.OfType<JsonObject>().FirstOrDefault(x => ReadString(x["id"]) == request.UnitId);
            if (unit is null) return "unit_not_found";
            if (unit["lessons"] is not JsonArray lessons) return "lessons_missing";

            var newId = lessonId!;
            if (units.OfType<JsonObject>().Any(x =>
                x["lessons"] is JsonArray list
                && list.OfType<JsonObject>().Any(item => ReadString(item["id"]) == newId)))
                return "lesson_id_exists";

            var insertAt = lessons.Count;
            if (request.Placement is "before" or "after")
            {
                if (string.IsNullOrWhiteSpace(request.AnchorLessonId)) return "anchor_required";
                var anchorIndex = lessons.ToList().FindIndex(item =>
                    item is JsonObject obj && ReadString(obj["id"]) == request.AnchorLessonId);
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
        if (replacement is null) return Fail("invalid_document");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        if (!Safe(lessonId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (ReadString(replacement["id"]) != lessonId) return "lesson_id_mismatch";
            if (root["units"] is not JsonArray units) return "units_missing";
            foreach (var unit in units.OfType<JsonObject>())
            {
                if (unit["lessons"] is not JsonArray lessons) continue;
                var index = lessons.ToList().FindIndex(item =>
                    item is JsonObject lesson && ReadString(lesson["id"]) == lessonId);
                if (index < 0) continue;
                var old = (JsonObject)lessons[index]!;
                var lessonVersion = ReadInt(old["contentVersion"], 1);
                if (lessonVersion < 1) return "invalid_lesson_version";
                if (lessonVersion == int.MaxValue) return "version_exhausted";
                var updated = (JsonObject)replacement.DeepClone();
                PreserveEditorialMetadata(updated, old);
                updated["order"] = old["order"]?.DeepClone();
                updated["contentVersion"] = lessonVersion + 1;
                lessons[index] = updated;
                return null;
            }
            return "lesson_not_found";
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> ReviewLevelContentAsync(
        string academyId, string courseId, string levelId, string documentType, string documentId,
        string decision, string reviewerId, string? notes, int expectedVersion,
        CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId) || !Safe(documentId)
            || !Guid.TryParse(reviewerId, out _))
            return Fail("invalid_identifier");
        if (documentType is not ("level" or "lesson" or "assessment"))
            return Fail("invalid_review_document_type");
        if (documentType == "level" && documentId != levelId)
            return Fail("document_identity_mismatch");
        if (decision is not ("approve" or "reject"))
            return Fail("invalid_review_decision");
        var normalizedNotes = notes?.Trim();
        if (decision == "reject" && string.IsNullOrWhiteSpace(normalizedNotes))
            return Fail("review_rejection_reason_required");
        if (normalizedNotes is { Length: > 2000 }) return Fail("review_notes_too_long");

        // A review can already be persisted in the file-backed catalogue while
        // its PostgreSQL publication projection is waiting for a retry. Treat
        // the same decision as idempotent even when the client still has the
        // prior expectedVersion from the failed request.
        var currentJson = await ReadLevelForEditingAsync(
            academyId, courseId, levelId, cancellationToken);
        if (currentJson is not null)
        {
            try
            {
                var currentRoot = JsonNode.Parse(currentJson) as JsonObject;
                JsonObject? currentTarget = null;
                if (documentType == "level")
                {
                    currentTarget = currentRoot;
                }
                else if (documentType == "lesson")
                {
                    currentTarget = (currentRoot?["units"] as JsonArray ?? new JsonArray())
                        .OfType<JsonObject>()
                        .SelectMany(unit => (unit["lessons"] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                        .FirstOrDefault(item => ReadString(item["id"]) == documentId);
                }
                else
                {
                    currentTarget = (currentRoot?["assessments"] as JsonArray ?? new JsonArray())
                        .OfType<JsonObject>()
                        .FirstOrDefault(item => ReadString(item["id"]) == documentId);
                }

                var currentStatus = ReadString(currentTarget?["status"]);
                var currentReviewStatus = documentType == "level"
                    ? ReadString(currentTarget?["provenance"]?["reviewStatus"])
                        ?? ReadString(currentTarget?["reviewStatus"])
                    : ReadString(currentTarget?["reviewStatus"]);
                var alreadyReviewed = decision == "approve"
                    ? currentStatus == "published" && currentReviewStatus == "approved"
                    : currentStatus == "draft" && currentReviewStatus == "rejected";
                if (alreadyReviewed && currentRoot is not null)
                    return new ContentWriteResult(true, null, currentRoot);
            }
            catch (JsonException)
            {
                return Fail("document_invalid_json");
            }
        }

        return await MutateLevelAsync(
            LevelPath(academyId, courseId, levelId), academyId, courseId, levelId,
            expectedVersion, root =>
            {
                JsonObject? target = null;
                if (documentType == "level")
                {
                    target = root;
                }
                else if (documentType == "lesson")
                {
                    target = (root["units"] as JsonArray ?? new JsonArray())
                        .OfType<JsonObject>()
                        .SelectMany(unit => (unit["lessons"] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                        .FirstOrDefault(item => ReadString(item["id"]) == documentId);
                }
                else
                {
                    target = (root["assessments"] as JsonArray ?? new JsonArray())
                        .OfType<JsonObject>()
                        .FirstOrDefault(item => ReadString(item["id"]) == documentId);
                }

                if (target is null) return "review_document_not_found";
                var creatorId = ReadString(target["provenance"]?["createdByUserId"])
                    ?? ReadString(target["createdByUserId"]);
                if (Guid.TryParse(creatorId, out var creatorGuid)
                    && Guid.TryParse(reviewerId, out var reviewerGuid)
                    && creatorGuid == reviewerGuid)
                    return "creator_cannot_review_own_content";
                var status = ReadString(target["status"]);
                var reviewStatus = documentType == "level"
                    ? ReadString(target["provenance"]?["reviewStatus"]) ?? ReadString(target["reviewStatus"])
                    : ReadString(target["reviewStatus"]);
                var approved = decision == "approve";
                var alreadyAtDecision = approved
                    ? status == "published" && reviewStatus == "approved"
                    : status == "draft" && reviewStatus == "rejected";
                if (!alreadyAtDecision
                    && (status is not ("draft" or "review")
                        || reviewStatus is not ("needs_review" or "in_review" or "rejected")))
                    return "document_not_awaiting_review";

                // Idempotent approvals/rejections let an administrator safely retry
                // the PostgreSQL publication projection if its first sync failed.
                target["status"] = approved ? "published" : "draft";
                target["reviewStatus"] = approved ? "approved" : "rejected";
                target["reviewedByUserId"] = reviewerId;
                target["reviewedAt"] = DateTimeOffset.UtcNow.ToString("O");
                target["reviewNotes"] = normalizedNotes;
                if (documentType == "level")
                {
                    var provenance = target["provenance"] as JsonObject;
                    if (provenance is null)
                    {
                        provenance = new JsonObject();
                        target["provenance"] = provenance;
                    }
                    provenance["reviewStatus"] = approved ? "approved" : "rejected";
                    provenance["reviewedByUserId"] = reviewerId;
                    provenance["reviewedAt"] = target["reviewedAt"]?.DeepClone();
                    provenance["reviewNotes"] = normalizedNotes;
                }
                return null;
            }, cancellationToken);
    }

    public async Task<ContentWriteResult> AddAssessmentAsync(
        string academyId, string courseId, string levelId, JsonObject assessment,
        int expectedVersion, CancellationToken cancellationToken)
    {
        if (assessment is null) return Fail("invalid_assessment");
        var assessmentId = ReadString(assessment["id"]);
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId) || !Safe(assessmentId ?? ""))
            return Fail("invalid_identifier");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        if (ReadString(assessment["documentType"]) is { } type && type != "assessment")
            return Fail("invalid_assessment_document");
        if (assessment["questions"] is not JsonArray questions) return Fail("questions_required");
        if (questions.Count > 5000) return Fail("too_many_assessment_questions");
        var questionIds = new List<string>(questions.Count);
        foreach (var question in questions)
        {
            if (question is not JsonObject questionObject) return Fail("invalid_assessment_question");
            if (questionObject.ContainsKey("required")
                && (questionObject["required"] is not JsonValue requiredNode
                    || !requiredNode.TryGetValue<bool>(out _)))
                return Fail("invalid_assessment_question_required_flag");
            var questionId = ReadString(questionObject["id"]);
            if (!Safe(questionId ?? "")) return Fail("invalid_assessment_question_id");
            questionIds.Add(questionId!);
        }
        if (questionIds.Distinct(StringComparer.Ordinal).Count() != questionIds.Count)
            return Fail("question_ids_must_be_unique");

        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (root["assessments"] is not JsonArray assessments) return "assessments_missing";
            if (assessments.OfType<JsonObject>().Any(item => ReadString(item["id"]) == assessmentId))
                return "assessment_already_exists";
            var document = (JsonObject)assessment.DeepClone();
            document["documentType"] = "assessment";
            document["status"] = "draft";
            document["reviewStatus"] = "needs_review";
            document["version"] = 1;
            document["createdAt"] ??= DateTimeOffset.UtcNow.ToString("O");
            document["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
            assessments.Add(document);
            return null;
        }, cancellationToken);
    }

    public async Task<ContentWriteResult> UpdateAssessmentAsync(
        string academyId, string courseId, string levelId, string assessmentId,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken)
    {
        if (replacement is null) return Fail("invalid_document");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        if (!Safe(assessmentId)) return Fail("invalid_identifier");
        var path = LevelPath(academyId, courseId, levelId);
        return await MutateLevelAsync(path, academyId, courseId, levelId, expectedVersion, root =>
        {
            if (ReadString(replacement["id"]) != assessmentId) return "assessment_id_mismatch";
            if (replacement["questions"] is not JsonArray questions) return "questions_required";
            if (questions.Count > 5000) return "too_many_assessment_questions";
            var questionIds = new List<string>(questions.Count);
            foreach (var question in questions)
            {
                if (question is not JsonObject questionObject) return "invalid_assessment_question";
                if (questionObject.ContainsKey("required")
                    && (questionObject["required"] is not JsonValue requiredNode
                        || !requiredNode.TryGetValue<bool>(out _)))
                    return "invalid_assessment_question_required_flag";
                var questionId = ReadString(questionObject["id"]);
                if (!Safe(questionId ?? "")) return "invalid_assessment_question_id";
                questionIds.Add(questionId!);
            }
            if (questionIds.Distinct(StringComparer.Ordinal).Count() != questionIds.Count)
                return "question_ids_must_be_unique";
            if (root["assessments"] is not JsonArray assessments) return "assessments_missing";
            var index = assessments.ToList().FindIndex(item =>
                item is JsonObject assessment && ReadString(assessment["id"]) == assessmentId);
            if (index < 0) return "assessment_not_found";
            var old = (JsonObject)assessments[index]!;
            var assessmentVersion = ReadInt(old["version"], 1);
            if (assessmentVersion < 1) return "invalid_assessment_version";
            if (assessmentVersion == int.MaxValue) return "version_exhausted";
            var updated = (JsonObject)replacement.DeepClone();
            PreserveEditorialMetadata(updated, old);
            updated["version"] = assessmentVersion + 1;
            assessments[index] = updated;
            return null;
        }, cancellationToken);
    }

    // Moderation state and provenance are server-owned. Content replacement
    // requests may edit the learning material, but cannot publish, approve,
    // reject, or rewrite who created/reviewed an existing document.
    private static void PreserveEditorialMetadata(JsonObject updated, JsonObject original)
    {
        foreach (var field in new[] { "status", "reviewStatus" })
        {
            if (original.ContainsKey(field))
                updated[field] = original[field]?.DeepClone();
            else
                updated.Remove(field);
        }

        if (original["provenance"] is JsonObject provenance)
            updated["provenance"] = provenance.DeepClone();
        else
            updated.Remove("provenance");
    }

    private async Task<ContentWriteResult> UpdateDocumentAsync(
        string path, string documentType, string id, string versionField,
        JsonObject replacement, int expectedVersion, CancellationToken cancellationToken,
        string? courseId = null)
    {
        if (replacement is null) return Fail("invalid_document");
        if (expectedVersion < 1) return Fail("invalid_expected_version");
        if (!Safe(id) || (courseId is not null && !Safe(courseId))) return Fail("invalid_identifier");
        var gate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var current = await ReadObjectAsync(path, cancellationToken);
            if (current is null) return Fail("document_not_found");
            if (ReadString(current["documentType"]) != documentType
                || ReadString(current["id"]) != id)
                return Fail("document_identity_mismatch");
            if (courseId is not null && ReadString(current["courseId"]) != courseId)
                return Fail("course_identity_mismatch");
            var version = ReadInt(current[versionField], 1);
            if (version != expectedVersion) return Fail("version_conflict");
            if (version < 1 || version == int.MaxValue) return Fail("version_exhausted");
            if (ReadString(replacement["documentType"]) != documentType
                || ReadString(replacement["id"]) != id)
                return Fail("document_identity_mismatch");
            if (courseId is not null && ReadString(replacement["courseId"]) != courseId)
                return Fail("course_identity_mismatch");

            var updated = (JsonObject)replacement.DeepClone();
            updated[versionField] = version + 1;
            if (!IsWithinDocumentLimit(updated)) return Fail("document_too_large");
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
        string path, string academyId, string courseId, string levelId, int expectedVersion,
        Func<JsonObject, string?> mutation, CancellationToken cancellationToken)
    {
        if (!Safe(academyId) || !Safe(courseId) || !Safe(levelId))
            return Fail("invalid_identifier");
        if (expectedVersion < 1) return Fail("invalid_expected_version");

        var gate = Locks.GetOrAdd(path, _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(cancellationToken);
        try
        {
            var root = await ReadObjectAsync(path, cancellationToken);
            if (root is null) return Fail("level_not_found");
            if (ReadString(root["documentType"]) != "level"
                || ReadString(root["id"]) != levelId
                || ReadString(root["courseId"]) != courseId)
                return Fail("document_identity_mismatch");

            var coursePath = CoursePath(academyId, courseId);
            var courseGate = Locks.GetOrAdd(coursePath, _ => new SemaphoreSlim(1, 1));
            await courseGate.WaitAsync(cancellationToken);
            try
            {
                var course = await ReadObjectAsync(coursePath, cancellationToken);
                if (course is null) return Fail("course_not_found");
                if (course["levelRefs"] is not JsonArray references)
                    return Fail("course_levels_missing");
                var courseVersion = ReadInt(course["contentVersion"], 1);
                if (courseVersion < 1) return Fail("invalid_document_version");
                if (courseVersion == int.MaxValue) return Fail("version_exhausted");

                var reference = references.OfType<JsonObject>()
                    .FirstOrDefault(item => ReadString(item["id"]) == levelId);
                if (reference is null) return Fail("course_level_reference_missing");

                var version = ReadInt(root["version"], 1);
                if (version != expectedVersion) return Fail("version_conflict");
                if (version < 1 || version == int.MaxValue) return Fail("version_exhausted");

                var originalLevel = (JsonObject)root.DeepClone();
                var error = mutation(root);
                if (error is not null) return Fail(error);
                if (!IsWithinDocumentLimit(root)) return Fail("document_too_large");

                root["version"] = version + 1;
                root["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");
                reference["version"] = version + 1;
                reference["status"] = root["status"]?.DeepClone();
                reference["reviewStatus"] = root["provenance"]?["reviewStatus"]?.DeepClone();
                reference["title"] = root["title"]?.DeepClone();
                course["contentVersion"] = courseVersion + 1;
                course["updatedAt"] = DateTimeOffset.UtcNow.ToString("O");

                await WriteAtomicallyAsync(path, root, cancellationToken);
                try
                {
                    await WriteAtomicallyAsync(coursePath, course, cancellationToken);
                }
                catch
                {
                    // Keep the level document and its course reference in sync
                    // if the second write fails after the level was persisted.
                    try
                    {
                        await WriteAtomicallyAsync(path, originalLevel, CancellationToken.None);
                    }
                    catch
                    {
                        // Best-effort rollback; preserve the original persistence error.
                    }
                    throw;
                }
                return new ContentWriteResult(true, null, root);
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
            gate.Release();
        }
    }

    private const long MaxAuthoringDocumentBytes = 32L * 1024 * 1024;

    private static bool IsWithinDocumentLimit(JsonObject document) =>
        System.Text.Encoding.UTF8.GetByteCount(document.ToJsonString()) <= MaxAuthoringDocumentBytes;

    private async Task<string?> ReadTextBoundedAsync(string path, CancellationToken cancellationToken)
    {
        if (!File.Exists(path)) return null;
        await using var stream = new FileStream(
            path, FileMode.Open, FileAccess.Read, FileShare.Read,
            bufferSize: 64 * 1024,
            options: FileOptions.Asynchronous | FileOptions.SequentialScan);
        if (stream.Length > MaxAuthoringDocumentBytes) return null;
        using var reader = new StreamReader(stream);
        return await reader.ReadToEndAsync(cancellationToken);
    }

    private async Task<JsonObject?> ReadObjectAsync(string path, CancellationToken cancellationToken)
    {
        if (!IsSafeContentPath(path)) return null;
        var json = await ReadTextBoundedAsync(path, cancellationToken);
        return json is null ? null : JsonNode.Parse(json) as JsonObject;
    }

    private async Task WriteAtomicallyAsync(
        string path, JsonObject document, CancellationToken cancellationToken)
    {
        if (!IsSafeContentPath(path))
            throw new InvalidOperationException("Content storage cannot traverse symbolic links or reparse points.");

        var directory = Path.GetDirectoryName(path)!;
        Directory.CreateDirectory(directory);
        if (!IsSafeContentPath(path))
            throw new InvalidOperationException("Content storage cannot traverse symbolic links or reparse points.");

        var temporary = Path.Combine(directory, $".{Path.GetFileName(path)}.{Guid.NewGuid():N}.tmp");
        try
        {
            // Validate the staging path independently: validating only the destination
            // does not detect a pre-existing link at the temporary filename.
            if (!IsSafeContentPath(temporary))
                throw new InvalidOperationException("Content storage cannot traverse symbolic links or reparse points.");

            await File.WriteAllTextAsync(
                temporary,
                document.ToJsonString(new JsonSerializerOptions { WriteIndented = true }),
                cancellationToken);

            // Re-check both paths immediately before the atomic replacement.
            if (!IsSafeContentPath(temporary) || !IsSafeContentPath(path))
                throw new InvalidOperationException("Content storage cannot traverse symbolic links or reparse points.");
            File.Move(temporary, path, overwrite: true);
        }
        finally
        {
            if (File.Exists(temporary) && IsSafeContentPath(temporary)) File.Delete(temporary);
        }
    }

    private bool IsSafeContentPath(string path)
    {
        var root = Path.GetFullPath(ContentRoot);
        var fullPath = Path.GetFullPath(path);
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        var rootPrefix = Path.EndsInDirectorySeparator(root)
            ? root
            : root + Path.DirectorySeparatorChar;
        if (!fullPath.StartsWith(rootPrefix, comparison)
            && !fullPath.Equals(root, comparison))
            return false;

        // Inspect every existing ancestor, not only ContentRoot itself. A trusted-looking
        // content root can still be reached through a symlinked parent directory.
        var filesystemRoot = Path.GetPathRoot(root);
        if (string.IsNullOrEmpty(filesystemRoot))
            return false;
        var current = filesystemRoot;
        var rootRelative = Path.GetRelativePath(filesystemRoot, root);
        foreach (var segment in rootRelative.Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            if (HasReparsePointOrCannotInspect(current))
                return false;
        }

        var relative = Path.GetRelativePath(root, fullPath);
        foreach (var segment in relative.Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            if (HasReparsePointOrCannotInspect(current))
                return false;
        }

        return true;
    }

    private static bool HasReparsePointOrCannotInspect(string path)
    {
        try
        {
            return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0;
        }
        catch (FileNotFoundException)
        {
            return false;
        }
        catch (DirectoryNotFoundException)
        {
            return false;
        }
        catch (IOException)
        {
            // Fail closed if filesystem metadata cannot be inspected.
            return true;
        }
        catch (UnauthorizedAccessException)
        {
            return true;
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

    private static int ReadInt(JsonNode? value, int missingValue)
    {
        if (value is null) return missingValue;
        try
        {
            return value.GetValue<int>();
        }
        catch (Exception exception) when (exception is InvalidOperationException or JsonException or FormatException or OverflowException)
        {
            return int.MinValue;
        }
    }

    private static string? ReadString(JsonNode? value)
    {
        try
        {
            return value?.GetValue<string>();
        }
        catch (InvalidOperationException)
        {
            return null;
        }
        catch (System.Text.Json.JsonException)
        {
            return null;
        }
    }

    private static bool Safe(string value) => SafeId.IsMatch(value);
    private static ContentWriteResult Fail(string error) => new(false, error, null);
}

public sealed record AddLessonRequest(
    string UnitId,
    string Placement,
    string? AnchorLessonId,
    JsonObject Lesson,
    int ExpectedVersion);
