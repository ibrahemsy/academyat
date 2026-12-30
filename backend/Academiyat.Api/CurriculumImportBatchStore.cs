using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record CurriculumImportScanSummary(
    Guid BatchId, string Status, int ScannedAssets, int InfectedAssets, string Message);

public sealed record CurriculumImportRightsResult(
    Guid BatchId, bool Complete, int PendingAssets, string Message);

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

    public async Task<JsonObject?> GetBatchDetailsAsync(
        string academyId,
        Guid batchId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty)
            throw new InvalidOperationException("invalid_batch_identity");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        JsonObject details;
        await using (var command = new NpgsqlCommand("""
            SELECT status, manifest::text, validation_report::text,
                   created_at, validated_at, approved_at, imported_at
            FROM public.academy_content_import_batches
            WHERE id = @batch AND academy_id = @academy;
            """, connection))
        {
            command.Parameters.AddWithValue("batch", batchId);
            command.Parameters.AddWithValue("academy", academyId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return null;
            details = new JsonObject
            {
                ["batchId"] = batchId.ToString("D"),
                ["status"] = reader.GetString(0),
                ["manifest"] = JsonNode.Parse(reader.GetString(1)),
                ["validationReport"] = JsonNode.Parse(reader.GetString(2)),
                ["createdAt"] = reader.GetFieldValue<DateTimeOffset>(3).ToString("O"),
                ["validatedAt"] = reader.IsDBNull(4) ? null : reader.GetFieldValue<DateTimeOffset>(4).ToString("O"),
                ["approvedAt"] = reader.IsDBNull(5) ? null : reader.GetFieldValue<DateTimeOffset>(5).ToString("O"),
                ["importedAt"] = reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6).ToString("O")
            };
        }

        var assets = new JsonArray();
        await using (var command = new NpgsqlCommand("""
            SELECT relative_path, original_file_name, detected_kind, size_bytes,
                   sha256, status, error_code, error_details::text
            FROM public.academy_content_import_items
            WHERE batch_id = @batch
            ORDER BY relative_path;
            """, connection))
        {
            command.Parameters.AddWithValue("batch", batchId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                var itemDetails = JsonNode.Parse(reader.GetString(7)) as JsonObject ?? new JsonObject();
                assets.Add(new JsonObject
                {
                    ["relativePath"] = reader.GetString(0),
                    ["fileName"] = reader.GetString(1),
                    ["kind"] = reader.IsDBNull(2) ? null : reader.GetString(2),
                    ["sizeBytes"] = reader.IsDBNull(3) ? null : reader.GetInt64(3),
                    ["sha256"] = reader.IsDBNull(4) ? null : reader.GetString(4),
                    ["status"] = reader.GetString(5),
                    ["errorCode"] = reader.IsDBNull(6) ? null : reader.GetString(6),
                    ["assetId"] = itemDetails["assetId"]?.DeepClone(),
                    ["rightsStatus"] = itemDetails["rightsStatus"]?.DeepClone(),
                    ["licenseId"] = itemDetails["licenseId"]?.DeepClone(),
                    ["attribution"] = itemDetails["attribution"]?.DeepClone(),
                    ["malwareScan"] = itemDetails["malwareScan"]?.DeepClone(),
                    ["clamavResponse"] = itemDetails["clamavResponse"]?.DeepClone()
                });
            }
        }
        details["assets"] = assets;
        return details;
    }

    public async Task<CurriculumImportScanSummary> ScanAsync(
        string academyId,
        Guid batchId,
        ClamAvScanner scanner,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty)
            throw new InvalidOperationException("invalid_batch_identity");

        string status;
        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        await using (var read = new NpgsqlCommand("""
            SELECT status
            FROM public.academy_content_import_batches
            WHERE id = @batch AND academy_id = @academy;
            """, connection))
        {
            read.Parameters.AddWithValue("batch", batchId);
            read.Parameters.AddWithValue("academy", academyId);
            await using var reader = await read.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                throw new KeyNotFoundException("import_batch_not_found");
            status = reader.GetString(0);
            if (status != "validated")
                throw new InvalidOperationException("import_batch_not_ready_for_scan");
        }

        var archivePath = Path.Combine(_quarantineRoot, academyId, $"{batchId:N}.zip");
        EnsureSafePath(archivePath);
        if (!File.Exists(archivePath))
            throw new FileNotFoundException("quarantined_archive_missing");
        var scanResults = new List<(string RelativePath, bool IsClean, string Response)>();

        await using (var archiveStream = new FileStream(
            archivePath, FileMode.Open, FileAccess.Read, FileShare.Read,
            1024 * 1024, FileOptions.Asynchronous | FileOptions.SequentialScan))
        using (var archive = new ZipArchive(archiveStream, ZipArchiveMode.Read, leaveOpen: false))
        {
            var manifestEntry = archive.GetEntry("media/manifest.json")
                ?? throw new InvalidDataException("media_manifest_missing");
            using var manifestStream = manifestEntry.Open();
            using var manifest = await JsonDocument.ParseAsync(
                manifestStream, cancellationToken: cancellationToken);
            if (!manifest.RootElement.TryGetProperty("assets", out var assets)
                || assets.ValueKind != JsonValueKind.Array)
                throw new InvalidDataException("media_manifest_invalid");

            foreach (var asset in assets.EnumerateArray())
            {
                cancellationToken.ThrowIfCancellationRequested();
                var relativePath = ReadString(asset, "relativePath");
                if (relativePath is null || !relativePath.StartsWith("assets/", StringComparison.Ordinal)
                    || relativePath.Contains("..", StringComparison.Ordinal)
                    || relativePath.Contains('\\'))
                    throw new InvalidDataException("media_manifest_asset_invalid");
                var entry = archive.GetEntry(relativePath)
                    ?? throw new InvalidDataException("media_asset_missing:" + relativePath);
                await using var input = entry.Open();
                var result = await scanner.ScanAsync(input, cancellationToken);
                scanResults.Add((relativePath, result.IsClean, result.Response));
            }
        }

        var infectedCount = scanResults.Count(item => !item.IsClean);
        var scanStatus = infectedCount == 0 ? "clean" : "infected";
        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        await using (var transaction = await connection.BeginTransactionAsync(cancellationToken))
        {
            var storedItemCount = 0;
            await using (var count = new NpgsqlCommand("""
                SELECT count(*)
                FROM public.academy_content_import_items
                WHERE batch_id = @batch;
                """, connection, transaction))
            {
                count.Parameters.AddWithValue("batch", batchId);
                storedItemCount = Convert.ToInt32(await count.ExecuteScalarAsync(cancellationToken));
            }
            if (storedItemCount != scanResults.Count)
                throw new InvalidDataException("import_batch_item_count_mismatch");

            foreach (var result in scanResults)
            {
                await using var updateItem = new NpgsqlCommand("""
                    UPDATE public.academy_content_import_items
                    SET status = @status,
                        error_code = @error,
                        error_details = error_details || @details::jsonb
                    WHERE batch_id = @batch AND relative_path = @path;
                    """, connection, transaction);
                updateItem.Parameters.AddWithValue("status", result.IsClean ? "ready" : "rejected");
                updateItem.Parameters.AddWithValue("error", result.IsClean ? DBNull.Value : "malware_detected");
                updateItem.Parameters.AddWithValue("details", NpgsqlDbType.Jsonb,
                    new JsonObject
                    {
                        ["malwareScan"] = result.IsClean ? "clean" : "infected",
                        ["clamavResponse"] = result.Response
                    }.ToJsonString());
                updateItem.Parameters.AddWithValue("batch", batchId);
                updateItem.Parameters.AddWithValue("path", result.RelativePath);
                if (await updateItem.ExecuteNonQueryAsync(cancellationToken) != 1)
                    throw new InvalidDataException("import_batch_item_update_conflict");
            }

            await using (var updateBatch = new NpgsqlCommand("""
                UPDATE public.academy_content_import_batches
                SET status = @batch_status,
                    validation_report = validation_report ||
                        jsonb_build_object(
                            'malwareScan', @scan_status,
                            'malwareScannedAt', now(),
                            'infectedCount', @infected_count)
                WHERE id = @batch AND academy_id = @academy;
                """, connection, transaction))
            {
                updateBatch.Parameters.AddWithValue("batch_status", infectedCount == 0 ? "validated" : "failed");
                updateBatch.Parameters.AddWithValue("scan_status", scanStatus);
                updateBatch.Parameters.AddWithValue("infected_count", infectedCount);
                updateBatch.Parameters.AddWithValue("batch", batchId);
                updateBatch.Parameters.AddWithValue("academy", academyId);
                await updateBatch.ExecuteNonQueryAsync(cancellationToken);
            }
            await transaction.CommitAsync(cancellationToken);
        }

        return new CurriculumImportScanSummary(
            batchId, scanStatus, scanResults.Count, infectedCount,
            infectedCount == 0
                ? "اجتازت الملفات فحص ClamAV. ما زالت مراجعة الحقوق مطلوبة."
                : "تم رفض الدفعة لاحتوائها على ملف اكتشفه ClamAV.");
    }

    public async Task<CurriculumImportRightsResult> UpdateRightsAsync(
        string academyId,
        Guid batchId,
        string assetId,
        string rightsStatus,
        string? licenseId,
        string? attribution,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty
            || string.IsNullOrWhiteSpace(assetId) || assetId.Length is < 8 or > 128)
            throw new InvalidOperationException("invalid_rights_review_identity");
        var allowed = new HashSet<string>(StringComparer.Ordinal)
        {
            "unknown", "owned", "licensed", "public_domain",
            "creative_commons", "permission_required", "rejected"
        };
        if (!allowed.Contains(rightsStatus))
            throw new InvalidOperationException("invalid_rights_status");
        if (licenseId?.Length > 160 || attribution?.Length > 1000)
            throw new InvalidOperationException("rights_metadata_too_long");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var update = new NpgsqlCommand("""
            UPDATE public.academy_content_import_items AS item
            SET error_details = item.error_details || @details::jsonb
            FROM public.academy_content_import_batches AS batch
            WHERE item.batch_id = batch.id
              AND batch.id = @batch
              AND batch.academy_id = @academy
              AND batch.status = 'validated'
              AND item.error_details->>'assetId' = @asset;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("batch", batchId);
            update.Parameters.AddWithValue("academy", academyId);
            update.Parameters.AddWithValue("asset", assetId);
            update.Parameters.Add("details", NpgsqlDbType.Jsonb).Value =
                new JsonObject
                {
                    ["rightsStatus"] = rightsStatus,
                    ["licenseId"] = string.IsNullOrWhiteSpace(licenseId) ? null : licenseId.Trim(),
                    ["attribution"] = string.IsNullOrWhiteSpace(attribution) ? null : attribution.Trim(),
                    ["rightsReviewedAt"] = DateTimeOffset.UtcNow.ToString("O")
                }.ToJsonString();
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                throw new KeyNotFoundException("import_asset_not_found_or_batch_not_reviewable");
        }

        bool complete;
        int pending;
        await using (var check = new NpgsqlCommand("""
            SELECT count(*) FILTER (
                WHERE coalesce(error_details->>'rightsStatus', 'unknown')
                    NOT IN ('owned', 'licensed', 'public_domain', 'creative_commons')),
                   count(*) FILTER (WHERE status <> 'ready')
            FROM public.academy_content_import_items
            WHERE batch_id = @batch;
            """, connection, transaction))
        {
            check.Parameters.AddWithValue("batch", batchId);
            await using var reader = await check.ExecuteReaderAsync(cancellationToken);
            await reader.ReadAsync(cancellationToken);
            pending = checked((int)reader.GetInt64(0));
            var notScanned = checked((int)reader.GetInt64(1));
            complete = pending == 0 && notScanned == 0;
        }

        await using (var report = new NpgsqlCommand("""
            UPDATE public.academy_content_import_batches
            SET validation_report = validation_report ||
                jsonb_build_object('rightsReview', @rights_status, 'rightsReviewedAt', now())
            WHERE id = @batch AND academy_id = @academy;
            """, connection, transaction))
        {
            report.Parameters.AddWithValue("rights_status", complete ? "complete" : "pending");
            report.Parameters.AddWithValue("batch", batchId);
            report.Parameters.AddWithValue("academy", academyId);
            await report.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
        return new CurriculumImportRightsResult(batchId, complete, pending,
            complete
                ? "اكتملت مراجعة حقوق جميع الأصول."
                : "ما زالت هناك أصول تحتاج إلى توثيق الملكية أو الترخيص أو اجتياز الفحص الأمني.");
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
