using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Academiyat.Api;

public sealed record CurriculumPackagePreview(
    bool IsValid,
    string? PackageId,
    string? CourseId,
    string? CourseTitle,
    int LevelCount,
    int UnitCount,
    int LessonCount,
    int AssetCount,
    long UncompressedBytes,
    IReadOnlyList<string> Errors,
    IReadOnlyList<string> Warnings);

/// <summary>
/// Performs a non-mutating inspection of an Academiyat curriculum ZIP.
/// No files are extracted and no database or catalogue record is written.
/// </summary>
public sealed class CurriculumPackageInspector
{
    public const long MaximumArchiveBytes = 128L * 1024 * 1024;
    public const long MaximumExpandedBytes = 512L * 1024 * 1024;
    public const long MaximumAssetBytes = 128L * 1024 * 1024;
    public const int MaximumEntries = 2_000;
    public const int MaximumJsonBytes = 8 * 1024 * 1024;

    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private static readonly Regex CoursePathPattern = new(
        "^courses/([a-zA-Z0-9_-]{1,80})/course[.]json$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private static readonly Regex LevelPathPattern = new(
        "^courses/([a-zA-Z0-9_-]{1,80})/levels/([a-zA-Z0-9_-]{1,80})[.]json$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private static readonly HashSet<string> AssetReferenceProperties = new(StringComparer.Ordinal)
    {
        "assetId", "imageAssetId", "audioAssetId", "videoAssetId",
        "workbookAssetId", "referenceAssetId", "expectedResultAssetId", "pronunciationAssetId"
    };

    private static readonly Dictionary<string, (string Kind, HashSet<string> Extensions)> SupportedAssetTypes =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ["image/png"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".png" }),
            ["image/jpeg"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".jpg", ".jpeg" }),
            ["image/webp"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".webp" }),
            ["image/gif"] = ("image", new(StringComparer.OrdinalIgnoreCase) { ".gif" }),
            ["audio/mpeg"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".mp3" }),
            ["audio/wav"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".wav" }),
            ["audio/x-wav"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".wav" }),
            ["audio/ogg"] = ("audio", new(StringComparer.OrdinalIgnoreCase) { ".ogg" }),
            ["video/mp4"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".mp4" }),
            ["video/webm"] = ("video", new(StringComparer.OrdinalIgnoreCase) { ".webm" }),
            ["application/pdf"] = ("pdf", new(StringComparer.OrdinalIgnoreCase) { ".pdf" }),
            ["text/plain"] = ("transcript", new(StringComparer.OrdinalIgnoreCase) { ".txt", ".srt" }),
            ["text/vtt"] = ("subtitle", new(StringComparer.OrdinalIgnoreCase) { ".vtt" }),
            ["text/csv"] = ("spreadsheet", new(StringComparer.OrdinalIgnoreCase) { ".csv" }),
            ["application/vnd.openxmlformats-officedocument.wordprocessingml.document"] =
                ("document", new(StringComparer.OrdinalIgnoreCase) { ".docx" }),
            ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"] =
                ("spreadsheet", new(StringComparer.OrdinalIgnoreCase) { ".xlsx" }),
            ["application/vnd.openxmlformats-officedocument.presentationml.presentation"] =
                ("document", new(StringComparer.OrdinalIgnoreCase) { ".pptx" })
        };

    public async Task<CurriculumPackagePreview> InspectAsync(
        Stream archiveStream,
        CancellationToken cancellationToken)
    {
        var errors = new List<string>();
        var warnings = new List<string>();
        string? packageId = null;
        string? courseId = null;
        string? courseTitle = null;
        var levelCount = 0;
        var unitCount = 0;
        var lessonCount = 0;
        var assetCount = 0;
        long expandedBytes = 0;

        if (archiveStream is null || !archiveStream.CanRead)
            return Failure("archive_not_readable");

        if (archiveStream.CanSeek && archiveStream.Length > MaximumArchiveBytes)
            return Failure("archive_too_large");

        try
        {
            using var archive = new ZipArchive(archiveStream, ZipArchiveMode.Read, leaveOpen: true);
            if (archive.Entries.Count == 0)
                return Invalid("archive_empty");
            if (archive.Entries.Count > MaximumEntries)
                return Invalid("too_many_archive_entries");

            var entries = new Dictionary<string, ZipArchiveEntry>(StringComparer.OrdinalIgnoreCase);
            foreach (var entry in archive.Entries)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var pathError = ValidateEntryPath(entry);
                if (pathError is not null)
                {
                    errors.Add(pathError);
                    continue;
                }

                var canonicalPath = entry.FullName.TrimEnd('/');
                if (canonicalPath.Length == 0) continue;
                if (!entries.TryAdd(canonicalPath, entry))
                    errors.Add("duplicate_archive_path:" + canonicalPath);

                if (IsDirectory(entry)) continue;
                if (entry.Length < 0 || entry.Length > MaximumAssetBytes)
                    errors.Add("entry_size_out_of_range:" + canonicalPath);

                try
                {
                    expandedBytes = checked(expandedBytes + entry.Length);
                }
                catch (OverflowException)
                {
                    errors.Add("expanded_size_overflow");
                }

                if (entry.Length > 1024 * 1024 && entry.CompressedLength > 0
                    && entry.Length / Math.Max(1, entry.CompressedLength) > 200)
                    errors.Add("suspicious_compression_ratio:" + canonicalPath);
            }

            if (expandedBytes > MaximumExpandedBytes)
                errors.Add("expanded_archive_too_large");

            if (errors.Count > 0)
                return Result(false);

            if (!entries.TryGetValue("package.json", out var packageEntry))
                return Invalid("package_json_missing");

            using var packageDocument = await ReadJsonEntryAsync(packageEntry, MaximumJsonBytes, cancellationToken);
            var package = packageDocument.RootElement;
            if (package.ValueKind != JsonValueKind.Object)
                return Invalid("package_json_must_be_object");

            if (ReadString(package, "schemaVersion") != "1.0.0"
                || ReadString(package, "format") != "academiyat-content-package")
                errors.Add("unsupported_package_format");
            if (package.TryGetProperty("assetsRoot", out var assetsRoot)
                && (assetsRoot.ValueKind != JsonValueKind.String || assetsRoot.GetString() != "assets"))
                errors.Add("invalid_assets_root");

            packageId = ReadString(package, "packageId");
            if (packageId is null || !SafeId.IsMatch(packageId))
                errors.Add("invalid_package_id");

            var declaredCoursePath = ReadString(package, "coursePath");
            var coursePathMatch = declaredCoursePath is null
                ? null
                : CoursePathPattern.Match(declaredCoursePath);
            if (coursePathMatch is null || !coursePathMatch.Success)
            {
                errors.Add("invalid_course_path");
            }
            else
            {
                courseId = coursePathMatch.Groups[1].Value;
                if (!entries.TryGetValue(declaredCoursePath!, out var courseEntry))
                {
                    errors.Add("course_file_missing");
                }
                else
                {
                    using var courseDocument = await ReadJsonEntryAsync(courseEntry, MaximumJsonBytes, cancellationToken);
                    var course = courseDocument.RootElement;
                    if (course.ValueKind != JsonValueKind.Object)
                    {
                        errors.Add("course_document_must_be_object");
                    }
                    else
                    {
                        if (ReadString(course, "documentType") != "course"
                            || ReadString(course, "id") != courseId)
                            errors.Add("course_identity_mismatch");
                        if (course.TryGetProperty("title", out var titleElement)
                            && titleElement.ValueKind == JsonValueKind.Object)
                        {
                            courseTitle = titleElement.EnumerateObject()
                                .Select(item => item.Value.ValueKind == JsonValueKind.String ? item.Value.GetString() : null)
                                .FirstOrDefault(value => !string.IsNullOrWhiteSpace(value));
                        }
                        if (string.IsNullOrWhiteSpace(courseTitle))
                            errors.Add("course_title_missing");
                        if (!course.TryGetProperty("academic", out var academic)
                            || academic.ValueKind != JsonValueKind.Object
                            || string.IsNullOrWhiteSpace(ReadString(academic, "stage")))
                            errors.Add("course_academic_stage_missing");
                        if (!course.TryGetProperty("delivery", out var delivery)
                            || delivery.ValueKind != JsonValueKind.Object
                            || string.IsNullOrWhiteSpace(ReadString(delivery, "mode")))
                            errors.Add("course_delivery_mode_missing");
                    }
                }
            }

            var declaredLevels = new List<(string Path, string Id)>();
            if (!package.TryGetProperty("levelPaths", out var levelPaths)
                || levelPaths.ValueKind != JsonValueKind.Array)
            {
                errors.Add("level_paths_must_be_array");
            }
            else
            {
                var seenLevelPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (var item in levelPaths.EnumerateArray())
                {
                    if (item.ValueKind != JsonValueKind.String)
                    {
                        errors.Add("invalid_level_path_entry");
                        continue;
                    }
                    var path = item.GetString()!;
                    var match = LevelPathPattern.Match(path);
                    if (!match.Success || courseId is null || match.Groups[1].Value != courseId)
                    {
                        errors.Add("invalid_level_path:" + path);
                        continue;
                    }
                    if (!seenLevelPaths.Add(path))
                    {
                        errors.Add("duplicate_level_path:" + path);
                        continue;
                    }
                    declaredLevels.Add((path, match.Groups[2].Value));
                }
            }

            var referencedAssetIds = new HashSet<string>(StringComparer.Ordinal);
            foreach (var level in declaredLevels)
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (!entries.TryGetValue(level.Path, out var levelEntry))
                {
                    errors.Add("level_file_missing:" + level.Path);
                    continue;
                }

                using var levelDocument = await ReadJsonEntryAsync(levelEntry, MaximumJsonBytes, cancellationToken);
                var root = levelDocument.RootElement;
                if (root.ValueKind != JsonValueKind.Object
                    || ReadString(root, "documentType") != "level"
                    || ReadString(root, "id") != level.Id
                    || ReadString(root, "courseId") != courseId)
                {
                    errors.Add("level_identity_mismatch:" + level.Path);
                    continue;
                }

                levelCount++;
                if (!root.TryGetProperty("units", out var units) || units.ValueKind != JsonValueKind.Array)
                {
                    errors.Add("level_units_must_be_array:" + level.Id);
                    continue;
                }

                var lessonIds = new HashSet<string>(StringComparer.Ordinal);
                foreach (var unit in units.EnumerateArray())
                {
                    if (unit.ValueKind != JsonValueKind.Object
                        || !unit.TryGetProperty("lessons", out var lessons)
                        || lessons.ValueKind != JsonValueKind.Array)
                    {
                        errors.Add("malformed_unit:" + level.Id);
                        continue;
                    }

                    unitCount++;
                    foreach (var lesson in lessons.EnumerateArray())
                    {
                        if (lesson.ValueKind != JsonValueKind.Object)
                        {
                            errors.Add("malformed_lesson:" + level.Id);
                            continue;
                        }
                        var lessonId = ReadString(lesson, "id");
                        if (lessonId is null || !SafeId.IsMatch(lessonId) || !lessonIds.Add(lessonId))
                            errors.Add("invalid_or_duplicate_lesson_id:" + level.Id);

                        if (!lesson.TryGetProperty("content", out var lessonContent)
                            || lessonContent.ValueKind != JsonValueKind.Object
                            || !lessonContent.TryGetProperty("blocks", out var blocks)
                            || blocks.ValueKind != JsonValueKind.Array)
                            errors.Add("lesson_blocks_missing:" + (lessonId ?? "unknown"));
                        else
                            CollectAssetReferences(blocks, referencedAssetIds);
                        lessonCount++;
                    }
                }

                CollectAssetReferences(root, referencedAssetIds);
            }

            var conceptPaths = package.TryGetProperty("conceptLibraryPaths", out var concepts)
                && concepts.ValueKind == JsonValueKind.Array
                    ? concepts.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String)
                        .Select(x => x.GetString()!).ToArray()
                    : Array.Empty<string>();
            foreach (var conceptPath in conceptPaths)
            {
                if (!Regex.IsMatch(conceptPath, "^concepts/[a-zA-Z0-9_-]{1,80}[.]json$",
                        RegexOptions.CultureInvariant)
                    || !entries.TryGetValue(conceptPath, out var conceptEntry))
                {
                    errors.Add("concept_library_missing_or_invalid:" + conceptPath);
                    continue;
                }
                using var conceptDocument = await ReadJsonEntryAsync(conceptEntry, MaximumJsonBytes, cancellationToken);
                if (conceptDocument.RootElement.ValueKind != JsonValueKind.Object)
                    errors.Add("concept_library_must_be_object:" + conceptPath);
                else
                    CollectAssetReferences(conceptDocument.RootElement, referencedAssetIds);
            }

            if (ReadString(package, "mediaManifestPath") != "media/manifest.json"
                || !entries.TryGetValue("media/manifest.json", out var manifestEntry))
            {
                errors.Add("media_manifest_missing");
                return Result(false);
            }

            using var manifestDocument = await ReadJsonEntryAsync(manifestEntry, MaximumJsonBytes, cancellationToken);
            var manifest = manifestDocument.RootElement;
            if (manifest.ValueKind != JsonValueKind.Object)
                return Invalid("media_manifest_must_be_object");
            if (ReadString(manifest, "schemaVersion") != "1.0.0"
                || ReadString(manifest, "format") != "academiyat-media-bundle")
                errors.Add("unsupported_media_manifest");

            if (!manifest.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array)
            {
                errors.Add("media_assets_must_be_array");
            }
            else
            {
                if (assets.GetArrayLength() == 0)
                    errors.Add("media_assets_empty");
                var seenAssetIds = new HashSet<string>(StringComparer.Ordinal);
                var declaredAssetIds = new HashSet<string>(StringComparer.Ordinal);
                foreach (var asset in assets.EnumerateArray())
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    assetCount++;
                    var assetId = ReadString(asset, "assetId");
                    var relativePath = ReadString(asset, "relativePath");
                    var fileName = ReadString(asset, "fileName");
                    var mimeType = ReadString(asset, "mimeType");
                    var declaredKind = ReadString(asset, "kind");
                    var sha256 = ReadString(asset, "sha256");
                    var sizeBytes = ReadInt64(asset, "sizeBytes");
                    if (assetId is null || assetId.Length is < 8 or > 128 || !seenAssetIds.Add(assetId))
                    {
                        errors.Add("invalid_or_duplicate_asset_id");
                        continue;
                    }
                    declaredAssetIds.Add(assetId);
                    var extension = Path.GetExtension(fileName ?? "").ToLowerInvariant();
                    if (string.IsNullOrWhiteSpace(fileName)
                        || string.IsNullOrWhiteSpace(mimeType)
                        || string.IsNullOrWhiteSpace(declaredKind)
                        || !SupportedAssetTypes.TryGetValue(mimeType, out var supportedType)
                        || !supportedType.Extensions.Contains(extension)
                        || !string.Equals(supportedType.Kind, declaredKind, StringComparison.Ordinal))
                        errors.Add("asset_type_unsupported_or_mismatched:" + assetId);

                    if (relativePath is null || !relativePath.StartsWith("assets/", StringComparison.Ordinal)
                        || !entries.TryGetValue(relativePath, out var assetEntry) || IsDirectory(assetEntry))
                    {
                        errors.Add("asset_file_missing_or_outside_assets:" + assetId);
                        continue;
                    }
                    if (sizeBytes <= 0 || assetEntry.Length != sizeBytes || assetEntry.Length > MaximumAssetBytes)
                    {
                        errors.Add("asset_size_mismatch:" + assetId);
                        continue;
                    }
                    if (sha256 is null || !Regex.IsMatch(sha256, "^[a-fA-F0-9]{64}$", RegexOptions.CultureInvariant))
                    {
                        errors.Add("asset_sha256_invalid:" + assetId);
                        continue;
                    }

                    await using var assetStream = assetEntry.Open();
                    using var assetHasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                    var assetBuffer = new byte[64 * 1024];
                    long actualSize = 0;
                    while (true)
                    {
                        var read = await assetStream.ReadAsync(assetBuffer.AsMemory(), cancellationToken);
                        if (read == 0) break;
                        actualSize = checked(actualSize + read);
                        if (actualSize > sizeBytes || actualSize > MaximumAssetBytes)
                        {
                            errors.Add("asset_expanded_size_exceeded:" + assetId);
                            break;
                        }
                        assetHasher.AppendData(assetBuffer, 0, read);
                    }
                    if (actualSize != sizeBytes)
                    {
                        errors.Add("asset_size_mismatch:" + assetId);
                        continue;
                    }
                    var actualHash = assetHasher.GetHashAndReset();
                    if (!CryptographicOperations.FixedTimeEquals(
                            actualHash,
                            Convert.FromHexString(sha256)))
                        errors.Add("asset_sha256_mismatch:" + assetId);

                    if (asset.TryGetProperty("rights", out var rights)
                        && rights.ValueKind == JsonValueKind.Object
                        && ReadString(rights, "status") == "rejected")
                        errors.Add("asset_rights_rejected:" + assetId);
                    else if (asset.TryGetProperty("rights", out rights)
                        && rights.ValueKind == JsonValueKind.Object
                        && ReadString(rights, "status") is "unknown" or "permission_required")
                        warnings.Add("asset_rights_require_review:" + assetId);
                }

                foreach (var referencedAssetId in referencedAssetIds)
                    if (!declaredAssetIds.Contains(referencedAssetId))
                        errors.Add("lesson_references_undeclared_asset:" + referencedAssetId);

                foreach (var declaredAssetId in declaredAssetIds)
                    if (!referencedAssetIds.Contains(declaredAssetId))
                        warnings.Add("unreferenced_asset:" + declaredAssetId);
            }

            return Result(errors.Count == 0);

            CurriculumPackagePreview Result(bool valid) => new(
                valid, packageId, courseId, courseTitle, levelCount, unitCount,
                lessonCount, assetCount, expandedBytes, errors, warnings);

            CurriculumPackagePreview Invalid(string error) => new(
                false, packageId, courseId, courseTitle, levelCount, unitCount,
                lessonCount, assetCount, expandedBytes, [error], warnings);
        }
        catch (InvalidDataException)
        {
            return Failure("invalid_or_corrupt_zip");
        }
        catch (JsonException)
        {
            return Failure("invalid_json_document");
        }
        catch (OverflowException)
        {
            return Failure("archive_size_overflow");
        }
    }

    private static string? ValidateEntryPath(ZipArchiveEntry entry)
    {
        var name = entry.FullName;
        if (string.IsNullOrWhiteSpace(name) || name.Contains('\\') || name.Contains('\0')
            || name.StartsWith("/", StringComparison.Ordinal)
            || Regex.IsMatch(name, "^[a-zA-Z]:", RegexOptions.CultureInvariant))
            return "unsafe_archive_path";

        var parts = name.Split('/');
        var effectiveParts = IsDirectory(entry) ? parts[..^1] : parts;
        if (effectiveParts.Length == 0
            || effectiveParts.Any(part => string.IsNullOrEmpty(part) || part is "." or ".."))
            return "unsafe_archive_path";

        // Unix file type bits are stored in the upper 16 bits of ExternalAttributes.
        var unixType = (entry.ExternalAttributes >> 16) & 0xF000;
        if (unixType == 0xA000)
            return "symbolic_link_not_allowed";

        return null;
    }

    private static bool IsDirectory(ZipArchiveEntry entry) =>
        entry.FullName.EndsWith("/", StringComparison.Ordinal);

    private static async Task<JsonDocument> ReadJsonEntryAsync(
        ZipArchiveEntry entry,
        int maximumBytes,
        CancellationToken cancellationToken)
    {
        if (entry.Length < 1 || entry.Length > maximumBytes)
            throw new InvalidDataException("JSON entry is outside the allowed size.");
        await using var input = entry.Open();
        using var buffer = new MemoryStream((int)entry.Length);
        var chunk = new byte[64 * 1024];
        while (true)
        {
            var read = await input.ReadAsync(chunk, cancellationToken);
            if (read == 0) break;
            if (buffer.Length + read > maximumBytes)
                throw new InvalidDataException("JSON entry expanded beyond the allowed size.");
            await buffer.WriteAsync(chunk.AsMemory(0, read), cancellationToken);
        }
        if (buffer.Length != entry.Length)
            throw new InvalidDataException("JSON entry size does not match its ZIP metadata.");
        return JsonDocument.Parse(buffer.ToArray());
    }

    private static void CollectAssetReferences(JsonElement element, HashSet<string> assetIds)
    {
        switch (element.ValueKind)
        {
            case JsonValueKind.Object:
                foreach (var property in element.EnumerateObject())
                {
                    if (AssetReferenceProperties.Contains(property.Name)
                        && property.Value.ValueKind == JsonValueKind.String)
                    {
                        var value = property.Value.GetString();
                        if (!string.IsNullOrWhiteSpace(value)) assetIds.Add(value);
                    }
                    else if (property.Name == "assetIds" && property.Value.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var item in property.Value.EnumerateArray())
                            if (item.ValueKind == JsonValueKind.String
                                && !string.IsNullOrWhiteSpace(item.GetString()))
                                assetIds.Add(item.GetString()!);
                    }
                    CollectAssetReferences(property.Value, assetIds);
                }
                break;
            case JsonValueKind.Array:
                foreach (var item in element.EnumerateArray())
                    CollectAssetReferences(item, assetIds);
                break;
        }
    }

    private static CurriculumPackagePreview Failure(string error) =>
        new(false, null, null, null, 0, 0, 0, 0, 0, [error], Array.Empty<string>());

    private static string? ReadString(JsonElement element, string name) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(name, out var value)
        && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static long ReadInt64(JsonElement element, string name) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(name, out var value)
        && value.ValueKind == JsonValueKind.Number
        && value.TryGetInt64(out var number)
            ? number
            : -1;
}
