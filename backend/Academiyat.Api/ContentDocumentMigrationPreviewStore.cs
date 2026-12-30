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
        CancellationToken cancellationToken)
    {
        var results = new List<FileDocument>();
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
                    results.Add(await ReadFileDocumentAsync(
                        coursePath, "course", courseId, courseId, cancellationToken));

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
                    results.Add(await ReadFileDocumentAsync(
                        levelPath, "level", levelId, courseId, cancellationToken));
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
        CancellationToken cancellationToken)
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
                status, visibility, relativePath, null, (JsonObject)document.DeepClone());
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

    private async Task<Dictionary<string, List<DatabaseDocument>>> ReadDatabaseDocumentsAsync(
        string academyId,
        CancellationToken cancellationToken)
    {
        var results = new Dictionary<string, List<DatabaseDocument>>(StringComparer.Ordinal);
        try
        {
            await using var connection = await _dataSource!.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT id, document_type, document_key, course_id, version, status, visibility,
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
                var documentType = reader.GetString(0);
                var documentKey = reader.GetString(1);
                var document = new DatabaseDocument(
                    reader.GetGuid(0),
                    documentType,
                    documentKey,
                    reader.GetString(3),
                    reader.GetInt32(4),
                    reader.GetString(5),
                    reader.GetString(6),
                    HashJsonText(reader.GetString(7)));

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
        JsonObject? Body)
    {
        public static FileDocument Invalid(
            string type, string key, string course, string path, string detail) =>
            new(type, key, course, null, null, null, null, path, detail, null);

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
