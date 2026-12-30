using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record CurriculumImportStagedBatch(
    Guid BatchId,
    string Status,
    string PackageId,
    string CourseId,
    string ArchiveSha256,
    long ArchiveSizeBytes,
    int AssetCount,
    string Message);

/// <summary>
/// Persists structurally validated curriculum ZIPs as private quarantine batches.
/// It never extracts executable content or marks assets as malware-scanned.
/// </summary>
public sealed class CurriculumImportBatchStore : IAsyncDisposable
{
    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private readonly NpgsqlDataSource? _dataSource;
    private readonly string _quarantineRoot;
    private readonly string? _webRoot;

    public CurriculumImportBatchStore(
        IConfiguration configuration,
        IWebHostEnvironment environment)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);

        var configuredRoot = configuration["ContentImport:QuarantineRoot"];
        var mediaRoot = configuration["Media:Root"];
        var baseRoot = !string.IsNullOrWhiteSpace(configuredRoot)
            ? configuredRoot
            : !string.IsNullOrWhiteSpace(mediaRoot)
                ? Path.Combine(mediaRoot, "curriculum-imports")
                : Path.Combine(environment.ContentRootPath, "private-media", "curriculum-imports");

        _quarantineRoot = Path.GetFullPath(baseRoot);
        _webRoot = string.IsNullOrWhiteSpace(environment.WebRootPath)
            ? null
            : Path.GetFullPath(environment.WebRootPath);
    }

    public async Task<CurriculumImportStagedBatch> StageAsync(
        string academyId,
        Guid importingUserId,
        ReadOnlyMemory<byte> archiveBytes,
        CurriculumPackagePreview preview,
        CancellationToken cancellationToken)
    {
        if (!SafeId.IsMatch(academyId))
            throw new InvalidOperationException("invalid_academy_id");
        if (importingUserId == Guid.Empty)
            throw new InvalidOperationException("invalid_importing_user");
        if (!preview.IsValid || string.IsNullOrWhiteSpace(preview.PackageId)
            || string.IsNullOrWhiteSpace(preview.CourseId))
            throw new InvalidOperationException("package_must_pass_preview_before_staging");
        if (archiveBytes.IsEmpty || archiveBytes.Length > CurriculumPackageInspector.MaximumArchiveBytes)
            throw new InvalidOperationException("archive_size_out_of_range");
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");

        EnsureSafeQuarantineRoot();
        var batchId = Guid.NewGuid();
        var academyDirectory = Path.Combine(_quarantineRoot, academyId);
        var archivePath = Path.Combine(academyDirectory, $"{batchId:N}.zip");
        var storageKey = $"{academyId}/{batchId:N}.zip";
        var archiveHash = Convert.ToHexString(SHA256.HashData(archiveBytes.Span)).ToLowerInvariant();

        Directory.CreateDirectory(academyDirectory);
        EnsureSafeQuarantineRoot();
        EnsureSafePath(archivePath);

        try
        {
            await using (var output = new FileStream(
                archivePath, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                await output.WriteAsync(archiveBytes, cancellationToken);
                await output.FlushAsync(cancellationToken);
            }

            using var archiveStream = new MemoryStream(archiveBytes.ToArray(), writable: false);
            using var archive = new ZipArchive(archiveStream, ZipArchiveMode.Read, leaveOpen: false);
            var manifestEntry = archive.GetEntry("media/manifest.json")
                ?? throw new InvalidDataException("media_manifest_missing");
            using var manifestStream = manifestEntry.Open();
            using var manifestDocument = await JsonDocument.ParseAsync(
                manifestStream, cancellationToken: cancellationToken);
            var manifest = manifestDocument.RootElement;
            if (manifest.ValueKind != JsonValueKind.Object
                || !manifest.TryGetProperty("assets", out var assets)
                || assets.ValueKind != JsonValueKind.Array)
                throw new InvalidDataException("media_manifest_invalid");

            var batchManifest = new JsonObject
            {
                ["packageId"] = preview.PackageId,
                ["courseId"] = preview.CourseId,
                ["courseTitle"] = preview.CourseTitle,
                ["archiveStorageKey"] = storageKey,
                ["archiveSha256"] = archiveHash,
                ["archiveSizeBytes"] = archiveBytes.Length,
                ["levelCount"] = preview.LevelCount,
                ["unitCount"] = preview.UnitCount,
                ["lessonCount"] = preview.LessonCount,
                ["assetCount"] = preview.AssetCount,
                ["stagedAt"] = DateTimeOffset.UtcNow.ToString("O")
            };
            var validationReport = new JsonObject
            {
                ["structuralValidation"] = "passed",
                ["malwareScan"] = "pending",
                ["rightsReview"] = "pending",
                ["warnings"] = JsonSerializer.SerializeToNode(preview.Warnings),
                ["errors"] = JsonSerializer.SerializeToNode(preview.Errors)
            };

            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            await using (var insertBatch = new NpgsqlCommand("""
                INSERT INTO public.academy_content_import_batches
                    (id, academy_id, source_provider, label, status, manifest,
                     validation_report, imported_by, validated_at)
                VALUES
                    (@id, @academy_id, 'zip_import', @label, 'validated',
                     @manifest, @report, @imported_by, now());
                """, connection, transaction))
            {
                insertBatch.Parameters.AddWithValue("id", batchId);
                insertBatch.Parameters.AddWithValue("academy_id", academyId);
                insertBatch.Parameters.AddWithValue("label", (object?)preview.CourseTitle ?? preview.CourseId);
                insertBatch.Parameters.Add("manifest", NpgsqlDbType.Jsonb).Value = batchManifest.ToJsonString();
                insertBatch.Parameters.Add("report", NpgsqlDbType.Jsonb).Value = validationReport.ToJsonString();
                insertBatch.Parameters.AddWithValue("imported_by", importingUserId);
                await insertBatch.ExecuteNonQueryAsync(cancellationToken);
            }

            foreach (var asset in assets.EnumerateArray())
            {
                cancellationToken.ThrowIfCancellationRequested();
                var assetId = ReadString(asset, "assetId");
                var relativePath = ReadString(asset, "relativePath");
                var fileName = ReadString(asset, "fileName");
                var kind = ReadString(asset, "kind");
                var mimeType = ReadString(asset, "mimeType");
                var sha256 = ReadString(asset, "sha256");
                var sizeBytes = ReadInt64(asset, "sizeBytes");
                if (assetId is null || relativePath is null || fileName is null
                    || kind is null || mimeType is null || sha256 is null || sizeBytes <= 0
                    || !relativePath.StartsWith("assets/", StringComparison.Ordinal)
                    || relativePath.Contains("..", StringComparison.Ordinal)
                    || relativePath.Contains('\\'))
                    throw new InvalidDataException("media_manifest_asset_invalid");

                var sourceProvider = asset.TryGetProperty("source", out var source)
                    ? ReadString(source, "provider") ?? "zip_import"
                    : "zip_import";
                var rightsStatus = asset.TryGetProperty("rights", out var rights)
                    ? ReadString(rights, "status") ?? "unknown"
                    : "unknown";

                await using var insertItem = new NpgsqlCommand("""
                    INSERT INTO public.academy_content_import_items
                        (id, batch_id, relative_path, original_file_name, detected_kind,
                         mime_type, size_bytes, sha256, source_provider, status,
                         error_code, error_details)
                    VALUES
                        (@id, @batch_id, @path, @file_name, @kind, @mime, @size,
                         @sha, @source, 'quarantined', NULL, @details);
                    """, connection, transaction);
                insertItem.Parameters.AddWithValue("id", Guid.NewGuid());
                insertItem.Parameters.AddWithValue("batch_id", batchId);
                insertItem.Parameters.AddWithValue("path", relativePath);
                insertItem.Parameters.AddWithValue("file_name", fileName);
                insertItem.Parameters.AddWithValue("kind", kind);
                insertItem.Parameters.AddWithValue("mime", mimeType);
                insertItem.Parameters.AddWithValue("size", sizeBytes);
                insertItem.Parameters.AddWithValue("sha", sha256);
                insertItem.Parameters.AddWithValue("source", sourceProvider);
                insertItem.Parameters.Add("details", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["assetId"] = assetId, ["rightsStatus"] = rightsStatus }.ToJsonString();
                await insertItem.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return new CurriculumImportStagedBatch(
                batchId, "validated", preview.PackageId, preview.CourseId,
                archiveHash, archiveBytes.Length, assets.GetArrayLength(),
                "تم حفظ الحزمة كدفعة معزولة. لم يتم استخراج الملفات أو اعتمادها أو نشرها.");
        }
        catch
        {
            try
            {
                if (File.Exists(archivePath) && IsSafePath(archivePath))
                    File.Delete(archivePath);
            }
            catch
            {
                // Preserve the database or IO failure; quarantine cleanup is best effort.
            }
            throw;
        }
    }

    private void EnsureSafeQuarantineRoot()
    {
        if (_webRoot is not null)
        {
            var comparison = OperatingSystem.IsWindows()
                ? StringComparison.OrdinalIgnoreCase
                : StringComparison.Ordinal;
            if (_quarantineRoot.Equals(_webRoot, comparison)
                || _quarantineRoot.StartsWith(
                    Path.EndsInDirectorySeparator(_webRoot) ? _webRoot : _webRoot + Path.DirectorySeparatorChar,
                    comparison))
                throw new InvalidOperationException("quarantine_root_must_be_outside_web_root");
        }

        EnsureSafePath(_quarantineRoot);
        Directory.CreateDirectory(_quarantineRoot);
        EnsureSafePath(_quarantineRoot);
    }

    private static void EnsureSafePath(string path)
    {
        var fullPath = Path.GetFullPath(path);
        var root = Path.GetPathRoot(fullPath);
        if (string.IsNullOrWhiteSpace(root))
            throw new InvalidOperationException("quarantine_path_invalid");
        var current = root;
        foreach (var segment in Path.GetRelativePath(root, fullPath).Split(
            [Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar],
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            try
            {
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                    throw new InvalidOperationException("quarantine_path_reparse_point");
            }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
            catch (IOException) { throw new InvalidOperationException("quarantine_path_unavailable"); }
            catch (UnauthorizedAccessException) { throw new InvalidOperationException("quarantine_path_unavailable"); }
        }
    }

    private static bool IsSafePath(string path)
    {
        try
        {
            EnsureSafePath(path);
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static string? ReadString(JsonElement element, string property) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(property, out var value)
        && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static long ReadInt64(JsonElement element, string property) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(property, out var value)
        && value.ValueKind == JsonValueKind.Number
        && value.TryGetInt64(out var valueInt)
            ? valueInt
            : -1;

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null)
            await _dataSource.DisposeAsync();
    }
}
