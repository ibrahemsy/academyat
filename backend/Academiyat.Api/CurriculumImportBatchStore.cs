using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record CurriculumImportCancellationResult(
    Guid BatchId, string Status, bool ArchiveDeleted, string Message);

public sealed record CurriculumImportApprovalResult(
    Guid BatchId, string Status, Guid ApprovedByUserId, string Message);

public sealed record CurriculumImportResult(
    Guid BatchId, string CourseId, int ImportedLevels, int ImportedAssets,
    int ImportedConcepts, int ReusedAssets, string Message);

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

    public async Task<CurriculumImportCancellationResult> CancelAsync(
        string academyId,
        Guid batchId,
        Guid actorUserId,
        string? reason,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty || actorUserId == Guid.Empty)
            throw new InvalidOperationException("invalid_import_cancellation_identity");
        if (reason?.Length > 1000)
            throw new InvalidOperationException("import_cancellation_reason_too_long");

        var archivePath = Path.Combine(_quarantineRoot, academyId, $"{batchId:N}.zip");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        string status;
        await using (var read = new NpgsqlCommand("""
            SELECT status
            FROM public.academy_content_import_batches
            WHERE id = @batch AND academy_id = @academy
            FOR UPDATE;
            """, connection, transaction))
        {
            read.Parameters.AddWithValue("batch", batchId);
            read.Parameters.AddWithValue("academy", academyId);
            var value = await read.ExecuteScalarAsync(cancellationToken);
            if (value is null || value is DBNull)
                throw new KeyNotFoundException("import_batch_not_found");
            status = (string)value;
        }

        if (status is not ("validated" or "failed" or "approved"))
            throw new InvalidOperationException(
                status == "imported"
                    ? "imported_batch_cannot_be_cancelled"
                    : status == "cancelled"
                        ? "import_batch_already_cancelled"
                        : "import_batch_not_cancellable");

        await using (var update = new NpgsqlCommand("""
            UPDATE public.academy_content_import_batches
            SET status = 'cancelled',
                validation_report = validation_report || jsonb_build_object(
                    'cancellationStatus', 'cancelled',
                    'cancelledByUserId', @actor::text,
                    'cancelledAt', now(),
                    'cancellationReason', @reason)
            WHERE id = @batch AND academy_id = @academy
              AND status IN ('validated', 'failed', 'approved');
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("actor", actorUserId);
            update.Parameters.Add("reason", NpgsqlDbType.Text).Value =
                (object?)(string.IsNullOrWhiteSpace(reason) ? null : reason.Trim()) ?? DBNull.Value;
            update.Parameters.AddWithValue("batch", batchId);
            update.Parameters.AddWithValue("academy", academyId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                throw new InvalidOperationException("import_batch_cancellation_conflict");
        }

        await transaction.CommitAsync(cancellationToken);

        var archiveDeleted = false;
        try
        {
            if (File.Exists(archivePath))
            {
                EnsureSafePath(archivePath);
                File.Delete(archivePath);
            }
            archiveDeleted = !File.Exists(archivePath);
        }
        catch (IOException)
        {
            archiveDeleted = false;
        }
        catch (UnauthorizedAccessException)
        {
            archiveDeleted = false;
        }

        return new CurriculumImportCancellationResult(
            batchId, "cancelled", archiveDeleted,
            archiveDeleted
                ? "تم إلغاء الدفعة وحذف ملف ZIP من الحجر. بقي سجل التدقيق محفوظاً."
                : "تم إلغاء الدفعة ومنع استيرادها، لكن تعذر حذف ملف ZIP تلقائياً؛ يلزم تنظيف الحجر.");
    }

    public async Task<CurriculumImportApprovalResult> ApproveAsync(
        string academyId,
        Guid batchId,
        Guid approverUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty || approverUserId == Guid.Empty)
            throw new InvalidOperationException("invalid_import_approval_identity");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        string status;
        string validationReportJson;
        await using (var query = new NpgsqlCommand("""
            SELECT status, validation_report::text
            FROM public.academy_content_import_batches
            WHERE id = @batch AND academy_id = @academy
            FOR UPDATE;
            """, connection, transaction))
        {
            query.Parameters.AddWithValue("batch", batchId);
            query.Parameters.AddWithValue("academy", academyId);
            await using var reader = await query.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                throw new KeyNotFoundException("import_batch_not_found");
            status = reader.GetString(0);
            validationReportJson = reader.GetString(1);
        }

        if (status != "validated")
            throw new InvalidOperationException("import_batch_not_ready_for_approval");
        using var report = JsonDocument.Parse(validationReportJson);
        if (ReadString(report.RootElement, "malwareScan") != "clean")
            throw new InvalidOperationException("malware_scan_not_complete");
        if (ReadString(report.RootElement, "rightsReview") != "complete")
            throw new InvalidOperationException("rights_review_not_complete");

        await using (var update = new NpgsqlCommand("""
            UPDATE public.academy_content_import_batches
            SET status = 'approved',
                approved_at = now(),
                approved_by = @approver,
                validation_report = validation_report || jsonb_build_object(
                    'approvalStatus', 'approved',
                    'approvedByUserId', @approver::text,
                    'approvedAt', now())
            WHERE id = @batch AND academy_id = @academy AND status = 'validated';
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("approver", approverUserId);
            update.Parameters.AddWithValue("batch", batchId);
            update.Parameters.AddWithValue("academy", academyId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                throw new InvalidOperationException("import_batch_approval_conflict");
        }

        await transaction.CommitAsync(cancellationToken);
        return new CurriculumImportApprovalResult(
            batchId, "approved", approverUserId,
            "تم اعتماد دفعة الاستيراد. يمكن الآن تنفيذ الاستيراد إلى مسودات الأكاديمية.");
    }

    public async Task<CurriculumImportResult> ImportAsync(
        string academyId,
        Guid batchId,
        Guid importingUserId,
        CurriculumPackageInspector inspector,
        ContentAuthoringStore authoring,
        PrivateContentAssetStore privateAssets,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || batchId == Guid.Empty || importingUserId == Guid.Empty)
            throw new InvalidOperationException("invalid_import_identity");

        var newlyStoredKeys = new List<string>();
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

            string batchStatus;
            string batchManifestJson;
            string validationReportJson;
            await using (var batchQuery = new NpgsqlCommand("""
                SELECT status, manifest::text, validation_report::text
                FROM public.academy_content_import_batches
                WHERE id = @batch AND academy_id = @academy
                FOR UPDATE;
                """, connection, transaction))
            {
                batchQuery.Parameters.AddWithValue("batch", batchId);
                batchQuery.Parameters.AddWithValue("academy", academyId);
                await using var reader = await batchQuery.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    throw new KeyNotFoundException("import_batch_not_found");
                batchStatus = reader.GetString(0);
                batchManifestJson = reader.GetString(1);
                validationReportJson = reader.GetString(2);
            }

            if (batchStatus != "approved")
                throw new InvalidOperationException("import_batch_not_approved");
            using var batchManifest = JsonDocument.Parse(batchManifestJson);
            using var validationReport = JsonDocument.Parse(validationReportJson);
            if (ReadString(validationReport.RootElement, "malwareScan") != "clean")
                throw new InvalidOperationException("malware_scan_not_complete");
            if (ReadString(validationReport.RootElement, "rightsReview") != "complete")
                throw new InvalidOperationException("rights_review_not_complete");

            var archiveStorageKey = ReadString(batchManifest.RootElement, "archiveStorageKey");
            var expectedArchiveHash = ReadString(batchManifest.RootElement, "archiveSha256");
            if (archiveStorageKey is null || expectedArchiveHash is null
                || !Regex.IsMatch(expectedArchiveHash, "^[a-fA-F0-9]{64}$", RegexOptions.CultureInvariant))
                throw new InvalidDataException("import_archive_manifest_invalid");

            var archivePath = Path.Combine(_quarantineRoot, academyId, $"{batchId:N}.zip");
            EnsureSafePath(archivePath);
            if (!File.Exists(archivePath))
                throw new FileNotFoundException("quarantined_archive_missing");
            var archiveInfo = new FileInfo(archivePath);
            if (archiveInfo.Length <= 0 || archiveInfo.Length > CurriculumPackageInspector.MaximumArchiveBytes)
                throw new InvalidDataException("quarantined_archive_size_invalid");
            var archiveBytes = await File.ReadAllBytesAsync(archivePath, cancellationToken);
            var actualArchiveHash = Convert.ToHexString(SHA256.HashData(archiveBytes)).ToLowerInvariant();
            if (!CryptographicOperations.FixedTimeEquals(
                    Convert.FromHexString(actualArchiveHash),
                    Convert.FromHexString(expectedArchiveHash)))
                throw new InvalidDataException("quarantined_archive_hash_mismatch");

            await using var previewStream = new MemoryStream(archiveBytes, writable: false);
            var preview = await inspector.InspectAsync(previewStream, cancellationToken);
            if (!preview.IsValid || preview.CourseId is null)
                throw new InvalidDataException("curriculum_package_failed_revalidation");
            if (ReadString(batchManifest.RootElement, "courseId") != preview.CourseId)
                throw new InvalidDataException("curriculum_course_identity_changed");

            using var archiveStream = new MemoryStream(archiveBytes, writable: false);
            using var archive = new ZipArchive(archiveStream, ZipArchiveMode.Read, leaveOpen: false);
            var packageEntry = archive.GetEntry("package.json")
                ?? throw new InvalidDataException("package_json_missing");
            var package = await ReadJsonObjectEntryAsync(packageEntry, cancellationToken);
            var conceptLibraries = new List<JsonObject>();
            if (package["conceptLibraryPaths"] is JsonArray conceptPaths)
            {
                foreach (var conceptPathNode in conceptPaths)
                {
                    var conceptPath = NodeString(conceptPathNode);
                    if (conceptPath is null
                        || !Regex.IsMatch(conceptPath, "^concepts/[a-zA-Z0-9_-]{1,80}[.]json$", RegexOptions.CultureInvariant)
                        || archive.GetEntry(conceptPath) is not { } conceptEntry)
                        throw new InvalidDataException("concept_library_missing_or_invalid");
                    var library = await ReadJsonObjectEntryAsync(conceptEntry, cancellationToken);
                    if (NodeString(library["schemaVersion"]) != "1.0.0"
                        || string.IsNullOrWhiteSpace(NodeString(library["libraryId"]))
                        || string.IsNullOrWhiteSpace(NodeString(library["domain"]))
                        || NodeString(library["imagePolicy"]) != "one_primary_image_per_concept_shared_across_locales"
                        || library["items"] is not JsonArray)
                        throw new InvalidDataException("concept_library_schema_invalid");
                    conceptLibraries.Add(library);
                }
            }

            var coursePath = NodeString(package["coursePath"]);
            if (coursePath is null || archive.GetEntry(coursePath) is not { } courseEntry)
                throw new InvalidDataException("course_file_missing");
            var course = await ReadJsonObjectEntryAsync(courseEntry, cancellationToken);

            var levelPathArray = package["levelPaths"] as JsonArray
                ?? throw new InvalidDataException("level_paths_must_be_array");
            var levels = new List<JsonObject>(levelPathArray.Count);
            foreach (var pathNode in levelPathArray)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var levelPath = NodeString(pathNode);
                if (levelPath is null || archive.GetEntry(levelPath) is not { } levelEntry)
                    throw new InvalidDataException("level_file_missing");
                levels.Add(await ReadJsonObjectEntryAsync(levelEntry, cancellationToken));
            }
            if (levels.Count != preview.LevelCount || levels.Count == 0)
                throw new InvalidDataException("curriculum_level_count_mismatch");

            var manifestEntry = archive.GetEntry("media/manifest.json")
                ?? throw new InvalidDataException("media_manifest_missing");
            using var manifestStream = manifestEntry.Open();
            using var mediaManifest = await JsonDocument.ParseAsync(
                manifestStream, cancellationToken: cancellationToken);
            if (!mediaManifest.RootElement.TryGetProperty("assets", out var assetEntries)
                || assetEntries.ValueKind != JsonValueKind.Array)
                throw new InvalidDataException("media_manifest_invalid");

            var stagedItems = new Dictionary<string, (string RelativePath, string Status, string RightsStatus, string? LicenseId, string? Attribution)>(StringComparer.Ordinal);
            await using (var itemQuery = new NpgsqlCommand("""
                SELECT relative_path, status, error_details::text
                FROM public.academy_content_import_items
                WHERE batch_id = @batch;
                """, connection, transaction))
            {
                itemQuery.Parameters.AddWithValue("batch", batchId);
                await using var reader = await itemQuery.ExecuteReaderAsync(cancellationToken);
                while (await reader.ReadAsync(cancellationToken))
                {
                    using var details = JsonDocument.Parse(reader.GetString(2));
                    var assetId = ReadString(details.RootElement, "assetId");
                    if (string.IsNullOrWhiteSpace(assetId)
                        || !stagedItems.TryAdd(assetId, (
                            reader.GetString(0),
                            reader.GetString(1),
                            ReadString(details.RootElement, "rightsStatus") ?? "unknown",
                            ReadString(details.RootElement, "licenseId"),
                            ReadString(details.RootElement, "attribution"))))
                        throw new InvalidDataException("import_item_identity_invalid");
                }
            }

            if (stagedItems.Count != assetEntries.GetArrayLength())
                throw new InvalidDataException("import_item_count_mismatch");

            var importedAssets = new Dictionary<string, ImportedContentAsset>(StringComparer.Ordinal);
            foreach (var asset in assetEntries.EnumerateArray())
            {
                cancellationToken.ThrowIfCancellationRequested();
                var sourceAssetId = ReadString(asset, "assetId");
                var relativePath = ReadString(asset, "relativePath");
                var originalFileName = ReadString(asset, "fileName");
                var kind = ReadString(asset, "kind");
                var mimeType = ReadString(asset, "mimeType");
                var expectedSha = ReadString(asset, "sha256");
                var sizeBytes = ReadInt64(asset, "sizeBytes");
                if (sourceAssetId is null || relativePath is null || originalFileName is null
                    || kind is null || mimeType is null || expectedSha is null || sizeBytes <= 0
                    || !string.Equals(kind, ExpectedAssetKind(mimeType), StringComparison.Ordinal)
                    || !stagedItems.TryGetValue(sourceAssetId, out var item)
                    || item.RelativePath != relativePath
                    || item.Status != "ready"
                    || item.RightsStatus is not ("owned" or "licensed" or "public_domain" or "creative_commons"))
                    throw new InvalidDataException("asset_not_ready_for_import:" + (sourceAssetId ?? "unknown"));

                var rights = asset.TryGetProperty("rights", out var rightsElement)
                    ? rightsElement
                    : default;
                if (rights.ValueKind == JsonValueKind.Object
                    && ReadString(rights, "status") == "rejected")
                    throw new InvalidDataException("asset_rights_rejected:" + sourceAssetId);

                ImportedContentAsset imported;
                await using (var duplicateQuery = new NpgsqlCommand("""
                    SELECT id, asset_key, storage_key, kind, rights_status, malware_scan_status,
                           status, mime_type, size_bytes, sha256
                    FROM public.academy_content_assets
                    WHERE academy_id = @academy AND sha256 = @sha AND status <> 'archived'
                    FOR UPDATE;
                    """, connection, transaction))
                {
                    duplicateQuery.Parameters.AddWithValue("academy", academyId);
                    duplicateQuery.Parameters.AddWithValue("sha", expectedSha);
                    await using var reader = await duplicateQuery.ExecuteReaderAsync(cancellationToken);
                    if (await reader.ReadAsync(cancellationToken))
                    {
                        if (reader.GetString(3) != kind
                            || reader.GetString(4) is not ("owned" or "licensed" or "public_domain" or "creative_commons")
                            || reader.GetString(5) != "clean"
                            || reader.GetString(6) != "ready"
                            || reader.GetString(7) != mimeType
                            || reader.GetInt64(8) != sizeBytes
                            || !CryptographicOperations.FixedTimeEquals(
                                Convert.FromHexString(reader.GetString(9)),
                                Convert.FromHexString(expectedSha)))
                            throw new InvalidOperationException("duplicate_asset_is_not_ready_or_rights_conflict");
                        imported = new ImportedContentAsset(
                            sourceAssetId, reader.GetGuid(0), reader.GetString(1),
                            reader.GetString(2), reader.GetString(3), originalFileName, mimeType,
                            sizeBytes, expectedSha, true, item.RightsStatus,
                            item.LicenseId, item.Attribution);
                    }
                    else
                    {
                        imported = null!;
                    }
                }

                if (imported is null)
                {
                    var assetEntry = archive.GetEntry(relativePath)
                        ?? throw new InvalidDataException("media_asset_missing:" + relativePath);
                    var newAssetId = Guid.NewGuid();
                    await using var assetInput = assetEntry.Open();
                    var stored = await privateAssets.SaveAsync(
                        assetInput, academyId, newAssetId, originalFileName,
                        mimeType, sizeBytes, cancellationToken);
                    if (!CryptographicOperations.FixedTimeEquals(
                            Convert.FromHexString(stored.Sha256),
                            Convert.FromHexString(expectedSha)))
                    {
                        privateAssets.Delete(stored.StorageKey);
                        throw new InvalidDataException("asset_sha256_changed_during_import:" + sourceAssetId);
                    }
                    newlyStoredKeys.Add(stored.StorageKey);
                    imported = new ImportedContentAsset(
                        sourceAssetId, newAssetId, newAssetId.ToString("N"),
                        stored.StorageKey, stored.Kind, originalFileName,
                        stored.ContentType, stored.SizeBytes, stored.Sha256,
                        false, item.RightsStatus, item.LicenseId, item.Attribution);
                }
                if (!importedAssets.TryAdd(sourceAssetId, imported))
                    throw new InvalidDataException("duplicate_asset_id_in_manifest");
            }

            var importedConcepts = new List<ImportedConcept>();
            var seenConceptKeys = new HashSet<string>(StringComparer.Ordinal);
            foreach (var library in conceptLibraries)
            {
                var domain = NodeString(library["domain"])?.Trim();
                var libraryId = NodeString(library["libraryId"])?.Trim();
                if (string.IsNullOrWhiteSpace(domain) || domain.Length > 100
                    || string.IsNullOrWhiteSpace(libraryId) || libraryId.Length > 128
                    || library["items"] is not JsonArray conceptItems)
                    throw new InvalidDataException("concept_library_metadata_invalid");

                foreach (var item in conceptItems.OfType<JsonObject>())
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    var conceptKey = NodeString(item["conceptId"])?.Trim();
                    var imageSourceAssetId = NodeString(item["imageAssetId"])?.Trim();
                    if (conceptKey is null
                        || !Regex.IsMatch(conceptKey, "^[a-zA-Z0-9][a-zA-Z0-9_-]{1,79}$", RegexOptions.CultureInvariant)
                        || !seenConceptKeys.Add(conceptKey)
                        || imageSourceAssetId is null
                        || !importedAssets.TryGetValue(imageSourceAssetId, out var primaryImage)
                        || primaryImage.Kind != "image")
                        throw new InvalidDataException("concept_identity_or_primary_image_invalid");

                    if (item["lexicalEntries"] is not JsonArray lexicalArray || lexicalArray.Count == 0)
                        throw new InvalidDataException("concept_lexical_entries_missing");

                    var lexicalEntries = new List<ImportedVocabularyEntry>();
                    var seenEntryKeys = new HashSet<string>(StringComparer.Ordinal);
                    var seenLocaleLemmas = new HashSet<string>(StringComparer.Ordinal);
                    var audioAssetIds = new HashSet<Guid>();
                    foreach (var lexical in lexicalArray.OfType<JsonObject>())
                    {
                        var entryKey = NodeString(lexical["entryId"])?.Trim();
                        var locale = NodeString(lexical["locale"])?.Trim();
                        var lemma = NodeString(lexical["lemma"])?.Trim();
                        if (entryKey is null || entryKey.Length is < 3 or > 128
                            || !Regex.IsMatch(entryKey, "^[a-zA-Z0-9][a-zA-Z0-9_-]{2,127}$", RegexOptions.CultureInvariant)
                            || locale is null || locale.Length is < 2 or > 35
                            || lemma is null || lemma.Length is < 1 or > 300
                            || !seenEntryKeys.Add(entryKey)
                            || !seenLocaleLemmas.Add(locale + "\u001f" + lemma))
                            throw new InvalidDataException("concept_lexical_entry_invalid_or_duplicate");

                        Guid? pronunciationAssetId = null;
                        var pronunciationSourceId = NodeString(lexical["pronunciationAssetId"]);
                        if (!string.IsNullOrWhiteSpace(pronunciationSourceId))
                        {
                            if (!importedAssets.TryGetValue(pronunciationSourceId, out var pronunciation)
                                || pronunciation.Kind != "audio")
                                throw new InvalidDataException("concept_pronunciation_asset_invalid");
                            pronunciationAssetId = pronunciation.Id;
                            audioAssetIds.Add(pronunciation.Id);
                        }

                        var definitions = lexical["definitions"] is JsonObject definitionObject
                            ? (JsonObject)definitionObject.DeepClone()
                            : new JsonObject();
                        var grammatical = lexical["grammaticalFeatures"] is JsonObject grammaticalObject
                            ? (JsonObject)grammaticalObject.DeepClone()
                            : new JsonObject();
                        var variants = lexical["variants"] is JsonArray variantArray
                            ? (JsonArray)variantArray.DeepClone()
                            : new JsonArray();
                        var entryMetadata = new JsonObject();
                        if (lexical["synonyms"] is JsonArray synonyms)
                            entryMetadata["synonyms"] = synonyms.DeepClone();
                        if (lexical["exampleSentenceIds"] is JsonArray examples)
                            entryMetadata["exampleSentenceIds"] = examples.DeepClone();

                        lexicalEntries.Add(new ImportedVocabularyEntry(
                            entryKey,
                            locale,
                            lemma,
                            NodeString(lexical["transliteration"]),
                            NodeString(lexical["ipa"]),
                            NodeString(lexical["partOfSpeech"]),
                            grammatical,
                            definitions,
                            pronunciationAssetId,
                            variants,
                            entryMetadata));
                    }

                    if (lexicalEntries.Count == 0)
                        throw new InvalidDataException("concept_lexical_entries_invalid");

                    var conceptMetadata = new JsonObject
                    {
                        ["libraryId"] = libraryId,
                        ["tags"] = item["tags"] is JsonArray tags ? tags.DeepClone() : new JsonArray(),
                        ["sourceImageAssetId"] = imageSourceAssetId
                    };
                    importedConcepts.Add(new ImportedConcept(
                        Guid.NewGuid(),
                        conceptKey,
                        domain,
                        NodeString(item["categoryId"]) ?? NodeString(library["categoryId"]),
                        conceptMetadata,
                        primaryImage.Id,
                        audioAssetIds.ToArray(),
                        lexicalEntries));
                }
            }

            RewriteAssetReferences(course, importedAssets);
            foreach (var level in levels)
                RewriteAssetReferences(level, importedAssets);

            var courseId = preview.CourseId;
            if (NodeString(course["id"]) != courseId)
                throw new InvalidDataException("course_identity_mismatch");
            var courseDocumentId = Guid.NewGuid();
            var levelDocumentIds = levels.ToDictionary(
                level => NodeString(level["id"]) ?? throw new InvalidDataException("level_identity_missing"),
                _ => Guid.NewGuid(),
                StringComparer.Ordinal);

            var documentAssetLinks = new List<ImportDocumentAssetLink>();
            documentAssetLinks.AddRange(CollectDocumentAssetLinks(courseDocumentId, course));
            foreach (var level in levels)
            {
                var levelId = NodeString(level["id"])!;
                documentAssetLinks.AddRange(CollectDocumentAssetLinks(levelDocumentIds[levelId], level));
            }
            // The concept vocabulary is part of this curriculum package. Linking
            // its shared illustrations and pronunciation examples to the course
            // document lets the same enrollment/teacher permissions protect them.
            foreach (var concept in importedConcepts)
            {
                documentAssetLinks.Add(new ImportDocumentAssetLink(
                    courseDocumentId, concept.PrimaryImageAssetId,
                    "concept:" + concept.Key, "inline_image", 0));
                var audioIndex = 0;
                foreach (var audioAssetId in concept.AudioAssetIds)
                    documentAssetLinks.Add(new ImportDocumentAssetLink(
                        courseDocumentId, audioAssetId,
                        "concept:" + concept.Key + ":audio:" + audioIndex,
                        "audio", audioIndex++));
            }

            var contentResult = await authoring.ImportCoursePackageAsync(
                academyId, course, levels, importingUserId,
                async commitToken =>
                {
                    foreach (var imported in importedAssets.Values.Where(item => !item.ReusedExisting))
                    {
                        await using var insertAsset = new NpgsqlCommand("""
                            INSERT INTO public.academy_content_assets
                                (id, asset_key, tenant_scope, academy_id, owner_user_id, kind,
                                 original_file_name, mime_type, size_bytes, sha256, storage_provider,
                                 storage_key, source_provider, source_object_id, source_file_name,
                                 locale, media_metadata, rights_status, license_id, attribution,
                                 malware_scan_status, processing_status, status)
                            VALUES
                                (@id, @asset_key, 'academy', @academy, @owner, @kind,
                                 @file_name, @mime, @size, @sha, 'private_local',
                                 @storage_key, @source_provider, @source_object_id, @source_file_name,
                                 @locale, @metadata, @rights, @license, @attribution,
                                 'clean', 'ready', 'ready');
                            """, connection, transaction);
                        insertAsset.Parameters.AddWithValue("id", imported.Id);
                        insertAsset.Parameters.AddWithValue("asset_key", imported.AssetKey);
                        insertAsset.Parameters.AddWithValue("academy", academyId);
                        insertAsset.Parameters.AddWithValue("owner", importingUserId);
                        insertAsset.Parameters.AddWithValue("kind", imported.Kind);
                        insertAsset.Parameters.AddWithValue("file_name", imported.FileName);
                        insertAsset.Parameters.AddWithValue("mime", imported.MimeType);
                        insertAsset.Parameters.AddWithValue("size", imported.SizeBytes);
                        insertAsset.Parameters.AddWithValue("sha", imported.Sha256);
                        insertAsset.Parameters.AddWithValue("storage_key", imported.StorageKey);
                        var manifestAsset = assetEntries.EnumerateArray()
                            .First(item => ReadString(item, "assetId") == imported.SourceAssetId);
                        var source = manifestAsset.TryGetProperty("source", out var sourceElement)
                            ? sourceElement
                            : default;
                        insertAsset.Parameters.AddWithValue("source_provider",
                            NormalizeAssetSource(ReadString(source, "provider")));
                        insertAsset.Parameters.Add("source_object_id", NpgsqlDbType.Text).Value =
                            (object?)ReadString(source, "externalObjectId") ?? DBNull.Value;
                        insertAsset.Parameters.Add("source_file_name", NpgsqlDbType.Text).Value =
                            (object?)ReadString(source, "externalFileName") ?? DBNull.Value;
                        insertAsset.Parameters.Add("locale", NpgsqlDbType.Varchar).Value =
                            (object?)ReadString(manifestAsset, "locale") ?? DBNull.Value;
                        insertAsset.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                            new JsonObject
                            {
                                ["sourceAssetId"] = imported.SourceAssetId,
                                ["extension"] = Path.GetExtension(imported.FileName).ToLowerInvariant(),
                                ["importBatchId"] = batchId.ToString("D")
                            }.ToJsonString();
                        insertAsset.Parameters.AddWithValue("rights", imported.RightsStatus);
                        insertAsset.Parameters.Add("license", NpgsqlDbType.Text).Value =
                            (object?)imported.LicenseId ?? DBNull.Value;
                        insertAsset.Parameters.Add("attribution", NpgsqlDbType.Text).Value =
                            (object?)imported.Attribution ?? DBNull.Value;
                        await insertAsset.ExecuteNonQueryAsync(commitToken);
                    }

                    await InsertContentDocumentAsync(
                        connection, transaction, courseDocumentId, academyId, "course",
                        courseId, courseId, null, course, importingUserId, commitToken);
                    foreach (var level in levels)
                    {
                        var levelId = NodeString(level["id"])!;
                        await InsertContentDocumentAsync(
                            connection, transaction, levelDocumentIds[levelId], academyId, "level",
                            levelId, courseId, courseDocumentId, level, importingUserId, commitToken);
                    }

                    foreach (var link in documentAssetLinks.Distinct())
                    {
                        await using var insertLink = new NpgsqlCommand("""
                            INSERT INTO public.academy_content_document_assets
                                (id, content_document_id, asset_id, block_id, role, order_index)
                            VALUES (@id, @document, @asset, @block, @role, @order)
                            ON CONFLICT (content_document_id, asset_id, role, block_id) DO NOTHING;
                            """, connection, transaction);
                        insertLink.Parameters.AddWithValue("id", Guid.NewGuid());
                        insertLink.Parameters.AddWithValue("document", link.DocumentId);
                        insertLink.Parameters.AddWithValue("asset", link.AssetId);
                        insertLink.Parameters.Add("block", NpgsqlDbType.Text).Value =
                            (object?)link.BlockId ?? DBNull.Value;
                        insertLink.Parameters.AddWithValue("role", link.Role);
                        insertLink.Parameters.AddWithValue("order", link.Order);
                        await insertLink.ExecuteNonQueryAsync(commitToken);
                    }

                    foreach (var concept in importedConcepts)
                    {
                        await using (var insertConcept = new NpgsqlCommand("""
                            INSERT INTO public.academy_learning_concepts
                                (id, concept_key, tenant_scope, academy_id, domain, category_id,
                                 metadata, status, created_by)
                            VALUES
                                (@id, @key, 'academy', @academy, @domain, @category,
                                 @metadata, 'draft', @actor);
                            """, connection, transaction))
                        {
                            insertConcept.Parameters.AddWithValue("id", concept.Id);
                            insertConcept.Parameters.AddWithValue("key", concept.Key);
                            insertConcept.Parameters.AddWithValue("academy", academyId);
                            insertConcept.Parameters.AddWithValue("domain", concept.Domain);
                            insertConcept.Parameters.Add("category", NpgsqlDbType.Text).Value =
                                (object?)concept.CategoryId ?? DBNull.Value;
                            insertConcept.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                                concept.Metadata.ToJsonString();
                            insertConcept.Parameters.AddWithValue("actor", importingUserId);
                            await insertConcept.ExecuteNonQueryAsync(commitToken);
                        }

                        await using (var insertPrimaryImage = new NpgsqlCommand("""
                            INSERT INTO public.academy_concept_assets
                                (concept_id, asset_id, role, order_index)
                            VALUES (@concept, @asset, 'primary_image', 0);
                            """, connection, transaction))
                        {
                            insertPrimaryImage.Parameters.AddWithValue("concept", concept.Id);
                            insertPrimaryImage.Parameters.AddWithValue("asset", concept.PrimaryImageAssetId);
                            await insertPrimaryImage.ExecuteNonQueryAsync(commitToken);
                        }

                        var audioOrder = 0;
                        foreach (var audioAssetId in concept.AudioAssetIds)
                        {
                            await using var insertAudio = new NpgsqlCommand("""
                                INSERT INTO public.academy_concept_assets
                                    (concept_id, asset_id, role, order_index)
                                VALUES (@concept, @asset, 'audio_example', @order)
                                ON CONFLICT (concept_id, asset_id, role) DO NOTHING;
                                """, connection, transaction);
                            insertAudio.Parameters.AddWithValue("concept", concept.Id);
                            insertAudio.Parameters.AddWithValue("asset", audioAssetId);
                            insertAudio.Parameters.AddWithValue("order", audioOrder++);
                            await insertAudio.ExecuteNonQueryAsync(commitToken);
                        }

                        foreach (var entry in concept.LexicalEntries)
                        {
                            await using var insertEntry = new NpgsqlCommand("""
                                INSERT INTO public.academy_vocabulary_entries
                                    (id, entry_key, concept_id, locale, lemma, transliteration,
                                     ipa, part_of_speech, grammatical_features, definitions,
                                     pronunciation_asset_id, variants, status, metadata)
                                VALUES
                                    (@id, @entry_key, @concept, @locale, @lemma, @transliteration,
                                     @ipa, @part_of_speech, @grammatical, @definitions,
                                     @pronunciation, @variants, 'draft', @metadata);
                                """, connection, transaction);
                            insertEntry.Parameters.AddWithValue("id", Guid.NewGuid());
                            insertEntry.Parameters.AddWithValue("entry_key", entry.EntryKey);
                            insertEntry.Parameters.AddWithValue("concept", concept.Id);
                            insertEntry.Parameters.AddWithValue("locale", entry.Locale);
                            insertEntry.Parameters.AddWithValue("lemma", entry.Lemma);
                            insertEntry.Parameters.Add("transliteration", NpgsqlDbType.Text).Value =
                                (object?)entry.Transliteration ?? DBNull.Value;
                            insertEntry.Parameters.Add("ipa", NpgsqlDbType.Text).Value =
                                (object?)entry.Ipa ?? DBNull.Value;
                            insertEntry.Parameters.Add("part_of_speech", NpgsqlDbType.Text).Value =
                                (object?)entry.PartOfSpeech ?? DBNull.Value;
                            insertEntry.Parameters.Add("grammatical", NpgsqlDbType.Jsonb).Value =
                                entry.GrammaticalFeatures.ToJsonString();
                            insertEntry.Parameters.Add("definitions", NpgsqlDbType.Jsonb).Value =
                                entry.Definitions.ToJsonString();
                            insertEntry.Parameters.Add("pronunciation", NpgsqlDbType.Uuid).Value =
                                (object?)entry.PronunciationAssetId ?? DBNull.Value;
                            insertEntry.Parameters.Add("variants", NpgsqlDbType.Jsonb).Value =
                                entry.Variants.ToJsonString();
                            insertEntry.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                                entry.Metadata.ToJsonString();
                            await insertEntry.ExecuteNonQueryAsync(commitToken);
                        }

                        await using (var linkConceptToCourse = new NpgsqlCommand("""
                            INSERT INTO public.academy_content_document_concepts
                                (id, content_document_id, concept_id, role, order_index)
                            VALUES (@id, @document, @concept, 'vocabulary', @order)
                            ON CONFLICT (content_document_id, concept_id, role) DO NOTHING;
                            """, connection, transaction))
                        {
                            linkConceptToCourse.Parameters.AddWithValue("id", Guid.NewGuid());
                            linkConceptToCourse.Parameters.AddWithValue("document", courseDocumentId);
                            linkConceptToCourse.Parameters.AddWithValue("concept", concept.Id);
                            linkConceptToCourse.Parameters.AddWithValue("order", importedConcepts.IndexOf(concept));
                            await linkConceptToCourse.ExecuteNonQueryAsync(commitToken);
                        }
                    }

                    foreach (var imported in importedAssets.Values)
                    {
                        await using var updateItem = new NpgsqlCommand("""
                            UPDATE public.academy_content_import_items
                            SET asset_id = @asset_id, status = 'imported', error_code = NULL
                            WHERE batch_id = @batch
                              AND error_details->>'assetId' = @source_asset_id
                              AND status = 'ready';
                            """, connection, transaction);
                        updateItem.Parameters.AddWithValue("asset_id", imported.Id);
                        updateItem.Parameters.AddWithValue("batch", batchId);
                        updateItem.Parameters.AddWithValue("source_asset_id", imported.SourceAssetId);
                        if (await updateItem.ExecuteNonQueryAsync(commitToken) != 1)
                            throw new InvalidDataException("import_item_finalization_conflict");
                    }

                    await using (var updateBatch = new NpgsqlCommand("""
                        UPDATE public.academy_content_import_batches
                        SET status = 'imported',
                            imported_at = now(),
                            manifest = manifest || jsonb_build_object(
                                'importedCourseDocumentId', @course_document_id,
                                'importedLevelCount', @level_count,
                                'importedAssetCount', @asset_count,
                                'importedConceptCount', @concept_count)
                        WHERE id = @batch AND academy_id = @academy AND status = 'approved';
                        """, connection, transaction))
                    {
                        updateBatch.Parameters.AddWithValue("course_document_id", courseDocumentId);
                        updateBatch.Parameters.AddWithValue("level_count", levels.Count);
                        updateBatch.Parameters.AddWithValue("asset_count", importedAssets.Count);
                        updateBatch.Parameters.AddWithValue("concept_count", importedConcepts.Count);
                        updateBatch.Parameters.AddWithValue("batch", batchId);
                        updateBatch.Parameters.AddWithValue("academy", academyId);
                        if (await updateBatch.ExecuteNonQueryAsync(commitToken) != 1)
                            throw new InvalidDataException("import_batch_state_conflict");
                    }

                    await transaction.CommitAsync(commitToken);
                },
                cancellationToken);

            if (!contentResult.Success)
                throw new InvalidOperationException(contentResult.Error ?? "curriculum_file_projection_failed");

            return new CurriculumImportResult(
                batchId, courseId, levels.Count, importedAssets.Count, importedConcepts.Count,
                importedAssets.Values.Count(asset => asset.ReusedExisting),
                "تم استيراد المنهج ومكتبة المفاهيم كمسودات خاصة. يلزم إكمال المراجعة والموافقة قبل النشر.");
        }
        catch
        {
            foreach (var storageKey in newlyStoredKeys)
            {
                try { privateAssets.Delete(storageKey); }
                catch { /* Preserve the original import failure; orphan cleanup can reconcile later. */ }
            }
            throw;
        }
    }

    public async Task SyncCoursePublicationAsync(
        string academyId,
        string courseId,
        bool published,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId))
            throw new InvalidOperationException("invalid_course_identity");

        var status = published ? "published" : "draft";
        var visibility = published ? "public" : "private";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var updateDocuments = new NpgsqlCommand("""
            UPDATE public.academy_content_documents
            SET status = @status,
                visibility = @visibility,
                published_at = CASE WHEN @published THEN COALESCE(published_at, now()) ELSE NULL END,
                updated_at = now()
            WHERE academy_id = @academy
              AND document_type = 'course'
              AND document_key = @course;
            """, connection, transaction))
        {
            updateDocuments.Parameters.AddWithValue("status", status);
            updateDocuments.Parameters.AddWithValue("visibility", visibility);
            updateDocuments.Parameters.AddWithValue("published", published);
            updateDocuments.Parameters.AddWithValue("academy", academyId);
            updateDocuments.Parameters.AddWithValue("course", courseId);
            await updateDocuments.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var updateConcepts = new NpgsqlCommand("""
            UPDATE public.academy_learning_concepts concept
            SET status = @status, updated_at = now()
            FROM public.academy_content_document_concepts link
            JOIN public.academy_content_documents document
              ON document.id = link.content_document_id
            WHERE link.concept_id = concept.id
              AND document.academy_id = @academy
              AND document.document_type = 'course'
              AND document.document_key = @course
              AND concept.academy_id = @academy;
            """, connection, transaction))
        {
            updateConcepts.Parameters.AddWithValue("status", status);
            updateConcepts.Parameters.AddWithValue("academy", academyId);
            updateConcepts.Parameters.AddWithValue("course", courseId);
            await updateConcepts.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var updateEntries = new NpgsqlCommand("""
            UPDATE public.academy_vocabulary_entries entry
            SET status = @status, updated_at = now()
            FROM public.academy_learning_concepts concept
            JOIN public.academy_content_document_concepts link
              ON link.concept_id = concept.id
            JOIN public.academy_content_documents document
              ON document.id = link.content_document_id
            WHERE entry.concept_id = concept.id
              AND document.academy_id = @academy
              AND document.document_type = 'course'
              AND document.document_key = @course
              AND concept.academy_id = @academy;
            """, connection, transaction))
        {
            updateEntries.Parameters.AddWithValue("status", status);
            updateEntries.Parameters.AddWithValue("academy", academyId);
            updateEntries.Parameters.AddWithValue("course", courseId);
            await updateEntries.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
    }

    /// <summary>
    /// Mirrors the level review decision into the imported-content document
    /// registry used by the private asset authorization policy. Legacy
    /// file-backed courses without an imported PostgreSQL level row are left
    /// untouched; imported levels must change publication state in both stores.
    /// </summary>
    public async Task<int> SyncLevelPublicationAsync(
        string academyId,
        string courseId,
        string levelId,
        bool published,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId) || !SafeId.IsMatch(levelId))
            throw new InvalidOperationException("invalid_level_identity");

        var status = published ? "published" : "draft";
        var visibility = published ? "public" : "private";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        int updated;
        await using (var command = new NpgsqlCommand("""
            UPDATE public.academy_content_documents
            SET status = @status,
                visibility = @visibility,
                published_at = CASE WHEN @published THEN COALESCE(published_at, now()) ELSE NULL END,
                updated_at = now()
            WHERE academy_id = @academy
              AND course_id = @course
              AND document_type = 'level'
              AND document_key = @level;
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("status", status);
            command.Parameters.AddWithValue("visibility", visibility);
            command.Parameters.AddWithValue("published", published);
            command.Parameters.AddWithValue("academy", academyId);
            command.Parameters.AddWithValue("course", courseId);
            command.Parameters.AddWithValue("level", levelId);
            updated = await command.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
        return updated;
    }

    public async Task<JsonArray> ListCourseConceptsAsync(
        string academyId,
        string courseId,
        IReadOnlyCollection<string> visibleLocales,
        bool includeDrafts,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId))
            throw new InvalidOperationException("invalid_course_identity");

        var locales = visibleLocales
            .Where(locale => !string.IsNullOrWhiteSpace(locale) && locale.Length <= 35)
            .Select(locale => locale.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(12)
            .ToArray();
        if (locales.Length == 0)
            return new JsonArray();

        var concepts = new JsonArray();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var command = new NpgsqlCommand("""
            SELECT concept.id, concept.concept_key, concept.domain, concept.category_id,
                   concept.metadata::text, primary_asset.asset_id
            FROM public.academy_content_document_concepts link
            JOIN public.academy_content_documents document
              ON document.id = link.content_document_id
             AND document.document_type = 'course'
             AND document.academy_id = @academy
             AND document.document_key = @course
            JOIN public.academy_learning_concepts concept
              ON concept.id = link.concept_id
             AND concept.tenant_scope = 'academy'
             AND concept.academy_id = @academy
            LEFT JOIN public.academy_concept_assets primary_asset
              ON primary_asset.concept_id = concept.id
             AND primary_asset.role = 'primary_image'
            WHERE link.role = 'vocabulary'
              AND (@include_drafts = true OR concept.status = 'published')
            ORDER BY link.order_index, concept.concept_key;
            """, connection))
        {
            command.Parameters.AddWithValue("academy", academyId);
            command.Parameters.AddWithValue("course", courseId);
            command.Parameters.AddWithValue("include_drafts", includeDrafts);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            var conceptRows = new List<(Guid Id, string Key, string Domain, string? Category, string Metadata, Guid? Image)>();
            while (await reader.ReadAsync(cancellationToken))
            {
                conceptRows.Add((
                    reader.GetGuid(0),
                    reader.GetString(1),
                    reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetString(3),
                    reader.GetString(4),
                    reader.IsDBNull(5) ? null : reader.GetGuid(5)));
            }
            await reader.CloseAsync();

            foreach (var concept in conceptRows)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var entries = new JsonArray();
                await using (var entryQuery = new NpgsqlCommand("""
                    SELECT id, entry_key, locale, lemma, transliteration, ipa, part_of_speech,
                           grammatical_features::text, definitions::text, pronunciation_asset_id,
                           variants::text, metadata::text, status
                    FROM public.academy_vocabulary_entries
                    WHERE concept_id = @concept
                      AND locale = ANY(@locales)
                      AND (@include_drafts = true OR status = 'published')
                    ORDER BY locale, lemma;
                    """, connection))
                {
                    entryQuery.Parameters.AddWithValue("concept", concept.Id);
                    entryQuery.Parameters.AddWithValue("locales", locales);
                    entryQuery.Parameters.AddWithValue("include_drafts", includeDrafts);
                    await using var entryReader = await entryQuery.ExecuteReaderAsync(cancellationToken);
                    while (await entryReader.ReadAsync(cancellationToken))
                    {
                        var metadata = JsonNode.Parse(entryReader.GetString(11)) as JsonObject
                            ?? new JsonObject();
                        entries.Add(new JsonObject
                        {
                            ["id"] = entryReader.GetGuid(0).ToString("D"),
                            ["entryId"] = entryReader.GetString(1),
                            ["locale"] = entryReader.GetString(2),
                            ["lemma"] = entryReader.GetString(3),
                            ["transliteration"] = entryReader.IsDBNull(4) ? null : entryReader.GetString(4),
                            ["ipa"] = entryReader.IsDBNull(5) ? null : entryReader.GetString(5),
                            ["partOfSpeech"] = entryReader.IsDBNull(6) ? null : entryReader.GetString(6),
                            ["grammaticalFeatures"] = JsonNode.Parse(entryReader.GetString(7)),
                            ["definitions"] = JsonNode.Parse(entryReader.GetString(8)),
                            ["pronunciationAssetId"] = entryReader.IsDBNull(9)
                                ? null
                                : entryReader.GetGuid(9).ToString("D"),
                            ["variants"] = JsonNode.Parse(entryReader.GetString(10)),
                            ["synonyms"] = metadata["synonyms"]?.DeepClone(),
                            ["exampleSentenceIds"] = metadata["exampleSentenceIds"]?.DeepClone(),
                            ["status"] = entryReader.GetString(12)
                        });
                    }
                }

                concepts.Add(new JsonObject
                {
                    ["id"] = concept.Id.ToString("D"),
                    ["conceptId"] = concept.Key,
                    ["domain"] = concept.Domain,
                    ["categoryId"] = concept.Category,
                    ["metadata"] = JsonNode.Parse(concept.Metadata),
                    ["imageAssetId"] = concept.Image?.ToString("D"),
                    ["entries"] = entries
                });
            }
        }
        return concepts;
    }

    public async Task<JsonObject> GetVocabularyProgressAsync(
        Guid userId,
        Guid conceptId,
        string locale,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (userId == Guid.Empty || conceptId == Guid.Empty
            || string.IsNullOrWhiteSpace(locale) || locale.Length > 35)
            throw new InvalidOperationException("invalid_vocabulary_progress_identity");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT status, review_count, last_seen_at, mastered_at, updated_at
            FROM public.academy_vocabulary_progress
            WHERE user_id = @user AND concept_id = @concept AND locale = @locale;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("concept", conceptId);
        command.Parameters.AddWithValue("locale", locale);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            return new JsonObject
            {
                ["conceptId"] = conceptId.ToString("D"),
                ["locale"] = locale,
                ["status"] = "unseen",
                ["reviewCount"] = 0
            };
        }
        return new JsonObject
        {
            ["conceptId"] = conceptId.ToString("D"),
            ["locale"] = locale,
            ["status"] = reader.GetString(0),
            ["reviewCount"] = reader.GetInt32(1),
            ["lastSeenAt"] = reader.IsDBNull(2) ? null : reader.GetFieldValue<DateTimeOffset>(2).ToString("O"),
            ["masteredAt"] = reader.IsDBNull(3) ? null : reader.GetFieldValue<DateTimeOffset>(3).ToString("O"),
            ["updatedAt"] = reader.GetFieldValue<DateTimeOffset>(4).ToString("O")
        };
    }

    public async Task<JsonObject> SaveVocabularyProgressAsync(
        Guid userId,
        string academyId,
        string courseId,
        Guid conceptId,
        string locale,
        string status,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (userId == Guid.Empty || conceptId == Guid.Empty
            || !SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId)
            || string.IsNullOrWhiteSpace(locale) || locale.Length > 35)
            throw new InvalidOperationException("invalid_vocabulary_progress_identity");
        if (status is not ("unseen" or "learning" or "reviewing" or "mastered"))
            throw new InvalidOperationException("invalid_vocabulary_progress_status");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var verify = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM public.academy_content_document_concepts link
                JOIN public.academy_content_documents document
                  ON document.id = link.content_document_id
                JOIN public.academy_learning_concepts concept
                  ON concept.id = link.concept_id
                WHERE link.concept_id = @concept
                  AND link.role = 'vocabulary'
                  AND document.academy_id = @academy
                  AND document.document_type = 'course'
                  AND document.document_key = @course
                  AND concept.academy_id = @academy
            );
            """, connection))
        {
            verify.Parameters.AddWithValue("concept", conceptId);
            verify.Parameters.AddWithValue("academy", academyId);
            verify.Parameters.AddWithValue("course", courseId);
            if (!(bool)(await verify.ExecuteScalarAsync(cancellationToken) ?? false))
                throw new KeyNotFoundException("vocabulary_concept_not_in_course");
        }

        await using var upsert = new NpgsqlCommand("""
            INSERT INTO public.academy_vocabulary_progress
                (id, user_id, concept_id, locale, status, review_count,
                 last_seen_at, mastered_at, updated_at)
            VALUES
                (@id, @user, @concept, @locale, @status,
                 CASE WHEN @status = 'reviewing' THEN 1 ELSE 0 END,
                 now(), CASE WHEN @status = 'mastered' THEN now() ELSE NULL END, now())
            ON CONFLICT (user_id, concept_id, locale)
            DO UPDATE SET
                status = EXCLUDED.status,
                review_count = public.academy_vocabulary_progress.review_count
                    + CASE WHEN EXCLUDED.status = 'reviewing' THEN 1 ELSE 0 END,
                last_seen_at = now(),
                mastered_at = CASE
                    WHEN EXCLUDED.status = 'mastered'
                        THEN COALESCE(public.academy_vocabulary_progress.mastered_at, now())
                    ELSE NULL
                END,
                updated_at = now()
            RETURNING status, review_count, last_seen_at, mastered_at, updated_at;
            """, connection);
        upsert.Parameters.AddWithValue("id", Guid.NewGuid());
        upsert.Parameters.AddWithValue("user", userId);
        upsert.Parameters.AddWithValue("concept", conceptId);
        upsert.Parameters.AddWithValue("locale", locale);
        upsert.Parameters.AddWithValue("status", status);
        await using var reader = await upsert.ExecuteReaderAsync(cancellationToken);
        await reader.ReadAsync(cancellationToken);
        return new JsonObject
        {
            ["conceptId"] = conceptId.ToString("D"),
            ["locale"] = locale,
            ["status"] = reader.GetString(0),
            ["reviewCount"] = reader.GetInt32(1),
            ["lastSeenAt"] = reader.GetFieldValue<DateTimeOffset>(2).ToString("O"),
            ["masteredAt"] = reader.IsDBNull(3) ? null : reader.GetFieldValue<DateTimeOffset>(3).ToString("O"),
            ["updatedAt"] = reader.GetFieldValue<DateTimeOffset>(4).ToString("O")
        };
    }

    public async Task<JsonArray> ListRecentBatchesAsync(
        string academyId,
        int take,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");
        if (!SafeId.IsMatch(academyId))
            throw new InvalidOperationException("invalid_academy_id");
        take = Math.Clamp(take, 1, 50);

        var batches = new JsonArray();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, status, manifest::text, validation_report::text, created_at, imported_at
            FROM public.academy_content_import_batches
            WHERE academy_id = @academy
            ORDER BY created_at DESC
            LIMIT @take;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("take", take);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var manifest = JsonDocument.Parse(reader.GetString(2));
            using var report = JsonDocument.Parse(reader.GetString(3));
            batches.Add(new JsonObject
            {
                ["batchId"] = reader.GetGuid(0).ToString("D"),
                ["status"] = reader.GetString(1),
                ["packageId"] = ReadString(manifest.RootElement, "packageId"),
                ["courseId"] = ReadString(manifest.RootElement, "courseId"),
                ["courseTitle"] = ReadString(manifest.RootElement, "courseTitle"),
                ["assetCount"] = ReadInt64(manifest.RootElement, "assetCount"),
                ["malwareScan"] = ReadString(report.RootElement, "malwareScan") ?? "pending",
                ["rightsReview"] = ReadString(report.RootElement, "rightsReview") ?? "pending",
                ["createdAt"] = reader.GetFieldValue<DateTimeOffset>(4).ToString("O"),
                ["importedAt"] = reader.IsDBNull(5)
                    ? null
                    : reader.GetFieldValue<DateTimeOffset>(5).ToString("O")
            });
        }
        return batches;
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

    private sealed record ImportedContentAsset(
        string SourceAssetId, Guid Id, string AssetKey, string StorageKey,
        string Kind, string FileName, string MimeType, long SizeBytes, string Sha256,
        bool ReusedExisting, string RightsStatus, string? LicenseId, string? Attribution);

    private sealed record ImportedVocabularyEntry(
        string EntryKey, string Locale, string Lemma, string? Transliteration,
        string? Ipa, string? PartOfSpeech, JsonObject GrammaticalFeatures,
        JsonObject Definitions, Guid? PronunciationAssetId, JsonArray Variants,
        JsonObject Metadata);

    private sealed record ImportedConcept(
        Guid Id, string Key, string Domain, string? CategoryId, JsonObject Metadata,
        Guid PrimaryImageAssetId, IReadOnlyList<Guid> AudioAssetIds,
        IReadOnlyList<ImportedVocabularyEntry> LexicalEntries);


    private sealed record ImportDocumentAssetLink(
        Guid DocumentId, Guid AssetId, string? BlockId, string Role, int Order);

    private static async Task<JsonObject> ReadJsonObjectEntryAsync(
        ZipArchiveEntry entry, CancellationToken cancellationToken)
    {
        if (entry.Length <= 0 || entry.Length > CurriculumPackageInspector.MaximumJsonBytes)
            throw new InvalidDataException("curriculum_json_size_out_of_range");
        await using var input = entry.Open();
        using var buffer = new MemoryStream((int)entry.Length);
        var chunk = new byte[64 * 1024];
        while (true)
        {
            var read = await input.ReadAsync(chunk.AsMemory(), cancellationToken);
            if (read == 0) break;
            if (buffer.Length + read > CurriculumPackageInspector.MaximumJsonBytes)
                throw new InvalidDataException("curriculum_json_expanded_size_exceeded");
            await buffer.WriteAsync(chunk.AsMemory(0, read), cancellationToken);
        }
        if (buffer.Length != entry.Length)
            throw new InvalidDataException("curriculum_json_length_mismatch");
        return JsonNode.Parse(buffer.ToArray()) as JsonObject
            ?? throw new InvalidDataException("curriculum_json_must_be_object");
    }

    private static string? NodeString(JsonNode? value)
    {
        try { return value?.GetValue<string>(); }
        catch (InvalidOperationException) { return null; }
        catch (JsonException) { return null; }
    }

    private static string? ExpectedAssetKind(string mimeType) => mimeType switch
    {
        "image/png" or "image/jpeg" or "image/webp" or "image/gif" => "image",
        "audio/mpeg" or "audio/wav" or "audio/x-wav" or "audio/ogg" => "audio",
        "video/mp4" or "video/webm" => "video",
        "application/pdf" => "pdf",
        "text/vtt" => "subtitle",
        "text/plain" => "transcript",
        "text/csv" or "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => "spreadsheet",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            or "application/vnd.openxmlformats-officedocument.presentationml.presentation" => "document",
        _ => null
    };

    private static string NormalizeAssetSource(string? value) => value is
        "direct_upload" or "telegram" or "icloud_drive" or "google_drive" or "onedrive"
        or "dropbox" or "webdav" or "zip_import" or "github" or "other"
            ? value
            : "zip_import";

    private static void RewriteAssetReferences(
        JsonNode? node, IReadOnlyDictionary<string, ImportedContentAsset> assets)
    {
        switch (node)
        {
            case JsonObject obj:
                foreach (var key in obj.Select(pair => pair.Key).ToArray())
                {
                    var value = obj[key];
                    if (key is "assetId" or "imageAssetId" or "audioAssetId" or "videoAssetId"
                        or "workbookAssetId" or "referenceAssetId" or "expectedResultAssetId")
                    {
                        var sourceId = NodeString(value);
                        if (sourceId is not null && assets.TryGetValue(sourceId, out var mapped))
                            obj[key] = mapped.Id.ToString("D");
                        else if (sourceId is not null)
                            throw new InvalidDataException("unmapped_content_asset_reference:" + sourceId);
                    }
                    else if (key == "assetIds" && value is JsonArray ids)
                    {
                        for (var index = 0; index < ids.Count; index++)
                        {
                            var sourceId = NodeString(ids[index]);
                            if (sourceId is null || !assets.TryGetValue(sourceId, out var mapped))
                                throw new InvalidDataException("unmapped_content_asset_reference:" + (sourceId ?? "unknown"));
                            ids[index] = mapped.Id.ToString("D");
                        }
                    }
                    else
                    {
                        RewriteAssetReferences(value, assets);
                    }
                }
                break;
            case JsonArray array:
                foreach (var item in array)
                    RewriteAssetReferences(item, assets);
                break;
        }
    }

    private static IEnumerable<ImportDocumentAssetLink> CollectDocumentAssetLinks(
        Guid documentId, JsonObject document)
    {
        var result = new HashSet<ImportDocumentAssetLink>();
        void Visit(JsonNode? node, string? blockId, string? blockType)
        {
            if (node is JsonObject obj)
            {
                var currentType = NodeString(obj["type"]) ?? blockType;
                var currentBlock = NodeString(obj["id"]) is { } id && obj.ContainsKey("type")
                    ? id
                    : blockId;
                foreach (var (key, value) in obj)
                {
                    if (key is "assetId" or "imageAssetId" or "audioAssetId" or "videoAssetId"
                        or "workbookAssetId" or "referenceAssetId" or "expectedResultAssetId")
                    {
                        if (Guid.TryParse(NodeString(value), out var assetId))
                        {
                            var role = key switch
                            {
                                "imageAssetId" => "inline_image",
                                "audioAssetId" => "audio",
                                "videoAssetId" => "video",
                                "workbookAssetId" => "workbook",
                                "expectedResultAssetId" => "solution",
                                "referenceAssetId" => "attachment",
                                _ => currentType switch
                                {
                                    "image" => "inline_image",
                                    "audio" or "audio_text" => "audio",
                                    "video" => "video",
                                    "workbook" or "spreadsheet_exercise" => "workbook",
                                    "transcript" => "transcript",
                                    "subtitle" => "caption",
                                    _ => "attachment"
                                }
                            };
                            result.Add(new ImportDocumentAssetLink(documentId, assetId, currentBlock, role, 0));
                        }
                    }
                    else if (key == "assetIds" && value is JsonArray ids)
                    {
                        foreach (var item in ids)
                            if (Guid.TryParse(NodeString(item), out var assetId))
                                result.Add(new ImportDocumentAssetLink(documentId, assetId, currentBlock, "attachment", 0));
                    }
                    else
                    {
                        Visit(value, currentBlock, currentType);
                    }
                }
            }
            else if (node is JsonArray array)
            {
                foreach (var item in array) Visit(item, blockId, blockType);
            }
        }
        Visit(document, null, null);
        return result;
    }

    private static async Task InsertContentDocumentAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        Guid documentId,
        string academyId,
        string documentType,
        string documentKey,
        string courseId,
        Guid? parentDocumentId,
        JsonObject body,
        Guid actorId,
        CancellationToken cancellationToken)
    {
        var bodyJson = body.ToJsonString();
        var bodyBytes = Encoding.UTF8.GetBytes(bodyJson);
        var bodyHash = Convert.ToHexString(SHA256.HashData(bodyBytes)).ToLowerInvariant();
        await using var insert = new NpgsqlCommand("""
            INSERT INTO public.academy_content_documents
                (id, academy_id, document_type, document_key, course_id,
                 parent_document_id, version, status, visibility, body, body_sha256,
                 created_by, updated_by, published_at)
            VALUES
                (@id, @academy, @type, @key, @course, @parent, 1,
                 'draft', 'private', @body, @sha, @actor, @actor, NULL);
            """, connection, transaction);
        insert.Parameters.AddWithValue("id", documentId);
        insert.Parameters.AddWithValue("academy", academyId);
        insert.Parameters.AddWithValue("type", documentType);
        insert.Parameters.AddWithValue("key", documentKey);
        insert.Parameters.AddWithValue("course", courseId);
        insert.Parameters.Add("parent", NpgsqlDbType.Uuid).Value =
            (object?)parentDocumentId ?? DBNull.Value;
        insert.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = bodyJson;
        insert.Parameters.AddWithValue("sha", bodyHash);
        insert.Parameters.AddWithValue("actor", actorId);
        await insert.ExecuteNonQueryAsync(cancellationToken);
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
