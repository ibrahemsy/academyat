using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

/// <summary>
/// Reads the current immutable content-document snapshot through the relational
/// head pointer. JSON files remain a projection and may be used only when a
/// document has not yet been backfilled.
/// </summary>
public sealed class PostgresContentDocumentReadStore : IAsyncDisposable
{
    private const long MaximumDocumentBytes = 32L * 1024 * 1024;
    private static readonly Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private readonly NpgsqlDataSource? _dataSource;

    public PostgresContentDocumentReadStore(IConfiguration configuration)
    {
        IsEnabled = configuration.GetValue<bool>("Content:ReadFromPostgres");
        AllowJsonFallbackForMissingDocuments =
            configuration.GetValue("Content:JsonFallbackForUnmigratedDocuments", true);

        if (!IsEnabled)
            return;

        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (string.IsNullOrWhiteSpace(connectionString))
            throw new InvalidOperationException(
                "Content:ReadFromPostgres requires a configured Academy PostgreSQL connection string.");

        _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsEnabled { get; }

    public bool AllowJsonFallbackForMissingDocuments { get; }

    public async Task<string?> ReadLatestAsync(
        string academyId,
        string documentType,
        string documentKey,
        string courseId,
        CancellationToken cancellationToken)
    {
        if (!IsEnabled)
            return null;

        if (_dataSource is null)
            throw new InvalidOperationException("database_unavailable");

        if (!SafeId.IsMatch(academyId)
            || !SafeId.IsMatch(documentKey)
            || !SafeId.IsMatch(courseId)
            || documentType is not ("course" or "level")
            || (documentType == "course" && documentKey != courseId))
            return null;

        try
        {
            await using var connection =
                await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT document.document_type,
                       document.document_key,
                       document.course_id,
                       document.version,
                       document.status,
                       document.visibility,
                       octet_length(document.body::text),
                       CASE
                           WHEN octet_length(document.body::text) <= @maximum_document_bytes
                           THEN document.body::text
                           ELSE NULL
                       END
                FROM public.academy_content_document_heads AS head
                INNER JOIN public.academy_content_documents AS document
                    ON document.id = head.current_document_id
                   AND document.version = head.current_version
                WHERE head.academy_id = @academy_id
                  AND head.document_type = @document_type
                  AND head.document_key = @document_key
                  AND head.course_id = @course_id;
                """, connection);
            command.Parameters.AddWithValue("academy_id", academyId);
            command.Parameters.AddWithValue("document_type", documentType);
            command.Parameters.AddWithValue("document_key", documentKey);
            command.Parameters.AddWithValue("course_id", courseId);
            command.Parameters.AddWithValue("maximum_document_bytes", MaximumDocumentBytes);

            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return null;

            var storedType = reader.GetString(0);
            var storedKey = reader.GetString(1);
            var storedCourseId = reader.GetString(2);
            var version = reader.GetInt32(3);
            var status = reader.GetString(4);
            var visibility = reader.GetString(5);
            if (reader.GetInt32(6) > MaximumDocumentBytes || reader.IsDBNull(7))
                throw new InvalidOperationException("content_document_too_large");
            var bodyJson = reader.GetString(7);

            if (Encoding.UTF8.GetByteCount(bodyJson) > MaximumDocumentBytes)
                throw new InvalidOperationException("content_document_too_large");

            JsonObject body;
            try
            {
                body = JsonNode.Parse(bodyJson) as JsonObject
                    ?? throw new InvalidOperationException("content_document_body_invalid");
            }
            catch (JsonException exception)
            {
                throw new InvalidOperationException("content_document_body_invalid", exception);
            }

            if (storedType != documentType
                || storedKey != documentKey
                || storedCourseId != courseId
                || ReadString(body["documentType"]) != storedType
                || ReadString(body["id"]) != storedKey)
                throw new InvalidOperationException("content_document_identity_mismatch");

            var bodyVersion = ReadInt(body["contentVersion"]);
            if (bodyVersion is not null && bodyVersion != version)
                throw new InvalidOperationException("content_document_version_mismatch");

            if (documentType == "level" && ReadString(body["courseId"]) != storedCourseId)
                throw new InvalidOperationException("content_document_course_mismatch");
            if (documentType == "course"
                && ReadString(body["courseId"]) is { } bodyCourseId
                && bodyCourseId != storedCourseId)
                throw new InvalidOperationException("content_document_course_mismatch");

            SetOrValidateString(body, "status", status);
            SetOrValidateString(body, "visibility", visibility);
            body["contentVersion"] = version;
            return body.ToJsonString();
        }
        catch (NpgsqlException exception)
        {
            throw new InvalidOperationException("database_unavailable", exception);
        }
    }

    public ValueTask DisposeAsync() =>
        _dataSource is null ? ValueTask.CompletedTask : _dataSource.DisposeAsync();

    private static string? ReadString(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<string>(out var text))
            return text;
        return null;
    }

    private static int? ReadInt(JsonNode? node)
    {
        if (node is JsonValue value && value.TryGetValue<int>(out var number))
            return number;
        return null;
    }

    private static void SetOrValidateString(JsonObject body, string key, string expected)
    {
        if (body[key] is JsonNode current)
        {
            if (ReadString(current) != expected)
                throw new InvalidOperationException("content_document_metadata_mismatch");
            return;
        }

        body[key] = expected;
    }
}
