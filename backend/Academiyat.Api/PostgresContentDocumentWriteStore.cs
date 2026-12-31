using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record ContentDocumentAppendResult(
    bool Success,
    string? Error,
    int CurrentVersion,
    int? WrittenVersion,
    Guid? DocumentId);

/// <summary>
/// Appends immutable document versions using an optimistic version check.
/// The database trigger updates the head and enqueues the JSON projection in
/// the same transaction as the document insert.
/// </summary>
public sealed class PostgresContentDocumentWriteStore : IAsyncDisposable
{
    private const long MaximumDocumentBytes = 32L * 1024 * 1024;
    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);
    private static readonly HashSet<string> DocumentTypes = new(StringComparer.Ordinal)
    {
        "course", "level", "unit", "lesson", "assessment",
        "question_bank", "worksheet", "workbook_template", "lesson_pack"
    };
    private static readonly HashSet<string> Statuses = new(StringComparer.Ordinal)
    {
        "draft", "review", "approved", "published", "archived"
    };
    private static readonly HashSet<string> Visibilities = new(StringComparer.Ordinal)
    {
        "private", "unlisted", "public"
    };
    private static readonly Dictionary<string, HashSet<string>> AllowedParentTypes =
        new(StringComparer.Ordinal)
        {
            ["level"] = new(StringComparer.Ordinal) { "course" },
            ["unit"] = new(StringComparer.Ordinal) { "level" },
            ["lesson"] = new(StringComparer.Ordinal) { "unit" },
            ["assessment"] = new(StringComparer.Ordinal) { "level" },
            ["question_bank"] = new(StringComparer.Ordinal) { "course", "level" },
            ["worksheet"] = new(StringComparer.Ordinal) { "level", "lesson" },
            ["workbook_template"] = new(StringComparer.Ordinal) { "course", "level" },
            ["lesson_pack"] = new(StringComparer.Ordinal) { "course", "level" }
        };
    private static readonly HashSet<string> ParentRequired = new(StringComparer.Ordinal)
    {
        "level", "unit", "lesson", "assessment"
    };

    private readonly NpgsqlDataSource? _dataSource;

    public PostgresContentDocumentWriteStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<ContentDocumentAppendResult> AppendVersionAsync(
        string academyId,
        string documentType,
        string documentKey,
        string courseId,
        Guid? parentDocumentId,
        int expectedVersion,
        string status,
        string visibility,
        string bodyJson,
        Guid? actorUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");

        if (!SafeId.IsMatch(academyId)
            || !SafeId.IsMatch(documentKey)
            || !SafeId.IsMatch(courseId)
            || !DocumentTypes.Contains(documentType)
            || (documentType == "course"
                && (documentKey != courseId || parentDocumentId is not null))
            || expectedVersion < 0
            || expectedVersion == int.MaxValue
            || !Statuses.Contains(status)
            || !Visibilities.Contains(visibility)
            || string.IsNullOrWhiteSpace(bodyJson))
            return Failure("invalid_content_document", expectedVersion);

        if (Encoding.UTF8.GetByteCount(bodyJson) > MaximumDocumentBytes)
            return Failure("content_document_too_large", expectedVersion);

        JsonObject body;
        try
        {
            body = JsonNode.Parse(bodyJson) as JsonObject
                ?? throw new JsonException("The content document root must be an object.");
        }
        catch (JsonException)
        {
            return Failure("invalid_content_document_body", expectedVersion);
        }

        if (ReadString(body["documentType"]) != documentType
            || ReadString(body["id"]) != documentKey)
            return Failure("content_document_identity_mismatch", expectedVersion);

        if (documentType == "level" && ReadString(body["courseId"]) != courseId)
            return Failure("content_document_course_mismatch", expectedVersion);

        if (documentType != "level"
            && ReadString(body["courseId"]) is { } bodyCourseId
            && bodyCourseId != courseId)
            return Failure("content_document_course_mismatch", expectedVersion);

        var newVersion = expectedVersion + 1;
        body["contentVersion"] = newVersion;
        // Older level and assessment contracts also expose a "version" field.
        // Keep it synchronized with the universal immutable document version.
        if (documentType == "level" || body.ContainsKey("version"))
            body["version"] = newVersion;
        body["status"] = status;
        body["visibility"] = visibility;
        var normalizedBody = body.ToJsonString();
        var bodyBytes = Encoding.UTF8.GetBytes(normalizedBody);
        if (bodyBytes.LongLength > MaximumDocumentBytes)
            return Failure("content_document_too_large", expectedVersion);

        var hash = Convert.ToHexString(SHA256.HashData(bodyBytes)).ToLowerInvariant();
        var documentId = Guid.NewGuid();

        try
        {
            await using var connection =
                await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction =
                await connection.BeginTransactionAsync(cancellationToken);

            var lockKey = string.Concat(academyId, ":", documentType, ":", documentKey);
            await using (var lockCommand = new NpgsqlCommand(
                "SELECT pg_advisory_xact_lock(hashtextextended(@lock_key, 0));",
                connection,
                transaction))
            {
                lockCommand.Parameters.AddWithValue("lock_key", lockKey);
                await lockCommand.ExecuteNonQueryAsync(cancellationToken);
            }

            var currentVersion = 0;
            await using (var headCommand = new NpgsqlCommand("""
                SELECT current_version
                FROM public.academy_content_document_heads
                WHERE academy_id = @academy_id
                  AND document_type = @document_type
                  AND document_key = @document_key
                FOR UPDATE;
                """, connection, transaction))
            {
                headCommand.Parameters.AddWithValue("academy_id", academyId);
                headCommand.Parameters.AddWithValue("document_type", documentType);
                headCommand.Parameters.AddWithValue("document_key", documentKey);
                var current = await headCommand.ExecuteScalarAsync(cancellationToken);
                if (current is int version)
                    currentVersion = version;
            }

            if (currentVersion != expectedVersion)
            {
                await transaction.RollbackAsync(cancellationToken);
                return Failure("content_version_conflict", currentVersion);
            }

            if (ParentRequired.Contains(documentType) && parentDocumentId is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return Failure("parent_document_required", currentVersion);
            }

            if (documentType == "course" && parentDocumentId is not null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return Failure("invalid_parent_document", currentVersion);
            }

            if (parentDocumentId is not null)
            {
                await using var parentCommand = new NpgsqlCommand("""
                    SELECT document_type
                    FROM public.academy_content_documents
                    WHERE id = @parent_id
                      AND academy_id = @academy_id
                      AND course_id = @course_id
                    FOR SHARE;
                    """, connection, transaction);
                parentCommand.Parameters.AddWithValue("parent_id", parentDocumentId.Value);
                parentCommand.Parameters.AddWithValue("academy_id", academyId);
                parentCommand.Parameters.AddWithValue("course_id", courseId);
                var parentType = await parentCommand.ExecuteScalarAsync(cancellationToken) as string;
                if (parentType is null
                    || (AllowedParentTypes.TryGetValue(documentType, out var allowedParents)
                        && !allowedParents.Contains(parentType)))
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return Failure("invalid_parent_document", currentVersion);
                }
            }

            await using (var insertCommand = new NpgsqlCommand("""
                INSERT INTO public.academy_content_documents
                    (id, academy_id, document_type, document_key, course_id,
                     parent_document_id, version, status, visibility, body, body_sha256,
                     created_by, updated_by, published_at)
                VALUES
                    (@id, @academy_id, @document_type, @document_key, @course_id,
                     @parent_document_id, @version, @status, @visibility, @body, @body_sha256,
                     @actor_user_id, @actor_user_id, @published_at);
                """, connection, transaction))
            {
                insertCommand.Parameters.AddWithValue("id", documentId);
                insertCommand.Parameters.AddWithValue("academy_id", academyId);
                insertCommand.Parameters.AddWithValue("document_type", documentType);
                insertCommand.Parameters.AddWithValue("document_key", documentKey);
                insertCommand.Parameters.AddWithValue("course_id", courseId);
                insertCommand.Parameters.Add("parent_document_id", NpgsqlDbType.Uuid).Value =
                    (object?)parentDocumentId ?? DBNull.Value;
                insertCommand.Parameters.AddWithValue("version", newVersion);
                insertCommand.Parameters.AddWithValue("status", status);
                insertCommand.Parameters.AddWithValue("visibility", visibility);
                insertCommand.Parameters.Add("body", NpgsqlDbType.Jsonb).Value = normalizedBody;
                insertCommand.Parameters.AddWithValue("body_sha256", hash);
                insertCommand.Parameters.Add("actor_user_id", NpgsqlDbType.Uuid).Value =
                    (object?)actorUserId ?? DBNull.Value;
                insertCommand.Parameters.Add("published_at", NpgsqlDbType.TimestampTz).Value =
                    status == "published" ? DateTimeOffset.UtcNow : DBNull.Value;
                await insertCommand.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return new ContentDocumentAppendResult(
                true, null, newVersion, newVersion, documentId);
        }
        catch (PostgresException exception) when (
            exception.SqlState is PostgresErrorCodes.UniqueViolation
                or PostgresErrorCodes.ForeignKeyViolation
                or PostgresErrorCodes.CheckViolation)
        {
            return Failure("content_document_constraint_violation", expectedVersion);
        }
        catch (NpgsqlException exception)
        {
            throw new InvalidOperationException("database_unavailable", exception);
        }
    }

    public ValueTask DisposeAsync() =>
        _dataSource is null ? ValueTask.CompletedTask : _dataSource.DisposeAsync();

    private static ContentDocumentAppendResult Failure(string error, int currentVersion) =>
        new(false, error, currentVersion, null, null);

    private static string? ReadString(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<string>(out var text))
            return text;
        return null;
    }
}
