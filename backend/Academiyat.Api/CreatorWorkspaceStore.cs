using System.Text.RegularExpressions;
using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record CreatorWorkspaceRecord(
    Guid Id,
    Guid UserId,
    string PublicSlug,
    string Status,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    IReadOnlyList<string> CreatorTypes);

public sealed record CreatorExternalChannelRecord(
    Guid Id,
    Guid CreatorProfileId,
    string Provider,
    string ExternalChannelId,
    string ChannelTitle,
    string ChannelUrl,
    string VerificationStatus,
    DateTimeOffset? VerifiedAt,
    DateTimeOffset CreatedAt);

public sealed class CreatorWorkspaceStore : IAsyncDisposable
{
    private static readonly Regex SlugPattern = new(
        @"^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    private readonly NpgsqlDataSource? _dataSource;
    private readonly ILogger<CreatorWorkspaceStore> _logger;

    public CreatorWorkspaceStore(IConfiguration configuration, ILogger<CreatorWorkspaceStore> logger)
    {
        _logger = logger;
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public static bool TryNormalizeCreatorTypes(
        IReadOnlyList<string>? creatorTypes,
        out string[] normalizedTypes,
        out string? error)
    {
        normalizedTypes = [];
        error = null;
        if (creatorTypes is null || creatorTypes.Count == 0)
        {
            error = "at_least_one_creator_type_required";
            return false;
        }

        var allowedTypes = new HashSet<string>(StringComparer.Ordinal)
        {
            "independent_teacher", "professional_trainer", "private_tutor",
            "university_lecturer", "youtube_educator"
        };
        var normalized = new List<string>();
        foreach (var supplied in creatorTypes)
        {
            if (string.IsNullOrWhiteSpace(supplied))
                continue;

            var value = supplied.Trim().ToLowerInvariant();
            if (!allowedTypes.Contains(value))
            {
                error = "invalid_creator_type";
                return false;
            }
            if (!normalized.Contains(value, StringComparer.Ordinal))
                normalized.Add(value);
        }

        if (normalized.Count == 0)
        {
            error = "at_least_one_creator_type_required";
            return false;
        }

        normalizedTypes = normalized.ToArray();
        return true;
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null)
            await _dataSource.DisposeAsync();
    }

    public async Task<(CreatorWorkspaceRecord? Workspace, string? Error)> CreateWorkspaceAsync(
        Guid userId,
        string publicSlug,
        IReadOnlyList<string> creatorTypes,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return (null, "invalid_user");
        if (string.IsNullOrWhiteSpace(publicSlug))
            return (null, "invalid_slug");

        var slug = publicSlug.Trim().ToLowerInvariant();
        if (!SlugPattern.IsMatch(slug))
            return (null, "invalid_slug_format");

        if (!TryNormalizeCreatorTypes(creatorTypes, out var types, out var typeError))
            return (null, typeError);
        if (_dataSource is null) return (null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            // Educator profile must exist first (canonical identity)
            await using (var profileCheck = new NpgsqlCommand(
                "SELECT 1 FROM educator_profiles WHERE user_id = @user_id;", connection, transaction))
            {
                profileCheck.Parameters.AddWithValue("user_id", userId);
                if (await profileCheck.ExecuteScalarAsync(cancellationToken) is null)
                    return (null, "educator_profile_required");
            }

            // One workspace per user
            await using (var existing = new NpgsqlCommand(
                "SELECT 1 FROM creator_workspaces WHERE user_id = @user_id;", connection, transaction))
            {
                existing.Parameters.AddWithValue("user_id", userId);
                if (await existing.ExecuteScalarAsync(cancellationToken) is not null)
                    return (null, "workspace_already_exists");
            }

            var id = Guid.NewGuid();
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO creator_workspaces (id, user_id, public_slug, status, created_at, updated_at)
                VALUES (@id, @user_id, @slug, 'pending_review', now(), now())
                RETURNING created_at, updated_at;
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", id);
                insert.Parameters.AddWithValue("user_id", userId);
                insert.Parameters.AddWithValue("slug", slug);

                await using var reader = await insert.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return (null, "insert_failed");
                var createdAt = reader.GetDateTime(0);
                var updatedAt = reader.GetDateTime(1);
                await reader.CloseAsync();

                foreach (var type in types)
                {
                    await using var typeInsert = new NpgsqlCommand("""
                        INSERT INTO creator_profile_types (creator_profile_id, creator_type)
                        VALUES (@id, @type);
                        """, connection, transaction);
                    typeInsert.Parameters.AddWithValue("id", id);
                    typeInsert.Parameters.AddWithValue("type", type);
                    await typeInsert.ExecuteNonQueryAsync(cancellationToken);
                }

                await RecordAuditAsync(connection, transaction, userId,
                    "creator.workspace_created", "creator_workspace", id.ToString(),
                    new JsonObject
                    {
                        ["slug"] = slug,
                        ["creatorTypeCount"] = types.Length
                    }, cancellationToken);
                await transaction.CommitAsync(cancellationToken);

                return (new CreatorWorkspaceRecord(
                    id, userId, slug, "pending_review",
                    new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
                    types), null);
            }
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "slug_or_workspace_conflict");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<CreatorWorkspaceRecord?> GetByUserIdAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return null;
        if (_dataSource is null) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, public_slug, status, created_at, updated_at
            FROM creator_workspaces
            WHERE user_id = @user_id;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;

        var id = reader.GetGuid(0);
        var slug = reader.GetString(1);
        var status = reader.GetString(2);
        var createdAt = reader.GetDateTime(3);
        var updatedAt = reader.GetDateTime(4);
        await reader.CloseAsync();

        var types = new List<string>();
        await using (var typeCmd = new NpgsqlCommand("""
            SELECT creator_type FROM creator_profile_types
            WHERE creator_profile_id = @id ORDER BY creator_type;
            """, connection))
        {
            typeCmd.Parameters.AddWithValue("id", id);
            await using var typeReader = await typeCmd.ExecuteReaderAsync(cancellationToken);
            while (await typeReader.ReadAsync(cancellationToken))
                types.Add(typeReader.GetString(0));
        }

        return new CreatorWorkspaceRecord(
            id, userId, slug, status,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
            types);
    }

    public async Task<IReadOnlyList<CreatorWorkspaceRecord>> ListPendingReviewAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CreatorWorkspaceRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT w.id, w.user_id, w.public_slug, w.status, w.created_at, w.updated_at,
                   COALESCE(array_agg(t.creator_type) FILTER (WHERE t.creator_type IS NOT NULL), ARRAY[]::text[])
            FROM creator_workspaces w
            LEFT JOIN creator_profile_types t ON t.creator_profile_id = w.id
            WHERE w.status = 'pending_review'
            GROUP BY w.id
            ORDER BY w.created_at, w.id
            LIMIT 200;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var workspaces = new List<CreatorWorkspaceRecord>();
        while (await reader.ReadAsync(cancellationToken))
        {
            workspaces.Add(new CreatorWorkspaceRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                reader.GetFieldValue<string[]>(6)));
        }
        return workspaces;
    }


    public async Task<(IReadOnlyList<CreatorWorkspaceRecord> Workspaces, string? Error)> ListPendingReviewWithStatusAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            return (Array.Empty<CreatorWorkspaceRecord>(), "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT w.id, w.user_id, w.public_slug, w.status, w.created_at, w.updated_at,
                       COALESCE(array_agg(t.creator_type) FILTER (WHERE t.creator_type IS NOT NULL), ARRAY[]::text[])
                FROM creator_workspaces w
                LEFT JOIN creator_profile_types t ON t.creator_profile_id = w.id
                WHERE w.status = 'pending_review'
                GROUP BY w.id
                ORDER BY w.created_at, w.id
                LIMIT 200;
                """, connection);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            var workspaces = new List<CreatorWorkspaceRecord>();
            while (await reader.ReadAsync(cancellationToken))
            {
                workspaces.Add(new CreatorWorkspaceRecord(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                    reader.GetFieldValue<string[]>(6)));
            }
            return (workspaces, null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Pending creator workspace review queue could not be loaded");
            return (Array.Empty<CreatorWorkspaceRecord>(), "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Pending creator workspace review queue timed out");
            return (Array.Empty<CreatorWorkspaceRecord>(), "database_unavailable");
        }
    }

    public async Task<CreatorWorkspaceRecord?> GetByIdAsync(Guid workspaceId, CancellationToken cancellationToken)
    {
        if (workspaceId == Guid.Empty) return null;
        if (_dataSource is null) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT user_id, public_slug, status, created_at, updated_at
            FROM creator_workspaces
            WHERE id = @id;
            """, connection);
        command.Parameters.AddWithValue("id", workspaceId);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;

        var userId = reader.GetGuid(0);
        var slug = reader.GetString(1);
        var status = reader.GetString(2);
        var createdAt = reader.GetDateTime(3);
        var updatedAt = reader.GetDateTime(4);
        await reader.CloseAsync();

        var types = new List<string>();
        await using (var typeCommand = new NpgsqlCommand("""
            SELECT creator_type FROM creator_profile_types
            WHERE creator_profile_id = @id ORDER BY creator_type;
            """, connection))
        {
            typeCommand.Parameters.AddWithValue("id", workspaceId);
            await using var typeReader = await typeCommand.ExecuteReaderAsync(cancellationToken);
            while (await typeReader.ReadAsync(cancellationToken))
                types.Add(typeReader.GetString(0));
        }

        return new CreatorWorkspaceRecord(
            workspaceId, userId, slug, status,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
            types);
    }

    public async Task<CreatorWorkspaceRecord?> GetBySlugAsync(string publicSlug, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(publicSlug)) return null;
        var slug = publicSlug.Trim().ToLowerInvariant();
        if (!SlugPattern.IsMatch(slug)) return null;
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, user_id, status, created_at, updated_at
            FROM creator_workspaces
            WHERE public_slug = @slug AND status = 'active';
            """, connection);
        command.Parameters.AddWithValue("slug", slug);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;

        var id = reader.GetGuid(0);
        var userId = reader.GetGuid(1);
        var status = reader.GetString(2);
        var createdAt = reader.GetDateTime(3);
        var updatedAt = reader.GetDateTime(4);
        await reader.CloseAsync();

        var types = new List<string>();
        await using (var typeCmd = new NpgsqlCommand("""
            SELECT creator_type FROM creator_profile_types
            WHERE creator_profile_id = @id ORDER BY creator_type;
            """, connection))
        {
            typeCmd.Parameters.AddWithValue("id", id);
            await using var typeReader = await typeCmd.ExecuteReaderAsync(cancellationToken);
            while (await typeReader.ReadAsync(cancellationToken))
                types.Add(typeReader.GetString(0));
        }

        return new CreatorWorkspaceRecord(
            id, userId, slug, status,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
            types);
    }


    public async Task<string?> ReviewWorkspaceAsync(
        Guid reviewerUserId, Guid workspaceId, string requestedStatus,
        CancellationToken cancellationToken)
    {
        if (reviewerUserId == Guid.Empty) return "invalid_reviewer";
        if (workspaceId == Guid.Empty) return "invalid_workspace";
        if (requestedStatus is not ("active" or "suspended")) return "invalid_review_status";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

            string currentStatus;
            await using (var read = new NpgsqlCommand("""
                SELECT status
                FROM creator_workspaces
                WHERE id = @id
                FOR UPDATE;
                """, connection, transaction))
            {
                read.Parameters.AddWithValue("id", workspaceId);
                var value = await read.ExecuteScalarAsync(cancellationToken);
                if (value is null) return "pending_workspace_not_found";
                currentStatus = Convert.ToString(value) ?? "";
            }

            // A retried review with the same decision is successful without a duplicate audit event.
            if (string.Equals(currentStatus, requestedStatus, StringComparison.Ordinal))
            {
                await transaction.CommitAsync(cancellationToken);
                return null;
            }

            if (!string.Equals(currentStatus, "pending_review", StringComparison.Ordinal))
                return "pending_workspace_not_found";

            await using (var update = new NpgsqlCommand("""
                UPDATE creator_workspaces
                SET status = @status, updated_at = now()
                WHERE id = @id AND status = 'pending_review';
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("id", workspaceId);
                update.Parameters.AddWithValue("status", requestedStatus);
                if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                    return "pending_workspace_not_found";
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES (@id, @actor, NULL, 'creator.workspace_reviewed',
                    'creator_workspace', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", reviewerUserId);
                audit.Parameters.AddWithValue("resource_id", workspaceId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["status"] = requestedStatus }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Creator workspace review failed for {WorkspaceId}", workspaceId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Creator workspace review timed out for {WorkspaceId}", workspaceId);
            return "database_unavailable";
        }
    }

    public async Task<(string? Error)> UpdateStatusAsync(
        Guid workspaceId,
        Guid actorUserId,
        string newStatus,
        bool isSuperAdmin,
        CancellationToken cancellationToken)
    {
        if (workspaceId == Guid.Empty) return "invalid_workspace";
        if (actorUserId == Guid.Empty) return "invalid_actor";
        if (newStatus is not ("draft" or "pending_review" or "active" or "suspended" or "closed"))
            return "invalid_status";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Lock the workspace while checking ownership and recording its transition.
        Guid ownerUserId;
        string currentStatus;
        await using (var ownerCheck = new NpgsqlCommand("""
            SELECT user_id, status
            FROM creator_workspaces
            WHERE id = @id
            FOR UPDATE;
            """, connection, transaction))
        {
            ownerCheck.Parameters.AddWithValue("id", workspaceId);
            await using var reader = await ownerCheck.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return "workspace_not_found";
            ownerUserId = reader.GetGuid(0);
            currentStatus = reader.GetString(1);
        }

        if (!isSuperAdmin && ownerUserId != actorUserId)
            return "forbidden";

        // Only super_admin can activate, suspend, or close a creator workspace.
        if (newStatus is "active" or "suspended" or "closed" && !isSuperAdmin)
            return "forbidden_status_change";

        // A repeated status request is an idempotent no-op.
        if (string.Equals(currentStatus, newStatus, StringComparison.Ordinal))
        {
            await transaction.CommitAsync(cancellationToken);
            return null;
        }

        await using (var update = new NpgsqlCommand("""
            UPDATE creator_workspaces
            SET status = @status, updated_at = now()
            WHERE id = @id;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("id", workspaceId);
            update.Parameters.AddWithValue("status", newStatus);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                return "workspace_not_found";
        }

        await RecordAuditAsync(connection, transaction, actorUserId,
            "creator.workspace_status_changed", "creator_workspace", workspaceId.ToString(),
            new JsonObject
            {
                ["previousStatus"] = currentStatus,
                ["newStatus"] = newStatus,
                ["performedBySuperAdmin"] = isSuperAdmin
            }, cancellationToken);

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public static bool TryNormalizeYouTubeChannelId(string? value, out string normalizedId)
    {
        normalizedId = "";
        var candidate = value?.Trim();
        if (candidate is null
            || !Regex.IsMatch(candidate, @"^UC[A-Za-z0-9_-]{22}$", RegexOptions.CultureInvariant))
            return false;

        normalizedId = candidate;
        return true;
    }

    public static bool TryNormalizeYouTubeChannelUrl(string? value, out string canonicalUrl)
    {
        canonicalUrl = "";
        if (!Uri.TryCreate(value?.Trim(), UriKind.Absolute, out var uri)
            || uri.Scheme != Uri.UriSchemeHttps
            || uri.Port != 443
            || !string.IsNullOrEmpty(uri.UserInfo)
            || !string.IsNullOrEmpty(uri.Query)
            || !string.IsNullOrEmpty(uri.Fragment)
            || !(uri.Host.Equals("youtube.com", StringComparison.OrdinalIgnoreCase)
                || uri.Host.Equals("www.youtube.com", StringComparison.OrdinalIgnoreCase)
                || uri.Host.Equals("m.youtube.com", StringComparison.OrdinalIgnoreCase)))
            return false;

        // Accept only canonical channel address forms, not arbitrary YouTube pages
        // such as videos, playlists, search results, redirects, or account pages.
        var path = uri.AbsolutePath.Trim('/');
        var isHandle = Regex.IsMatch(path, @"^@[A-Za-z0-9._-]{3,30}$", RegexOptions.CultureInvariant);
        var isChannelId = Regex.IsMatch(path, @"^channel/UC[A-Za-z0-9_-]{22}$", RegexOptions.CultureInvariant);
        var isLegacyChannel = Regex.IsMatch(path, @"^(c|user)/[A-Za-z0-9._-]{1,100}$", RegexOptions.CultureInvariant);
        if (!isHandle && !isChannelId && !isLegacyChannel)
            return false;

        canonicalUrl = "https://www.youtube.com/" + path;
        return true;
    }

    public async Task<(CreatorExternalChannelRecord? Channel, string? Error)> LinkYouTubeChannelAsync(
        Guid userId,
        string externalChannelId,
        string channelTitle,
        string channelUrl,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return (null, "invalid_user");
        if (!TryNormalizeYouTubeChannelId(externalChannelId, out var normalizedChannelId))
            return (null, "invalid_channel_id");
        var normalizedTitle = channelTitle?.Trim();
        if (string.IsNullOrWhiteSpace(normalizedTitle) || normalizedTitle.Length > 300)
            return (null, "invalid_channel_title");
        if (!TryNormalizeYouTubeChannelUrl(channelUrl, out var canonicalChannelUrl))
            return (null, "invalid_channel_url");
        if (_dataSource is null) return (null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        Guid workspaceId;
        await using (var ws = new NpgsqlCommand(
            "SELECT id FROM creator_workspaces WHERE user_id = @user_id;", connection, transaction))
        {
            ws.Parameters.AddWithValue("user_id", userId);
            var result = await ws.ExecuteScalarAsync(cancellationToken);
            if (result is null) return (null, "workspace_required");
            workspaceId = (Guid)result;
        }

        var id = Guid.NewGuid();
        try
        {
            await using var insert = new NpgsqlCommand("""
                INSERT INTO creator_external_channels (
                    id, creator_profile_id, provider, external_channel_id,
                    channel_title, channel_url, verification_status, created_at)
                VALUES (
                    @id, @workspace_id, 'youtube', @external_id,
                    @title, @url, 'pending', now())
                RETURNING created_at;
                """, connection, transaction);
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("workspace_id", workspaceId);
            insert.Parameters.AddWithValue("external_id", normalizedChannelId);
            insert.Parameters.AddWithValue("title", normalizedTitle);
            insert.Parameters.AddWithValue("url", canonicalChannelUrl);

            var created = (DateTime)(await insert.ExecuteScalarAsync(cancellationToken) ?? DateTime.UtcNow);
            await RecordAuditAsync(connection, transaction, userId,
                "creator.youtube_channel_linked", "creator_external_channel", id.ToString(),
                new JsonObject { ["externalChannelId"] = normalizedChannelId }, cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (new CreatorExternalChannelRecord(
                id, workspaceId, "youtube", normalizedChannelId,
                normalizedTitle, canonicalChannelUrl, "pending", null,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "channel_already_linked");
        }
    }

    public async Task<IReadOnlyList<CreatorExternalChannelRecord>> ListChannelsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return Array.Empty<CreatorExternalChannelRecord>();
        if (_dataSource is null) return Array.Empty<CreatorExternalChannelRecord>();

        var list = new List<CreatorExternalChannelRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);

        Guid? workspaceId = null;
        await using (var ws = new NpgsqlCommand(
            "SELECT id FROM creator_workspaces WHERE user_id = @user_id;", connection))
        {
            ws.Parameters.AddWithValue("user_id", userId);
            var result = await ws.ExecuteScalarAsync(cancellationToken);
            if (result is null) return list;
            workspaceId = (Guid)result;
        }

        await using var command = new NpgsqlCommand("""
            SELECT id, provider, external_channel_id, channel_title, channel_url,
                   verification_status, verified_at, created_at
            FROM creator_external_channels
            WHERE creator_profile_id = @workspace_id
            ORDER BY created_at DESC;
            """, connection);
        command.Parameters.AddWithValue("workspace_id", workspaceId!.Value);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            list.Add(new CreatorExternalChannelRecord(
                reader.GetGuid(0),
                workspaceId.Value,
                reader.GetString(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.GetString(4),
                reader.GetString(5),
                reader.IsDBNull(6) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc))));
        }

        return list;
    }

    public async Task<IReadOnlyList<CreatorExternalChannelRecord>> ListPendingChannelsAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CreatorExternalChannelRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT c.id, c.creator_profile_id, c.provider, c.external_channel_id,
                   c.channel_title, c.channel_url, c.verification_status,
                   c.verified_at, c.created_at
            FROM creator_external_channels c
            JOIN creator_workspaces w ON w.id = c.creator_profile_id
            WHERE c.verification_status = 'pending'
            ORDER BY c.created_at, c.id
            LIMIT 200;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var channels = new List<CreatorExternalChannelRecord>();
        while (await reader.ReadAsync(cancellationToken))
        {
            channels.Add(new CreatorExternalChannelRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.GetString(5),
                reader.GetString(6),
                reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
        }
        return channels;
    }

    public async Task<string?> ReviewChannelAsync(
        Guid reviewerUserId, Guid channelId, string requestedStatus,
        CancellationToken cancellationToken)
    {
        if (reviewerUserId == Guid.Empty) return "invalid_reviewer";
        if (channelId == Guid.Empty) return "invalid_channel";
        if (requestedStatus is not ("verified" or "rejected"))
            return "invalid_channel_review_status";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            await using (var update = new NpgsqlCommand("""
                UPDATE creator_external_channels
                SET verification_status = @status,
                    verified_at = CASE WHEN @status = 'verified' THEN now() ELSE NULL END
                WHERE id = @id AND verification_status = 'pending';
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("status", requestedStatus);
                update.Parameters.AddWithValue("id", channelId);
                if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
                    return "pending_channel_not_found";
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES (@id, @actor, NULL, 'creator.youtube_channel_reviewed',
                    'creator_external_channel', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", reviewerUserId);
                audit.Parameters.AddWithValue("resource_id", channelId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["verificationStatus"] = requestedStatus }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Creator channel review failed for {ChannelId}", channelId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Creator channel review timed out for {ChannelId}", channelId);
            return "database_unavailable";
        }
    }

    /// <summary>
    /// Ownership check used by API layer to enforce isolation.
    /// </summary>
    public async Task<bool> OwnsWorkspaceAsync(Guid userId, Guid workspaceId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || workspaceId == Guid.Empty) return false;
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT 1 FROM creator_workspaces
            WHERE id = @workspace_id AND user_id = @user_id;
            """, connection);
        command.Parameters.AddWithValue("workspace_id", workspaceId);
        command.Parameters.AddWithValue("user_id", userId);
        return await command.ExecuteScalarAsync(cancellationToken) is not null;
    }
    private static async Task RecordAuditAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, Guid actorUserId,
        string action, string resourceType, string resourceId, JsonObject metadata,
        CancellationToken ct)
    {
        await using var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, NULL, @action, @resource_type, @resource_id, @metadata);
            """, connection, transaction);
        audit.Parameters.AddWithValue("id", Guid.NewGuid());
        audit.Parameters.AddWithValue("actor", actorUserId);
        audit.Parameters.AddWithValue("action", action);
        audit.Parameters.AddWithValue("resource_type", resourceType);
        audit.Parameters.AddWithValue("resource_id", resourceId);
        audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
            metadata.ToJsonString();
        await audit.ExecuteNonQueryAsync(ct);
    }


}
