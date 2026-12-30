using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

public sealed record ContentDocumentMigrationPreviewItem(
    string DocumentType,
    string DocumentKey,
    string CourseId,
    int? FileVersion,
    int? DatabaseVersion,
    string Status,
    string? FileSha256,
    string? DatabaseSha256,
    string? FileStatus,
    string? DatabaseStatus,
    string? FileVisibility,
    string? DatabaseVisibility,
    string? FilePath,
    string? Detail);

public sealed record ContentDocumentMigrationPreviewReport(
    string AcademyId,
    DateTimeOffset GeneratedAt,
    int FilesScanned,
    int DatabaseDocumentsScanned,
    int ItemCount,
    int ReturnedItemCount,
    bool Truncated,
    IReadOnlyDictionary<string, int> Counts,
    IReadOnlyList<ContentDocumentMigrationPreviewItem> Items);

public sealed record ContentDocumentBackfillRequest(bool Apply);

public sealed record ContentDocumentBackfillCourseResult(
    string CourseId,
    string Status,
    int CandidateDocuments,
    int InsertedDocuments,
    int AlreadyPresentDocuments,
    string Detail);

public sealed record ContentDocumentBackfillReport(
    string AcademyId,
    bool Applied,
    DateTimeOffset GeneratedAt,
    int CoursesScanned,
    int InsertedCourses,
    int InsertedLevels,
    int AlreadyPresentDocuments,
    int SkippedCourses,
    IReadOnlyList<ContentDocumentBackfillCourseResult> Courses);

/// <summary>
/// Read-only inventory for the staged JSON-to-PostgreSQL content migration.
/// This service never inserts, updates, or deletes content.
/// </summary>
public sealed class ContentDocumentMigrationPreviewStore : IAsyncDisposable
{
    private const long MaxDocumentBytes = 32L * 1024 * 1024;
    private const long MaxBackfillSnapshotBytes = 128L * 1024 * 1024;
    private const int MaxBackfillDocuments = 1000;
    private const int MaxReturnedItems = 1000;
    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private readonly NpgsqlDataSource? _dataSource;
    private readonly string _contentRoot;

    public ContentDocumentMigrationPreviewStore(
        IConfiguration configuration,
        IWebHostEnvironment environment)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);

        var configuredRoot = configuration["Content:Root"];
        if (!string.IsNullOrWhiteSpace(configuredRoot))
        {
            _contentRoot = Path.GetFullPath(configuredRoot);
        }
        else
        {
            var candidates = new[]
            {
                Path.Combine(environment.ContentRootPath, "content"),
                Path.GetFullPath(Path.Combine(environment.ContentRootPath, "..", "..", "content")),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "content"))
            };
            _contentRoot = candidates.FirstOrDefault(Directory.Exists) ?? candidates[0];
        }
    }

    public async Task<ContentDocumentMigrationPreviewReport> PreviewAsync(
        string academyId,
        CancellationToken cancellationToken)
    {
        if (!SafeId.IsMatch(academyId))
            throw new InvalidOperationException("invalid_academy_id");
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");

        var fileDocuments = await ReadFileDocumentsAsync(academyId, cancellationToken);
        var databaseDocuments = await ReadDatabaseDocumentsAsync(academyId, cancellationToken);
        var items = new List<ContentDocumentMigrationPreviewItem>();

        foreach (var file in fileDocuments)
        {
            if (file.DocumentType is null || file.DocumentKey is null || file.CourseId is null
                || file.Version is null || file.Sha256 is null || file.Detail is not null)
            {
                items.Add(file.ToItem("invalid_file", null, null, null, null,
                    file.Detail ?? "تعذر قراءة هوية المستند أو التحقق منها."));
                continue;
            }

            var key = Key(file.DocumentType, file.DocumentKey);
            if (!databaseDocuments.TryGetValue(key, out var versions) || versions.Count == 0)
            {
                items.Add(file.ToItem("missing_in_database", null, null, null, null,
                    "يوجد ملف JSON ولا يوجد سجل مطابق له في PostgreSQL."));
                continue;
            }

            var latestDatabaseVersion = versions[0];
            if (latestDatabaseVersion.Version > file.Version.Value)
            {
                items.Add(file.ToItem("database_ahead", latestDatabaseVersion.Version,
                    latestDatabaseVersion.Sha256, latestDatabaseVersion.Status,
                    latestDatabaseVersion.Visibility,
                    "إصدار PostgreSQL أحدث من ملف JSON؛ يلزم فحص مصدر التعديل قبل المتابعة."));
                continue;
            }

            var exact = versions.FirstOrDefault(item => item.Version == file.Version.Value);
            if (exact is null)
            {
                var status = "missing_database_version";
                items.Add(file.ToItem(status, latestDatabaseVersion.Version, latestDatabaseVersion.Sha256,
                    latestDatabaseVersion.Status, latestDatabaseVersion.Visibility,
                    "إصدار الملف غير موجود في PostgreSQL؛ لا تتم إضافته تلقائياً قبل مراجعة تاريخ المستند."));
                continue;
            }

            var identical = string.Equals(file.Sha256, exact.Sha256, StringComparison.OrdinalIgnoreCase)
                && string.Equals(file.Status, exact.Status, StringComparison.Ordinal)
                && string.Equals(file.Visibility, exact.Visibility, StringComparison.Ordinal)
                && string.Equals(file.CourseId, exact.CourseId, StringComparison.Ordinal);
            items.Add(file.ToItem(
                identical ? "identical" : "conflict",
                exact.Version,
                exact.Sha256,
                exact.Status,
                exact.Visibility,
                identical
                    ? "الجسم والإصدار وحالة النشر متطابقة."
                    : "تختلف بصمة الجسم أو حالة المستند أو مستوى الظهور بين الملف وقاعدة البيانات."));
        }

        var fileKeys = fileDocuments
            .Where(item => item.DocumentType is not null && item.DocumentKey is not null)
            .Select(item => Key(item.DocumentType!, item.DocumentKey!))
            .ToHashSet(StringComparer.Ordinal);
        foreach (var pair in databaseDocuments)
        {
            if (fileKeys.Contains(pair.Key) || pair.Value.Count == 0) continue;
            var latest = pair.Value[0];
            items.Add(new ContentDocumentMigrationPreviewItem(
                latest.DocumentType,
                latest.DocumentKey,
                latest.CourseId,
                null,
                latest.Version,
                "database_only",
                null,
                latest.Sha256,
                null,
                latest.Status,
                null,
                latest.Visibility,
                null,
                "يوجد مستند في PostgreSQL ولا يوجد له ملف JSON مقابل ضمن مجلد الأكاديمية."));
        }

        var counts = items
            .GroupBy(item => item.Status, StringComparer.Ordinal)
            .ToDictionary(group => group.Key, group => group.Count(), StringComparer.Ordinal);
        var returnedItems = items.Take(MaxReturnedItems).ToArray();

        return new ContentDocumentMigrationPreviewReport(
            academyId,
            DateTimeOffset.UtcNow,
            fileDocuments.Count,
            databaseDocuments.Values.Sum(versions => versions.Count),
            items.Count,
            returnedItems.Length,
            items.Count > returnedItems.Length,
            counts,
            returnedItems);
    }

    private async Task<List<FileDocument>> ReadFileDocumentsAsync(
        string academyId,
        CancellationToken cancellationToken,
        bool includeBodies = false)
    {
        var results = new List<FileDocument>();
        long totalBytes = 0;

        void AddFile(FileDocument file)
        {
            results.Add(file);
            if (!includeBodies) return;
            totalBytes += file.SizeBytes;
            if (results.Count > MaxBackfillDocuments || totalBytes > MaxBackfillSnapshotBytes)
                throw new InvalidOperationException("backfill_limit_exceeded");
        }
        var academyRoot = Path.Combine(_contentRoot, "academies", academyId);
        var coursesRoot = Path.Combine(academyRoot, "courses");
        EnsureSafePath(academyRoot);
        EnsureSafePath(coursesRoot);
        if (!Directory.Exists(coursesRoot)) return results;

        try
        {
            foreach (var courseDirectory in Directory.EnumerateDirectories(
                coursesRoot, "*", SearchOption.TopDirectoryOnly))
            {
                cancellationToken.ThrowIfCancellationRequested();
                EnsureSafePath(courseDirectory);
                var courseId = Path.GetFileName(courseDirectory) ?? string.Empty;
                if (!SafeId.IsMatch(courseId)) continue;

                var coursePath = Path.Combine(courseDirectory, "course.json");
                EnsureSafePath(coursePath);
                if (File.Exists(coursePath))
                    AddFile(await ReadFileDocumentAsync(
                        coursePath, "course", courseId, courseId, cancellationToken, includeBodies));

                var levelsRoot = Path.Combine(courseDirectory, "levels");
                EnsureSafePath(levelsRoot);
                if (!Directory.Exists(levelsRoot)) continue;

                foreach (var levelPath in Directory.EnumerateFiles(
                    levelsRoot, "*.json", SearchOption.TopDirectoryOnly))
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    EnsureSafePath(levelPath);
                    var levelId = Path.GetFileNameWithoutExtension(levelPath) ?? string.Empty;
                    if (!SafeId.IsMatch(levelId)) continue;
                    AddFile(await ReadFileDocumentAsync(
                        levelPath, "level", levelId, courseId, cancellationToken, includeBodies));
                }
            }
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            throw new InvalidOperationException("content_files_unavailable", exception);
        }

        return results;
    }

    private async Task<FileDocument> ReadFileDocumentAsync(
        string path,
        string expectedType,
        string expectedId,
        string courseId,
        CancellationToken cancellationToken,
        bool includeBody)
    {
        var relativePath = Path.GetRelativePath(_contentRoot, path)
            .Replace(Path.DirectorySeparatorChar, '/');
        try
        {
            await using var stream = new FileStream(
                path, FileMode.Open, FileAccess.Read, FileShare.Read,
                64 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan);
            if (stream.Length > MaxDocumentBytes)
                return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                    "تجاوز ملف JSON الحد الأقصى المسموح به وهو 32 ميغابايت.");

            using var reader = new StreamReader(stream);
            var json = await reader.ReadToEndAsync(cancellationToken);
            var document = JsonNode.Parse(json) as JsonObject;
            if (document is null)
                return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                    "جذر ملف JSON ليس كائناً.");

            var actualType = ReadString(document["documentType"]);
            var actualId = ReadString(document["id"]);
            var actualCourseId = expectedType == "course"
                ? courseId
                : ReadString(document["courseId"]);
            if (actualType != expectedType || actualId != expectedId || actualCourseId != courseId)
                return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                    "هوية documentType أو id أو courseId لا تطابق مسار الملف.");

            var version = ReadPositiveInt(document["contentVersion"], fallback: 1);
            if (version is null)
                return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                    "قيمة contentVersion غير صالحة.");

            var status = ReadString(document["status"]) ?? "draft";
            var visibility = ReadString(document["visibility"]) ?? "private";
            if (status is not ("draft" or "review" or "approved" or "published" or "archived")
                || visibility is not ("private" or "unlisted" or "public"))
                return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                    "حالة المستند أو مستوى الظهور غير مدعومين في مخطط PostgreSQL.");

            var sha256 = HashJsonObject(document);
            return new FileDocument(
                expectedType, expectedId, courseId, version.Value, sha256,
                status, visibility, relativePath, null,
                includeBody ? (JsonObject)document.DeepClone() : null, stream.Length);
        }
        catch (JsonException)
        {
            return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                "ملف JSON غير صالح أو لا يمكن تحليله.");
        }
        catch (IOException exception)
        {
            return FileDocument.Invalid(expectedType, expectedId, courseId, relativePath,
                "تعذر قراءة الملف: " + exception.GetType().Name);
        }
    }

    public async Task<ContentDocumentBackfillReport> BackfillMissingAsync(
        string academyId,
        Guid actorId,
        bool apply,
        CancellationToken cancellationToken)
    {
        if (!SafeId.IsMatch(academyId))
            throw new InvalidOperationException("invalid_academy_id");
        if (actorId == Guid.Empty)
            throw new InvalidOperationException("invalid_backfill_actor");
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        // ReadCommitted obtains a fresh snapshot after the advisory lock has been
        // acquired, so a queued retry sees the previous migration's committed rows.
        await using var transaction = await connection.BeginTransactionAsync(
            System.Data.IsolationLevel.ReadCommitted, cancellationToken);

        try
        {
            // Serialize all migration attempts for one academy. The transaction
            // lock disappears automatically on commit, rollback, or connection loss.
            await using (var lockCommand = new NpgsqlCommand("""
                SELECT pg_advisory_xact_lock(hashtextextended(@lock_scope, 0));
                """, connection, transaction))
            {
                lockCommand.Parameters.AddWithValue("lock_scope", "academiyat-content-backfill:" + academyId);
                await lockCommand.ExecuteNonQueryAsync(cancellationToken);
            }

            var fileDocuments = await ReadFileDocumentsAsync(academyId, cancellationToken, includeBodies: true);
            var initialFileFingerprint = FileSetFingerprint(fileDocuments);
            var databaseDocuments = await ReadDatabaseDocumentsAsync(
                connection, transaction, academyId, cancellationToken);
            var courseResults = new List<ContentDocumentBackfillCourseResult>();
            var insertedCourses = 0;
            var insertedLevels = 0;
            var alreadyPresent = 0;
            var skippedCourses = 0;

            foreach (var group in fileDocuments
                .GroupBy(item => item.CourseId ?? "__invalid_course__", StringComparer.Ordinal)
                .OrderBy(item => item.Key, StringComparer.Ordinal))
            {
                cancellationToken.ThrowIfCancellationRequested();
                var courseId = group.Key;
                var files = group.ToArray();
                if (!SafeId.IsMatch(courseId))
                {
                    courseResults.Add(new ContentDocumentBackfillCourseResult(
                        courseId, "skipped_invalid", 0, 0, 0,
                        "معرّف الدورة في مسارات الملفات غير صالح."));
                    skippedCourses++;
                    continue;
                }

                if (files.Any(file => file.Detail is not null || file.Body is null
                    || file.DocumentType is null || file.DocumentKey is null
                    || file.Version is null || file.Sha256 is null
                    || file.Status is null || file.Visibility is null))
                {
                    courseResults.Add(new ContentDocumentBackfillCourseResult(
                        courseId, "skipped_invalid", 0, 0, 0,
                        "يوجد ملف غير صالح أو ناقص الهوية في الدورة؛ لم يُرحّل أي مستند منها."));
                    skippedCourses++;
                    continue;
                }

                var courseFiles = files.Where(file =>
                    file.DocumentType == "course" && file.DocumentKey == courseId).ToArray();
                if (courseFiles.Length != 1)
                {
                    courseResults.Add(new ContentDocumentBackfillCourseResult(
                        courseId, "skipped_missing_course", 0, 0, 0,
                        "يجب وجود ملف دورة واحد مطابق قبل ترحيل مستوياتها."));
                    skippedCourses++;
                    continue;
                }

                var byKey = databaseDocuments;
                var candidates = new List<FileDocument>();
                var identicalCount = 0;
                string? conflictDetail = null;
                foreach (var file in files)
                {
                    var key = Key(file.DocumentType!, file.DocumentKey!);
                    if (!byKey.TryGetValue(key, out var versions) || versions.Count == 0)
                    {
                        candidates.Add(file);
                        continue;
                    }

                    var latest = versions[0];
                    var exact = versions.FirstOrDefault(item => item.Version == file.Version!.Value);
                    if (exact is not null)
                    {
                        var matches = string.Equals(file.Sha256, exact.Sha256, StringComparison.OrdinalIgnoreCase)
                            && string.Equals(file.Status, exact.Status, StringComparison.Ordinal)
                            && string.Equals(file.Visibility, exact.Visibility, StringComparison.Ordinal)
                            && string.Equals(file.CourseId, exact.CourseId, StringComparison.Ordinal);
                        if (!matches)
                        {
                            conflictDetail = $"تعارض في المستند {file.DocumentType}/{file.DocumentKey} عند الإصدار {file.Version}.";
                            break;
                        }

                        if (file.DocumentType == "course" && exact.ParentDocumentId is not null)
                        {
                            conflictDetail = "مستند الدورة الحالي مرتبط بمستند أب غير متوقع.";
                            break;
                        }

                        if (file.DocumentType == "level")
                        {
                            var parentCourse = byKey.TryGetValue(Key("course", courseId), out var parentVersions)
                                ? parentVersions.FirstOrDefault(item => item.Version == courseFiles[0].Version)
                                : null;
                            if (parentCourse is null || exact.ParentDocumentId != parentCourse.Id)
                            {
                                conflictDetail = $"رابط الأب للمستوى {file.DocumentKey} غير مطابق لمستند الدورة الحالي.";
                                break;
                            }
                        }

                        identicalCount++;
                        continue;
                    }

                    conflictDetail = latest.Version > file.Version
                        ? $"قاعدة البيانات أحدث من الملف {file.DocumentType}/{file.DocumentKey}. لا تتم استعادة ملف أقدم."
                        : $"ملف {file.DocumentType}/{file.DocumentKey} أحدث من سجل PostgreSQL. يتطلب فجوة الإصدارات مراجعة منفصلة.";
                    break;
                }

                if (conflictDetail is not null)
                {
                    courseResults.Add(new ContentDocumentBackfillCourseResult(
                        courseId, "skipped_conflict", candidates.Count, 0, identicalCount,
                        conflictDetail + " لم تُكتب أي بيانات لهذه الدورة."));
                    skippedCourses++;
                    continue;
                }

                if (candidates.Count == 0)
                {
                    courseResults.Add(new ContentDocumentBackfillCourseResult(
                        courseId, "already_current", 0, 0, identicalCount,
                        "جميع ملفات الدورة موجودة في PostgreSQL بالإصدارات والبصمات وحالات النشر نفسها."));
                    alreadyPresent += identicalCount;
                    continue;
                }

                var courseFile = courseFiles[0];
                DatabaseDocument? persistedCourse = null;
                if (byKey.TryGetValue(Key("course", courseId), out var courseVersions))
                    persistedCourse = courseVersions.FirstOrDefault(item => item.Version == courseFile.Version);

                var newCourseId = persistedCourse?.Id ?? Guid.NewGuid();
                var insertedForCourse = 0;
                if (candidates.Any(item => item.DocumentType == "course"))
                {
                    if (apply)
                    {
                        await InsertBackfillDocumentAsync(
                            connection, transaction, newCourseId, academyId,
                            courseFile, null, actorId, cancellationToken);
                        AddDatabaseDocument(byKey, courseFile, newCourseId, null);
                    }
                    else
                    {
                        AddDatabaseDocument(byKey, courseFile, newCourseId, null);
                    }
                    insertedForCourse++;
                }

                foreach (var file in candidates.Where(item => item.DocumentType == "level")
                    .OrderBy(item => item.DocumentKey, StringComparer.Ordinal))
                {
                    if (apply)
                    {
                        var documentId = Guid.NewGuid();
                        await InsertBackfillDocumentAsync(
                            connection, transaction, documentId, academyId,
                            file, newCourseId, actorId, cancellationToken);
                        AddDatabaseDocument(byKey, file, documentId, newCourseId);
                    }
                    insertedForCourse++;
                }

                if (candidates.Any(item => item.DocumentType == "course"))
                    insertedCourses++;
                insertedLevels += candidates.Count(item => item.DocumentType == "level");
                alreadyPresent += identicalCount;
                courseResults.Add(new ContentDocumentBackfillCourseResult(
                    courseId,
                    apply ? "inserted" : "would_insert",
                    candidates.Count,
                    apply ? insertedForCourse : 0,
                    identicalCount,
                    apply
                        ? "تم ترحيل المستندات الناقصة لهذه الدورة داخل معاملة واحدة."
                        : "المعاينة جاهزة؛ سيُضاف فقط المستندات الغائبة عند إعادة الطلب مع apply=true."));
            }

            if (apply)
            {
                // Existing file-backed editors do not yet participate in this
                // database lock. Re-scan immediately before commit and abort the
                // whole academy batch if any source document changed mid-run.
                var finalFiles = await ReadFileDocumentsAsync(academyId, cancellationToken);
                if (!string.Equals(
                    initialFileFingerprint,
                    FileSetFingerprint(finalFiles),
                    StringComparison.Ordinal))
                    throw new InvalidOperationException("file_changed_during_backfill");

                await transaction.CommitAsync(cancellationToken);
            }
            else
            {
                await transaction.RollbackAsync(cancellationToken);
            }

            var insertedCourseCount = apply ? insertedCourses : 0;
            var insertedLevelCount = apply ? insertedLevels : 0;
            return new ContentDocumentBackfillReport(
                academyId,
                apply,
                DateTimeOffset.UtcNow,
                courseResults.Count,
                insertedCourseCount,
                insertedLevelCount,
                alreadyPresent,
                skippedCourses,
                courseResults);
        }
        catch (NpgsqlException exception)
        {
            try { await transaction.RollbackAsync(CancellationToken.None); }
            catch (NpgsqlException) { /* preserve the database failure */ }
            throw new InvalidOperationException("database_unavailable", exception);
        }
        catch
        {
            try { await transaction.RollbackAsync(CancellationToken.None); }
            catch (NpgsqlException) { /* preserve the original exception */ }
            throw;
        }
    }

    private static string FileSetFingerprint(IReadOnlyCollection<FileDocument> files)
    {
        var snapshot = string.Join("\n", files
            .OrderBy(item => item.RelativePath, StringComparer.Ordinal)
            .Select(item => string.Join("|",
                item.RelativePath ?? string.Empty,
                item.DocumentType ?? string.Empty,
                item.DocumentKey ?? string.Empty,
                item.CourseId ?? string.Empty,
                item.Version?.ToString(System.Globalization.CultureInfo.InvariantCulture) ?? string.Empty,
                item.Sha256 ?? string.Empty,
                item.Status ?? string.Empty,
                item.Visibility ?? string.Empty,
                item.Detail ?? string.Empty)));
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(snapshot)));
    }

    private static async Task<Dictionary<string, List<DatabaseDocument>>> ReadDatabaseDocumentsAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        string academyId,
        CancellationToken cancellationToken)
    {
        var results = new Dictionary<string, List<DatabaseDocument>>(StringComparer.Ordinal);
        await using var command = new NpgsqlCommand("""
            SELECT id, parent_document_id, document_type, document_key, course_id, version, status, visibility,
                   body::text
            FROM public.academy_content_documents
            WHERE academy_id = @academy
              AND document_type IN ('course', 'level')
            ORDER BY document_type, document_key, version DESC;
            """, connection, transaction);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var documentType = reader.GetString(2);
            var documentKey = reader.GetString(3);
            var document = new DatabaseDocument(
                reader.GetGuid(0),
                reader.IsDBNull(1) ? null : reader.GetGuid(1),
                documentType,
                documentKey,
                reader.GetString(4),
                reader.GetInt32(5),
                reader.GetString(6),
                reader.GetString(7),
                HashJsonText(reader.GetString(8)));
            var key = Key(documentType, documentKey);
            if (!results.TryGetValue(key, out var versions))
            {
                versions = [];
                results.Add(key, versions);
            }
            versions.Add(document);
        }
        return results;
    }

    private static async Task InsertBackfillDocumentAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        Guid documentId,
        string academyId,
        FileDocument file,
        Guid? parentDocumentId,
        Guid actorId,
        CancellationToken cancellationToken)
    {
        if (file.Body is null || file.DocumentType is null || file.DocumentKey is null
            || file.CourseId is null || file.Version is null || file.Sha256 is null
            || file.Status is null || file.Visibility is null)
            throw new InvalidOperationException("invalid_backfill_document");

        var bodyJson = file.Body.ToJsonString();
        await using var command = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by, published_at)
            VALUES
                (@id, @academy, @type, @key, @course, @parent, @version,
                 @status, @visibility, @body, @sha, @actor, @actor,
                 CASE WHEN @status = 'published' THEN now() ELSE NULL END);
            """, connection, transaction);
        command.Parameters.AddWithValue("id", documentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("type", file.DocumentType);
        command.Parameters.AddWithValue("key", file.DocumentKey);
        command.Parameters.AddWithValue("course", file.CourseId);
        command.Parameters.Add("parent", NpgsqlTypes.NpgsqlDbType.Uuid).Value =
            (object?)parentDocumentId ?? DBNull.Value;
        command.Parameters.AddWithValue("version", file.Version.Value);
        command.Parameters.AddWithValue("status", file.Status);
        command.Parameters.AddWithValue("visibility", file.Visibility);
        command.Parameters.Add("body", NpgsqlTypes.NpgsqlDbType.Jsonb).Value = bodyJson;
        command.Parameters.AddWithValue("sha", file.Sha256);
        command.Parameters.AddWithValue("actor", actorId);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static void AddDatabaseDocument(
        Dictionary<string, List<DatabaseDocument>> databaseDocuments,
        FileDocument file,
        Guid documentId,
        Guid? parentDocumentId)
    {
        var key = Key(file.DocumentType!, file.DocumentKey!);
        if (!databaseDocuments.TryGetValue(key, out var versions))
        {
            versions = [];
            databaseDocuments.Add(key, versions);
        }
        versions.Insert(0, new DatabaseDocument(
            documentId,
            parentDocumentId,
            file.DocumentType!,
            file.DocumentKey!,
            file.CourseId!,
            file.Version!.Value,
            file.Status!,
            file.Visibility!,
            file.Sha256!));
    }

    private async Task<Dictionary<string, List<DatabaseDocument>>> ReadDatabaseDocumentsAsync(
        string academyId,
        CancellationToken cancellationToken)
    {
        var results = new Dictionary<string, List<DatabaseDocument>>(StringComparer.Ordinal);
        try
        {
            await using var connection = await _dataSource!.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT id, parent_document_id, document_type, document_key, course_id, version, status, visibility,
                       body::text
                FROM public.academy_content_documents
                WHERE academy_id = @academy
                  AND document_type IN ('course', 'level')
                ORDER BY document_type, document_key, version DESC;
                """, connection);
            command.Parameters.AddWithValue("academy", academyId);

            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                var documentType = reader.GetString(2);
                var documentKey = reader.GetString(3);
                var document = new DatabaseDocument(
                    reader.GetGuid(0),
                    reader.IsDBNull(1) ? null : reader.GetGuid(1),
                    documentType,
                    documentKey,
                    reader.GetString(4),
                    reader.GetInt32(5),
                    reader.GetString(6),
                    reader.GetString(7),
                    HashJsonText(reader.GetString(8)));

                var key = Key(documentType, documentKey);
                if (!results.TryGetValue(key, out var versions))
                {
                    versions = [];
                    results.Add(key, versions);
                }
                versions.Add(document);
            }
        }
        catch (NpgsqlException exception)
        {
            throw new InvalidOperationException("database_unavailable", exception);
        }

        return results;
    }

    private static string Key(string documentType, string documentKey) =>
        documentType + ":" + documentKey;

    private static string HashJsonObject(JsonObject document)
    {
        // PostgreSQL JSONB normalizes object-key ordering. Canonicalize both
        // copies before hashing so semantically identical documents do not
        // appear as conflicts simply because JSON property order differs.
        var canonical = Canonicalize(document) as JsonObject
            ?? throw new InvalidDataException("content_document_body_is_invalid");
        var bytes = Encoding.UTF8.GetBytes(canonical.ToJsonString());
        return Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
    }

    private static string HashJsonText(string json)
    {
        var document = JsonNode.Parse(json) as JsonObject
            ?? throw new InvalidDataException("database_content_document_body_is_invalid");
        return HashJsonObject(document);
    }

    private static JsonNode? Canonicalize(JsonNode? node)
    {
        if (node is JsonObject sourceObject)
        {
            var result = new JsonObject();
            foreach (var property in sourceObject.OrderBy(item => item.Key, StringComparer.Ordinal))
                result[property.Key] = Canonicalize(property.Value);
            return result;
        }

        if (node is JsonArray sourceArray)
        {
            var result = new JsonArray();
            foreach (var item in sourceArray)
                result.Add(Canonicalize(item));
            return result;
        }

        return node?.DeepClone();
    }

    private static string? ReadString(JsonNode? value)
    {
        try { return value?.GetValue<string>(); }
        catch (InvalidOperationException) { return null; }
        catch (JsonException) { return null; }
    }

    private static int? ReadPositiveInt(JsonNode? value, int fallback)
    {
        if (value is null) return fallback;
        try
        {
            var number = value.GetValue<int>();
            return number > 0 ? number : null;
        }
        catch (Exception exception) when (
            exception is InvalidOperationException or JsonException or FormatException or OverflowException)
        {
            return null;
        }
    }

    private void EnsureSafePath(string path)
    {
        var root = Path.GetFullPath(_contentRoot);
        var fullPath = Path.GetFullPath(path);
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        var rootPrefix = Path.EndsInDirectorySeparator(root)
            ? root
            : root + Path.DirectorySeparatorChar;
        if (!fullPath.StartsWith(rootPrefix, comparison) && !fullPath.Equals(root, comparison))
            throw new InvalidOperationException("unsafe_content_path");

        var filesystemRoot = Path.GetPathRoot(root);
        if (string.IsNullOrEmpty(filesystemRoot))
            throw new InvalidOperationException("unsafe_content_path");
        var current = filesystemRoot;
        var rootRelative = Path.GetRelativePath(filesystemRoot, root);
        foreach (var segment in rootRelative.Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            if (HasReparsePointOrCannotInspect(current))
                throw new InvalidOperationException("unsafe_content_path");
        }

        var relative = Path.GetRelativePath(root, fullPath);
        foreach (var segment in relative.Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            if (HasReparsePointOrCannotInspect(current))
                throw new InvalidOperationException("unsafe_content_path");
        }
    }

    private static bool HasReparsePointOrCannotInspect(string path)
    {
        try { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
        catch (FileNotFoundException) { return false; }
        catch (DirectoryNotFoundException) { return false; }
        catch (IOException) { return true; }
        catch (UnauthorizedAccessException) { return true; }
    }

    public ValueTask DisposeAsync() =>
        _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;

    private sealed record DatabaseDocument(
        Guid Id,
        Guid? ParentDocumentId,
        string DocumentType,
        string DocumentKey,
        string CourseId,
        int Version,
        string Status,
        string Visibility,
        string Sha256);

    private sealed record FileDocument(
        string? DocumentType,
        string? DocumentKey,
        string? CourseId,
        int? Version,
        string? Sha256,
        string? Status,
        string? Visibility,
        string? RelativePath,
        string? Detail,
        JsonObject? Body,
        long SizeBytes)
    {
        public static FileDocument Invalid(
            string type, string key, string course, string path, string detail) =>
            new(type, key, course, null, null, null, null, path, detail, null, 0);

        public ContentDocumentMigrationPreviewItem ToItem(
            string status,
            int? databaseVersion,
            string? databaseSha256,
            string? databaseStatus,
            string? databaseVisibility,
            string? detail) =>
            new(
                DocumentType ?? "unknown",
                DocumentKey ?? "unknown",
                CourseId ?? "unknown",
                Version,
                databaseVersion,
                status,
                Sha256,
                databaseSha256,
                Status,
                databaseStatus,
                Visibility,
                databaseVisibility,
                RelativePath,
                detail);
    }
}
