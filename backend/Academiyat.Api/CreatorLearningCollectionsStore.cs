using Npgsql;

namespace Academiyat.Api;

public sealed record CreatorPlaylistRecord(
    Guid Id,
    Guid CreatorWorkspaceId,
    string Title,
    string Description,
    string SourcePlaylistId,
    string SourceUrl,
    string Status,
    string VerificationStatus,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record CreatorPlaylistItemRecord(
    Guid Id,
    Guid PlaylistId,
    string ExternalVideoId,
    string CanonicalUrl,
    string Title,
    string Description,
    int Position,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record CreatorPublicPlaylist(
    CreatorPlaylistRecord Playlist,
    IReadOnlyList<CreatorPlaylistItemRecord> Items);

/// <summary>
/// Stores manually curated references to YouTube playlists/videos. It never downloads,
/// re-hosts, or claims ownership of third-party videos.
/// </summary>
public sealed class CreatorLearningCollectionsStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public bool IsAvailable => _dataSource is not null;

    public CreatorLearningCollectionsStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null)
            await _dataSource.DisposeAsync();
    }

    private static bool IsSafeYouTubeUri(Uri uri, params string[] allowedHosts) =>
        uri.Scheme == Uri.UriSchemeHttps
        && uri.Port == 443
        && string.IsNullOrEmpty(uri.UserInfo)
        && string.IsNullOrEmpty(uri.Fragment)
        && allowedHosts.Contains(uri.Host, StringComparer.OrdinalIgnoreCase);

    public static bool TryNormalizePlaylistUrl(
        string? value, out string canonicalUrl, out string playlistId)
    {
        canonicalUrl = "";
        playlistId = "";
        if (!Uri.TryCreate(value?.Trim(), UriKind.Absolute, out var uri)
            || !IsSafeYouTubeUri(uri, "youtube.com", "www.youtube.com", "m.youtube.com")
            || !uri.AbsolutePath.Equals("/playlist", StringComparison.OrdinalIgnoreCase))
            return false;

        string? candidate = null;
        foreach (var pair in uri.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = pair.Split('=', 2);
            if (parts.Length != 2)
                return false;
            var key = Uri.UnescapeDataString(parts[0]);
            if (!key.Equals("list", StringComparison.OrdinalIgnoreCase))
                continue;
            if (candidate is not null)
                return false;

            candidate = Uri.UnescapeDataString(parts[1]);
        }

        if (candidate is null
            || candidate.Length is < 1 or > 128
            || !candidate.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
            return false;

        playlistId = candidate;
        canonicalUrl = $"https://www.youtube.com/playlist?list={Uri.EscapeDataString(candidate)}";
        return true;
    }

    public static bool TryNormalizeVideoUrl(
        string? value, out string canonicalUrl, out string videoId)
    {
        canonicalUrl = "";
        videoId = "";
        if (!Uri.TryCreate(value?.Trim(), UriKind.Absolute, out var uri)
            || !IsSafeYouTubeUri(uri, "youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"))
            return false;

        string? candidate = null;
        if (uri.Host.Equals("youtu.be", StringComparison.OrdinalIgnoreCase))
        {
            var segments = uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
            if (segments.Length == 1)
                candidate = segments[0];
        }
        else if (uri.AbsolutePath.Equals("/watch", StringComparison.OrdinalIgnoreCase))
        {
            foreach (var pair in uri.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                var parts = pair.Split('=', 2);
                if (parts.Length != 2)
                    return false;
                if (!Uri.UnescapeDataString(parts[0]).Equals("v", StringComparison.OrdinalIgnoreCase))
                    continue;
                if (candidate is not null)
                    return false;
                candidate = Uri.UnescapeDataString(parts[1]);
            }
        }
        else
        {
            var segments = uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
            if (segments.Length == 2
                && (segments[0].Equals("embed", StringComparison.OrdinalIgnoreCase)
                    || segments[0].Equals("shorts", StringComparison.OrdinalIgnoreCase)))
                candidate = segments[1];
        }

        if (candidate is null || candidate.Length != 11
            || !candidate.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
            return false;

        videoId = candidate;
        canonicalUrl = $"https://www.youtube.com/watch?v={Uri.EscapeDataString(candidate)}";
        return true;
    }

    public async Task<(CreatorPlaylistRecord? Playlist, string? Error)> CreatePlaylistAsync(
        Guid userId, string title, string? description, string sourceUrl, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(title) || title.Trim().Length > 200)
            return (null, "invalid_title");
        if ((description?.Length ?? 0) > 4000)
            return (null, "description_too_long");
        if (!TryNormalizePlaylistUrl(sourceUrl, out var canonicalUrl, out var sourcePlaylistId))
            return (null, "invalid_youtube_playlist_url");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        Guid workspaceId;
        await using (var workspace = new NpgsqlCommand("""
            SELECT id FROM creator_workspaces WHERE user_id = @user_id;
            """, connection, transaction))
        {
            workspace.Parameters.AddWithValue("user_id", userId);
            var result = await workspace.ExecuteScalarAsync(ct);
            if (result is not Guid id) return (null, "creator_workspace_required");
            workspaceId = id;
        }

        var id = Guid.NewGuid();
        try
        {
            await using var command = new NpgsqlCommand("""
                INSERT INTO creator_playlists (
                    id, creator_workspace_id, title, description, source_playlist_id,
                    source_url, status, verification_status, created_at, updated_at)
                VALUES (
                    @id, @workspace_id, @title, @description, @playlist_id,
                    @source_url, 'draft', 'unverified', now(), now())
                RETURNING created_at, updated_at;
                """, connection, transaction);
            command.Parameters.AddWithValue("id", id);
            command.Parameters.AddWithValue("workspace_id", workspaceId);
            command.Parameters.AddWithValue("title", title.Trim());
            command.Parameters.AddWithValue("description", description?.Trim() ?? "");
            command.Parameters.AddWithValue("playlist_id", sourcePlaylistId);
            command.Parameters.AddWithValue("source_url", canonicalUrl);

            DateTime createdAt;
            DateTime updatedAt;
            await using (var reader = await command.ExecuteReaderAsync(ct))
            {
                if (!await reader.ReadAsync(ct)) return (null, "playlist_create_failed");
                createdAt = reader.GetDateTime(0);
                updatedAt = reader.GetDateTime(1);
            }
            await RecordAuditAsync(connection, transaction, userId,
                "creator.playlist_created", "creator_playlist", id.ToString(),
                new JsonObject { ["verificationStatus"] = "unverified" }, ct);
            await transaction.CommitAsync(ct);
            return (new CreatorPlaylistRecord(
                id, workspaceId, title.Trim(), description?.Trim() ?? "",
                sourcePlaylistId, canonicalUrl, "draft", "unverified",
                new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "playlist_already_added");
        }
    }

    public async Task<(IReadOnlyList<CreatorPlaylistRecord> Playlists, string? Error)> ListOwnedPlaylistsWithStatusAsync(
        Guid userId, CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<CreatorPlaylistRecord>(), "database_unavailable");
        if (userId == Guid.Empty) return (Array.Empty<CreatorPlaylistRecord>(), "invalid_user_id");
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT p.id, p.creator_workspace_id, p.title, p.description,
                       p.source_playlist_id, p.source_url, p.status, p.verification_status, p.created_at, p.updated_at
                FROM creator_playlists p
                JOIN creator_workspaces w ON w.id = p.creator_workspace_id
                WHERE w.user_id = @user_id
                ORDER BY p.updated_at DESC, p.id;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var items = new List<CreatorPlaylistRecord>();
            while (await reader.ReadAsync(ct)) items.Add(ReadPlaylist(reader));
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorPlaylistRecord>(), "database_unavailable");
        }
    }


    public async Task<(IReadOnlyList<CreatorPlaylistItemRecord> Items, string? Error)> ListOwnedItemsWithStatusAsync(
        Guid userId, Guid playlistId, CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<CreatorPlaylistItemRecord>(), "database_unavailable");
        if (userId == Guid.Empty || playlistId == Guid.Empty)
            return (Array.Empty<CreatorPlaylistItemRecord>(), "invalid_identifier");
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT i.id, i.playlist_id, i.external_video_id, i.canonical_url,
                       i.title, i.description, i.position, i.created_at, i.updated_at
                FROM creator_playlist_items i
                JOIN creator_playlists p ON p.id = i.playlist_id
                JOIN creator_workspaces w ON w.id = p.creator_workspace_id
                WHERE w.user_id = @user_id AND p.id = @playlist_id
                ORDER BY i.position, i.id;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("playlist_id", playlistId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var items = new List<CreatorPlaylistItemRecord>();
            while (await reader.ReadAsync(ct)) items.Add(ReadPlaylistItem(reader));
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorPlaylistItemRecord>(), "database_unavailable");
        }
    }


    public async Task<(CreatorPlaylistItemRecord? Item, string? Error)> AddItemAsync(
        Guid userId, Guid playlistId, string videoUrl, string title,
        string? description, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(title) || title.Trim().Length > 200)
            return (null, "invalid_title");
        if ((description?.Length ?? 0) > 4000)
            return (null, "description_too_long");
        if (!TryNormalizeVideoUrl(videoUrl, out var canonicalUrl, out var videoId))
            return (null, "invalid_youtube_video_url");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            string status;
            await using (var playlist = new NpgsqlCommand("""
                SELECT p.status
                FROM creator_playlists p
                JOIN creator_workspaces w ON w.id = p.creator_workspace_id
                WHERE p.id = @playlist_id AND w.user_id = @user_id
                FOR UPDATE OF p;
                """, connection, transaction))
            {
                playlist.Parameters.AddWithValue("playlist_id", playlistId);
                playlist.Parameters.AddWithValue("user_id", userId);
                var result = await playlist.ExecuteScalarAsync(ct);
                if (result is not string value) return (null, "playlist_not_found");
                status = value;
            }
            if (status != "draft") return (null, "playlist_locked");

            int position;
            await using (var max = new NpgsqlCommand("""
                SELECT COALESCE(MAX(position) + 1, 0)
                FROM creator_playlist_items WHERE playlist_id = @playlist_id;
                """, connection, transaction))
            {
                max.Parameters.AddWithValue("playlist_id", playlistId);
                position = Convert.ToInt32(await max.ExecuteScalarAsync(ct));
            }
            if (position >= 500) return (null, "playlist_item_limit_reached");

            var id = Guid.NewGuid();
            await using var insert = new NpgsqlCommand("""
                INSERT INTO creator_playlist_items (
                    id, playlist_id, external_video_id, canonical_url,
                    title, description, position, created_at, updated_at)
                VALUES (
                    @id, @playlist_id, @video_id, @url,
                    @title, @description, @position, now(), now())
                RETURNING created_at, updated_at;
                """, connection, transaction);
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("playlist_id", playlistId);
            insert.Parameters.AddWithValue("video_id", videoId);
            insert.Parameters.AddWithValue("url", canonicalUrl);
            insert.Parameters.AddWithValue("title", title.Trim());
            insert.Parameters.AddWithValue("description", description?.Trim() ?? "");
            insert.Parameters.AddWithValue("position", position);
            await using var reader = await insert.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "playlist_item_create_failed");
            var createdAt = reader.GetDateTime(0);
            var updatedAt = reader.GetDateTime(1);
            await reader.CloseAsync();
            await RecordAuditAsync(connection, transaction, userId,
                "creator.playlist_item_added", "creator_playlist_item", id.ToString(),
                new JsonObject { ["playlistId"] = playlistId.ToString(), ["videoId"] = videoId }, ct);
            await transaction.CommitAsync(ct);

            return (new CreatorPlaylistItemRecord(
                id, playlistId, videoId, canonicalUrl, title.Trim(),
                description?.Trim() ?? "", position,
                new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(ct);
            return (null, "video_already_added");
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<string?> ReorderItemsAsync(
        Guid userId, Guid playlistId, IReadOnlyList<Guid> orderedItemIds, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (orderedItemIds.Count > 500 || orderedItemIds.Distinct().Count() != orderedItemIds.Count)
            return "invalid_item_order";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            string status;
            await using (var playlist = new NpgsqlCommand("""
                SELECT p.status
                FROM creator_playlists p
                JOIN creator_workspaces w ON w.id = p.creator_workspace_id
                WHERE p.id = @playlist_id AND w.user_id = @user_id
                FOR UPDATE OF p;
                """, connection, transaction))
            {
                playlist.Parameters.AddWithValue("playlist_id", playlistId);
                playlist.Parameters.AddWithValue("user_id", userId);
                var result = await playlist.ExecuteScalarAsync(ct);
                if (result is not string value) return "playlist_not_found";
                status = value;
            }
            if (status != "draft") return "playlist_locked";

            var actualIds = new List<Guid>();
            await using (var select = new NpgsqlCommand("""
                SELECT id FROM creator_playlist_items
                WHERE playlist_id = @playlist_id
                ORDER BY position, id;
                """, connection, transaction))
            {
                select.Parameters.AddWithValue("playlist_id", playlistId);
                await using var reader = await select.ExecuteReaderAsync(ct);
                while (await reader.ReadAsync(ct)) actualIds.Add(reader.GetGuid(0));
            }
            if (actualIds.Count != orderedItemIds.Count
                || !actualIds.ToHashSet().SetEquals(orderedItemIds))
                return "item_order_must_include_all_playlist_items";
            if (actualIds.SequenceEqual(orderedItemIds))
                return null;

            await using (var shift = new NpgsqlCommand("""
                UPDATE creator_playlist_items
                SET position = position + 1000000, updated_at = now()
                WHERE playlist_id = @playlist_id;
                """, connection, transaction))
            {
                shift.Parameters.AddWithValue("playlist_id", playlistId);
                await shift.ExecuteNonQueryAsync(ct);
            }

            for (var position = 0; position < orderedItemIds.Count; position++)
            {
                await using var update = new NpgsqlCommand("""
                    UPDATE creator_playlist_items
                    SET position = @position, updated_at = now()
                    WHERE id = @item_id AND playlist_id = @playlist_id;
                    """, connection, transaction);
                update.Parameters.AddWithValue("position", position);
                update.Parameters.AddWithValue("item_id", orderedItemIds[position]);
                update.Parameters.AddWithValue("playlist_id", playlistId);
                await update.ExecuteNonQueryAsync(ct);
            }

            await RecordAuditAsync(connection, transaction, userId,
                "creator.playlist_reordered", "creator_playlist", playlistId.ToString(),
                new JsonObject { ["itemCount"] = orderedItemIds.Count }, ct);
            await transaction.CommitAsync(ct);
            return null;
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<string?> SubmitForReviewAsync(Guid userId, Guid playlistId, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_playlists p
            SET status = 'submitted', updated_at = now()
            FROM creator_workspaces w
            WHERE p.creator_workspace_id = w.id
              AND w.user_id = @user_id
              AND w.status = 'active'
              AND p.id = @playlist_id
              AND p.status = 'draft'
              AND EXISTS (
                  SELECT 1 FROM creator_playlist_items i WHERE i.playlist_id = p.id
              );
            """, connection, transaction);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("playlist_id", playlistId);
        var changed = await command.ExecuteNonQueryAsync(ct);
        if (changed != 1) return "active_creator_and_nonempty_draft_playlist_required";
        await RecordAuditAsync(connection, transaction, userId,
            "creator.playlist_submitted", "creator_playlist", playlistId.ToString(),
            new JsonObject { ["status"] = "submitted" }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<(IReadOnlyList<CreatorPlaylistRecord> Playlists, string? Error)> ListSubmittedPlaylistsWithStatusAsync(
        CancellationToken ct)
    {
        if (_dataSource is null) return (Array.Empty<CreatorPlaylistRecord>(), "database_unavailable");
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT id, creator_workspace_id, title, description, source_playlist_id,
                       source_url, status, verification_status, created_at, updated_at
                FROM creator_playlists
                WHERE status = 'submitted'
                ORDER BY created_at, id
                LIMIT 200;
                """, connection);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var playlists = new List<CreatorPlaylistRecord>();
            while (await reader.ReadAsync(ct)) playlists.Add(ReadPlaylist(reader));
            return (playlists, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<CreatorPlaylistRecord>(), "database_unavailable");
        }
    }


    public async Task<(IReadOnlyList<CreatorPlaylistItemRecord>? Items, string? Error)> ListSubmittedPlaylistItemsWithStatusAsync(
        Guid playlistId, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (playlistId == Guid.Empty) return (null, "invalid_playlist_id");
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using (var playlistCheck = new NpgsqlCommand("""
                SELECT EXISTS(
                    SELECT 1 FROM creator_playlists
                    WHERE id = @playlist_id AND status = 'submitted');
                """, connection))
            {
                playlistCheck.Parameters.AddWithValue("playlist_id", playlistId);
                if (await playlistCheck.ExecuteScalarAsync(ct) is not true)
                    return (null, null);
            }

            await using var command = new NpgsqlCommand("""
                SELECT i.id, i.playlist_id, i.external_video_id, i.canonical_url,
                       i.title, i.description, i.position, i.created_at, i.updated_at
                FROM creator_playlist_items i
                WHERE i.playlist_id = @playlist_id
                ORDER BY i.position, i.id;
                """, connection);
            command.Parameters.AddWithValue("playlist_id", playlistId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            var items = new List<CreatorPlaylistItemRecord>();
            while (await reader.ReadAsync(ct))
                items.Add(ReadPlaylistItem(reader));
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }


    public async Task<string?> ReviewPlaylistAsync(
        Guid reviewerId, Guid playlistId, string requestedStatus, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (requestedStatus is not ("published" or "suspended"))
            return "invalid_review_status";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_playlists
            SET status = @status, updated_at = now()
            WHERE id = @id AND status = 'submitted';
            """, connection, transaction);
        command.Parameters.AddWithValue("status", requestedStatus);
        command.Parameters.AddWithValue("id", playlistId);
        var changed = await command.ExecuteNonQueryAsync(ct);
        if (changed != 1) return "submitted_playlist_not_found";
        await RecordAuditAsync(connection, transaction, reviewerId,
            "creator.playlist_reviewed", "creator_playlist", playlistId.ToString(),
            new JsonObject { ["status"] = requestedStatus }, ct);
        await transaction.CommitAsync(ct);
        return null;
    }

    public async Task<CreatorPublicPlaylist?> GetPublishedPlaylistAsync(
        string publicSlug, Guid playlistId, CancellationToken ct)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(publicSlug)) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        CreatorPlaylistRecord? playlist;
        await using (var command = new NpgsqlCommand("""
            SELECT p.id, p.creator_workspace_id, p.title, p.description,
                   p.source_playlist_id, p.source_url, p.status, p.verification_status, p.created_at, p.updated_at
            FROM creator_playlists p
            JOIN creator_workspaces w ON w.id = p.creator_workspace_id
            WHERE w.public_slug = @slug AND w.status = 'active'
              AND p.id = @playlist_id AND p.status = 'published';
            """, connection))
        {
            command.Parameters.AddWithValue("slug", publicSlug.Trim().ToLowerInvariant());
            command.Parameters.AddWithValue("playlist_id", playlistId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return null;
            playlist = ReadPlaylist(reader);
        }

        var items = new List<CreatorPlaylistItemRecord>();
        await using (var command = new NpgsqlCommand("""
            SELECT id, playlist_id, external_video_id, canonical_url,
                   title, description, position, created_at, updated_at
            FROM creator_playlist_items
            WHERE playlist_id = @playlist_id
            ORDER BY position, id;
            """, connection))
        {
            command.Parameters.AddWithValue("playlist_id", playlistId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct)) items.Add(ReadPlaylistItem(reader));
        }
        return new CreatorPublicPlaylist(playlist!, items);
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
        audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
            metadata.ToJsonString();
        await audit.ExecuteNonQueryAsync(ct);
    }

    private static CreatorPlaylistRecord ReadPlaylist(NpgsqlDataReader reader) => new(
        reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
        reader.GetString(4), reader.GetString(5), reader.GetString(6), reader.GetString(7),
        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)));

    private static CreatorPlaylistItemRecord ReadPlaylistItem(NpgsqlDataReader reader) => new(
        reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
        reader.GetString(4), reader.GetString(5), reader.GetInt32(6),
        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)));
}
