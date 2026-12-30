using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Hosting;
using Npgsql;

namespace Academiyat.Api;

/// <summary>
/// Projects the newest course and level document snapshots from PostgreSQL
/// into the JSON files still consumed by the current learner and authoring paths.
/// Other document types remain queued until their canonical file/read contracts exist.
/// </summary>
public sealed class ContentDocumentProjectionWorker : BackgroundService
{
    private const int BatchSize = 10;
    private const int LeaseSeconds = 300;
    private const long MaximumDocumentBytes = 32L * 1024 * 1024;
    private static readonly TimeSpan IdleDelay = TimeSpan.FromSeconds(3);
    private static readonly TimeSpan ErrorDelay = TimeSpan.FromSeconds(5);
    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private readonly NpgsqlDataSource? _dataSource;
    private readonly string _contentRoot;
    private readonly ILogger<ContentDocumentProjectionWorker> _logger;

    public ContentDocumentProjectionWorker(
        IConfiguration configuration,
        IWebHostEnvironment environment,
        ILogger<ContentDocumentProjectionWorker> logger)
    {
        _logger = logger;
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

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (_dataSource is null)
        {
            _logger.LogInformation(
                "Content projection worker is disabled because no Academy PostgreSQL connection string is configured.");
            return;
        }

        _logger.LogInformation(
            "Content projection worker started for supported document types: course, level.");

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var handled = await ProcessPendingBatchAsync(stoppingToken);
                await Task.Delay(handled == 0 ? IdleDelay : TimeSpan.FromMilliseconds(250), stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception)
            {
                _logger.LogError(exception, "Content projection polling failed; the worker will retry.");
                await Task.Delay(ErrorDelay, stoppingToken);
            }
        }
    }

    /// <summary>
    /// Claims and processes one bounded batch. Public to permit deterministic
    /// PostgreSQL integration tests without starting the hosted-service loop.
    /// </summary>
    public async Task<int> ProcessPendingBatchAsync(CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) return 0;

        var claimed = await ClaimBatchAsync(cancellationToken);
        var handled = 0;
        foreach (var item in claimed)
        {
            cancellationToken.ThrowIfCancellationRequested();
            try
            {
                await ProjectAsync(item, cancellationToken);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                throw;
            }
            catch (Exception exception)
            {
                await MarkFailedAsync(item, exception, cancellationToken);
                _logger.LogError(
                    exception,
                    "Could not project content document {DocumentId} version {Version}; retry {Attempt}.",
                    item.DocumentId,
                    item.DocumentVersion,
                    item.AttemptCount);
            }

            handled++;
        }

        return handled;
    }

    private async Task<IReadOnlyList<ClaimedProjection>> ClaimBatchAsync(
        CancellationToken cancellationToken)
    {
        await using var connection = await _dataSource!.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH candidates AS (
                SELECT id
                FROM public.academy_content_projection_outbox
                WHERE document_type IN ('course', 'level')
                  AND (
                      (status IN ('pending', 'failed') AND available_at <= now())
                      OR (status = 'processing' AND locked_until <= now())
                  )
                ORDER BY created_at, id
                LIMIT @batch_size
                FOR UPDATE SKIP LOCKED
            )
            UPDATE public.academy_content_projection_outbox AS outbox
            SET status = 'processing',
                attempt_count = outbox.attempt_count + 1,
                lease_token = gen_random_uuid(),
                locked_until = now() + (@lease_seconds * interval '1 second'),
                last_error = NULL,
                completed_at = NULL
            FROM candidates
            WHERE outbox.id = candidates.id
            RETURNING outbox.id, outbox.document_id, outbox.academy_id,
                      outbox.document_type, outbox.document_key,
                      outbox.document_version, outbox.lease_token,
                      outbox.attempt_count;
            """, connection);
        command.Parameters.AddWithValue("batch_size", BatchSize);
        command.Parameters.AddWithValue("lease_seconds", LeaseSeconds);

        var items = new List<ClaimedProjection>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            items.Add(new ClaimedProjection(
                reader.GetGuid(0),
                reader.GetGuid(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.GetString(4),
                reader.GetInt32(5),
                reader.GetGuid(6),
                reader.GetInt32(7)));
        }

        return items;
    }

    private async Task ProjectAsync(
        ClaimedProjection item,
        CancellationToken cancellationToken)
    {
        await using var connection = await _dataSource!.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Lock the outbox row first. An expired worker cannot write after a new
        // worker has acquired a different lease token.
        var leaseValid = false;
        await using (var leaseCommand = new NpgsqlCommand("""
            SELECT status, lease_token, locked_until > now()
            FROM public.academy_content_projection_outbox
            WHERE id = @event_id
            FOR UPDATE;
            """, connection, transaction))
        {
            leaseCommand.Parameters.AddWithValue("event_id", item.EventId);
            await using var leaseReader = await leaseCommand.ExecuteReaderAsync(cancellationToken);
            leaseValid = await leaseReader.ReadAsync(cancellationToken)
                && leaseReader.GetString(0) == "processing"
                && !leaseReader.IsDBNull(1)
                && leaseReader.GetGuid(1) == item.LeaseToken
                && !leaseReader.IsDBNull(2)
                && leaseReader.GetBoolean(2);
        }

        if (!leaseValid)
        {
            await transaction.RollbackAsync(cancellationToken);
            return;
        }

        // Lock the current head until the file rename and outbox completion commit.
        // A newer document insert must wait, so an older event cannot win a race.
        ProjectionSnapshot snapshot;
        await using (var documentCommand = new NpgsqlCommand("""
            SELECT d.id, d.academy_id, d.document_type, d.document_key,
                   d.course_id, d.version, d.status, d.visibility,
                   d.body::text, h.current_document_id
            FROM public.academy_content_documents AS d
            INNER JOIN public.academy_content_document_heads AS h
                ON h.academy_id = d.academy_id
               AND h.document_type = d.document_type
               AND h.document_key = d.document_key
            WHERE d.id = @document_id
            FOR UPDATE OF h;
            """, connection, transaction))
        {
            documentCommand.Parameters.AddWithValue("document_id", item.DocumentId);
            await using var documentReader = await documentCommand.ExecuteReaderAsync(cancellationToken);
            if (!await documentReader.ReadAsync(cancellationToken))
                throw new InvalidOperationException("projection_document_or_head_missing");

            snapshot = new ProjectionSnapshot(
                documentReader.GetGuid(0),
                documentReader.GetString(1),
                documentReader.GetString(2),
                documentReader.GetString(3),
                documentReader.GetString(4),
                documentReader.GetInt32(5),
                documentReader.GetString(6),
                documentReader.GetString(7),
                documentReader.GetString(8),
                documentReader.GetGuid(9));
        }

        if (!MatchesClaim(item, snapshot))
            throw new InvalidOperationException("projection_outbox_document_mismatch");

        if (snapshot.CurrentDocumentId != snapshot.DocumentId)
        {
            await CompleteAsSupersededAsync(connection, transaction, item, cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            _logger.LogInformation(
                "Skipped superseded content document {DocumentId} version {Version}.",
                item.DocumentId,
                item.DocumentVersion);
            return;
        }

        var projection = PrepareProjection(snapshot);
        var destination = ResolveProjectionPath(snapshot);
        await WriteProjectionAtomicallyAsync(
            destination, projection, snapshot.Version, cancellationToken);

        await using (var completeCommand = new NpgsqlCommand("""
            UPDATE public.academy_content_projection_outbox
            SET status = 'completed',
                completed_at = now(),
                lease_token = NULL,
                locked_until = NULL,
                last_error = NULL
            WHERE id = @event_id
              AND status = 'processing'
              AND lease_token = @lease_token;
            """, connection, transaction))
        {
            completeCommand.Parameters.AddWithValue("event_id", item.EventId);
            completeCommand.Parameters.AddWithValue("lease_token", item.LeaseToken);
            var updated = await completeCommand.ExecuteNonQueryAsync(cancellationToken);
            if (updated != 1)
                throw new InvalidOperationException("projection_lease_lost_before_completion");
        }

        await transaction.CommitAsync(cancellationToken);
        _logger.LogInformation(
            "Projected {DocumentType} {DocumentKey} version {Version} for academy {AcademyId}.",
            snapshot.DocumentType,
            snapshot.DocumentKey,
            snapshot.Version,
            snapshot.AcademyId);
    }

    private static bool MatchesClaim(ClaimedProjection item, ProjectionSnapshot snapshot) =>
        item.DocumentId == snapshot.DocumentId
        && item.AcademyId == snapshot.AcademyId
        && item.DocumentType == snapshot.DocumentType
        && item.DocumentKey == snapshot.DocumentKey
        && item.DocumentVersion == snapshot.Version;

    private static JsonObject PrepareProjection(ProjectionSnapshot snapshot)
    {
        if (snapshot.DocumentType is not ("course" or "level"))
            throw new InvalidOperationException("unsupported_projection_document_type");
        if (!SafeId.IsMatch(snapshot.AcademyId)
            || !SafeId.IsMatch(snapshot.DocumentKey)
            || !SafeId.IsMatch(snapshot.CourseId))
            throw new InvalidOperationException("projection_identifier_invalid");

        JsonObject document;
        try
        {
            document = JsonNode.Parse(snapshot.Body) as JsonObject
                ?? throw new InvalidOperationException("projection_body_must_be_object");
        }
        catch (JsonException exception)
        {
            throw new InvalidOperationException("projection_body_invalid_json", exception);
        }

        if (ReadString(document["documentType"]) != snapshot.DocumentType
            || ReadString(document["id"]) != snapshot.DocumentKey)
            throw new InvalidOperationException("projection_body_identity_mismatch");

        if (snapshot.DocumentType == "level"
            && ReadString(document["courseId"]) != snapshot.CourseId)
            throw new InvalidOperationException("projection_body_course_mismatch");

        if (snapshot.DocumentType == "course"
            && ReadString(document["courseId"]) is { } courseId
            && courseId != snapshot.CourseId)
            throw new InvalidOperationException("projection_body_course_mismatch");

        var bodyVersion = ReadInt(document["contentVersion"]);
        if (bodyVersion is not null && bodyVersion != snapshot.Version)
            throw new InvalidOperationException("projection_body_version_mismatch");
        document["contentVersion"] = snapshot.Version;

        SetOrValidateString(document, "status", snapshot.Status);
        SetOrValidateString(document, "visibility", snapshot.Visibility);
        var json = document.ToJsonString();
        if (Encoding.UTF8.GetByteCount(json) > MaximumDocumentBytes)
            throw new InvalidOperationException("projection_document_too_large");

        return document;
    }

    private string ResolveProjectionPath(ProjectionSnapshot snapshot)
    {
        string path;
        if (snapshot.DocumentType == "course")
        {
            path = Path.Combine(
                _contentRoot, "academies", snapshot.AcademyId,
                "courses", snapshot.DocumentKey, "course.json");
        }
        else if (snapshot.DocumentType == "level")
        {
            path = Path.Combine(
                _contentRoot, "academies", snapshot.AcademyId,
                "courses", snapshot.CourseId, "levels", snapshot.DocumentKey + ".json");
        }
        else
        {
            throw new InvalidOperationException("unsupported_projection_document_type");
        }

        var fullPath = Path.GetFullPath(path);
        var fullRoot = Path.TrimEndingDirectorySeparator(Path.GetFullPath(_contentRoot));
        var relative = Path.GetRelativePath(fullRoot, fullPath);
        if (Path.IsPathRooted(relative)
            || relative == ".."
            || relative.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal)
            || relative.StartsWith(".." + Path.AltDirectorySeparatorChar, StringComparison.Ordinal))
            throw new InvalidOperationException("projection_path_outside_content_root");

        return fullPath;
    }

    private async Task WriteProjectionAtomicallyAsync(
        string destination,
        JsonObject projection,
        int version,
        CancellationToken cancellationToken)
    {
        var directory = Path.GetDirectoryName(destination)
            ?? throw new InvalidOperationException("projection_directory_missing");
        EnsureSafeDirectory(directory);
        EnsureNoReparsePoint(destination);

        if (File.Exists(destination))
        {
            var info = new FileInfo(destination);
            if (info.Length > MaximumDocumentBytes)
                throw new InvalidOperationException("existing_projection_too_large");

            string existingJson;
            try
            {
                existingJson = await File.ReadAllTextAsync(destination, cancellationToken);
            }
            catch (IOException exception)
            {
                throw new InvalidOperationException("existing_projection_unreadable", exception);
            }

            JsonObject existing;
            try
            {
                existing = JsonNode.Parse(existingJson) as JsonObject
                    ?? throw new InvalidOperationException("existing_projection_must_be_object");
            }
            catch (JsonException exception)
            {
                throw new InvalidOperationException("existing_projection_invalid_json", exception);
            }

            var existingVersion = ReadInt(existing["contentVersion"]) ?? 1;
            if (existingVersion > version)
                throw new InvalidOperationException("existing_projection_is_newer_than_database");
            if (existingVersion == version)
            {
                var comparableExisting = (JsonObject)existing.DeepClone();
                comparableExisting["contentVersion"] = existingVersion;
                comparableExisting["status"] ??= "draft";
                comparableExisting["visibility"] ??= "private";
                if (JsonNode.DeepEquals(comparableExisting, projection))
                    return;

                throw new InvalidOperationException("same_version_projection_conflict");
            }
        }

        var temporaryPath = destination + "." + Guid.NewGuid().ToString("N") + ".tmp";
        EnsureNoReparsePoint(temporaryPath);
        try
        {
            var bytes = Encoding.UTF8.GetBytes(projection.ToJsonString());
            await using (var stream = new FileStream(
                temporaryPath,
                FileMode.CreateNew,
                FileAccess.Write,
                FileShare.None,
                64 * 1024,
                FileOptions.Asynchronous | FileOptions.WriteThrough))
            {
                await stream.WriteAsync(bytes, cancellationToken);
                await stream.FlushAsync(cancellationToken);
                stream.Flush(flushToDisk: true);
            }

            EnsureNoReparsePoint(destination);
            File.Move(temporaryPath, destination, overwrite: true);
        }
        finally
        {
            try
            {
                if (File.Exists(temporaryPath))
                    File.Delete(temporaryPath);
            }
            catch (IOException exception)
            {
                _logger.LogWarning(exception, "Could not remove temporary projection file {Path}.", temporaryPath);
            }
        }
    }

    private void EnsureSafeDirectory(string directory)
    {
        var fullRoot = Path.TrimEndingDirectorySeparator(Path.GetFullPath(_contentRoot));
        var fullDirectory = Path.GetFullPath(directory);
        var relative = Path.GetRelativePath(fullRoot, fullDirectory);
        if (Path.IsPathRooted(relative)
            || relative == ".."
            || relative.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal)
            || relative.StartsWith(".." + Path.AltDirectorySeparatorChar, StringComparison.Ordinal))
            throw new InvalidOperationException("projection_directory_outside_content_root");

        EnsureDirectoryComponent(fullRoot);
        if (relative == ".") return;

        var current = fullRoot;
        foreach (var segment in relative.Split(
            new[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar },
            StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, segment);
            EnsureDirectoryComponent(current);
        }
    }

    private static void EnsureDirectoryComponent(string path)
    {
        if (File.Exists(path))
            throw new InvalidOperationException("projection_path_component_is_file");

        if (!Directory.Exists(path))
            Directory.CreateDirectory(path);

        EnsureNoReparsePoint(path);
    }

    private static void EnsureNoReparsePoint(string path)
    {
        try
        {
            var attributes = File.GetAttributes(path);
            if ((attributes & FileAttributes.ReparsePoint) != 0)
                throw new InvalidOperationException("projection_reparse_point_not_allowed");
        }
        catch (FileNotFoundException)
        {
            // The caller creates the path after validating its parent.
        }
        catch (DirectoryNotFoundException)
        {
            // The caller creates the path after validating its parent.
        }
    }

    private async Task CompleteAsSupersededAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        ClaimedProjection item,
        CancellationToken cancellationToken)
    {
        await using var command = new NpgsqlCommand("""
            UPDATE public.academy_content_projection_outbox
            SET status = 'superseded',
                completed_at = now(),
                lease_token = NULL,
                locked_until = NULL,
                last_error = NULL
            WHERE id = @event_id
              AND status = 'processing'
              AND lease_token = @lease_token;
            """, connection, transaction);
        command.Parameters.AddWithValue("event_id", item.EventId);
        command.Parameters.AddWithValue("lease_token", item.LeaseToken);
        var updated = await command.ExecuteNonQueryAsync(cancellationToken);
        if (updated != 1)
            throw new InvalidOperationException("projection_lease_lost_before_supersede");
    }

    private async Task MarkFailedAsync(
        ClaimedProjection item,
        Exception exception,
        CancellationToken cancellationToken)
    {
        try
        {
            if (_dataSource is null) return;
            var delaySeconds = Math.Min(900, 5 * Math.Pow(2, Math.Min(item.AttemptCount, 7)));
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                UPDATE public.academy_content_projection_outbox
                SET status = 'failed',
                    available_at = now() + (@delay_seconds * interval '1 second'),
                    lease_token = NULL,
                    locked_until = NULL,
                    completed_at = NULL,
                    last_error = LEFT(@error, 2000)
                WHERE id = @event_id
                  AND status = 'processing'
                  AND lease_token = @lease_token;
                """, connection);
            command.Parameters.AddWithValue("delay_seconds", (int)delaySeconds);
            command.Parameters.AddWithValue("error", exception.Message);
            command.Parameters.AddWithValue("event_id", item.EventId);
            command.Parameters.AddWithValue("lease_token", item.LeaseToken);
            await command.ExecuteNonQueryAsync(cancellationToken);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception markException)
        {
            _logger.LogError(
                markException,
                "Could not record projection failure for outbox event {EventId}.",
                item.EventId);
        }
    }

    private static void SetOrValidateString(JsonObject document, string property, string expected)
    {
        var actual = ReadString(document[property]);
        if (actual is null)
            document[property] = expected;
        else if (!string.Equals(actual, expected, StringComparison.Ordinal))
            throw new InvalidOperationException("projection_body_metadata_mismatch_" + property);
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
        catch (JsonException)
        {
            return null;
        }
    }

    private static int? ReadInt(JsonNode? value)
    {
        try
        {
            return value?.GetValue<int>();
        }
        catch (InvalidOperationException)
        {
            return null;
        }
        catch (JsonException)
        {
            return null;
        }
        catch (FormatException)
        {
            return null;
        }
        catch (OverflowException)
        {
            return null;
        }
    }

    public override void Dispose()
    {
        _dataSource?.Dispose();
        base.Dispose();
    }

    private sealed record ClaimedProjection(
        Guid EventId,
        Guid DocumentId,
        string AcademyId,
        string DocumentType,
        string DocumentKey,
        int DocumentVersion,
        Guid LeaseToken,
        int AttemptCount);

    private sealed record ProjectionSnapshot(
        Guid DocumentId,
        string AcademyId,
        string DocumentType,
        string DocumentKey,
        string CourseId,
        int Version,
        string Status,
        string Visibility,
        string Body,
        Guid CurrentDocumentId);
}
