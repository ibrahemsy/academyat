using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

public sealed record CreatorWorkspaceRecord(
    Guid Id,
    Guid UserId,
    string PublicSlug,
    string Status,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    IReadOnlyList<string> CreatorTypes,
    string? ReviewNotes = null,
    DateTimeOffset? ReviewedAt = null);

public sealed record AdminCreatorWorkspaceRecord(
    Guid Id,
    Guid UserId,
    string Email,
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

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null)
            await _dataSource.DisposeAsync();
    }

    public async Task<bool> EnsureEducatorProfileAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO educator_profiles (user_id)
            SELECT id FROM academy_users
            WHERE id = @user_id AND is_active = true
            ON CONFLICT (user_id) DO NOTHING;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        await command.ExecuteNonQueryAsync(cancellationToken);

        await using var check = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM educator_profiles WHERE user_id = @user_id);",
            connection);
        check.Parameters.AddWithValue("user_id", userId);
        return (bool)(await check.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<(CreatorWorkspaceRecord? Workspace, string? Error)> CreateWorkspaceAsync(
        Guid userId,
        string publicSlug,
        IReadOnlyList<string> creatorTypes,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(publicSlug))
            return (null, "invalid_slug");

        var slug = publicSlug.Trim().ToLowerInvariant();
        if (!SlugPattern.IsMatch(slug))
            return (null, "invalid_slug_format");

        var allowedTypes = new HashSet<string>
        {
            "independent_teacher", "professional_trainer", "private_tutor",
            "university_lecturer", "youtube_educator"
        };
        if (creatorTypes is null || creatorTypes.Count == 0)
            return (null, "at_least_one_creator_type_required");
        // Bound both collection size and individual values before normalization.
        // Reject malformed entries instead of silently dropping them from the request.
        if (creatorTypes.Count > 25)
            return (null, "too_many_creator_types");
        if (creatorTypes.Any(t => string.IsNullOrWhiteSpace(t) || t.Length > 64))
            return (null, "invalid_creator_type");

        // Repeated values should not be mistaken for too many selected creator types.
        var requestedTypes = creatorTypes
            .Select(t => t.Trim().ToLowerInvariant())
            .Distinct(StringComparer.Ordinal)
            .ToArray();

        if (requestedTypes.Length == 0)
            return (null, "at_least_one_creator_type_required");
        if (requestedTypes.Length > allowedTypes.Count)
            return (null, "too_many_creator_types");
        if (requestedTypes.Any(type => !allowedTypes.Contains(type)))
            return (null, "invalid_creator_type");

        var types = requestedTypes;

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

    public async Task<IReadOnlyList<AdminCreatorWorkspaceRecord>> ListPendingReviewAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<AdminCreatorWorkspaceRecord>();
        var workspaces = new List<AdminCreatorWorkspaceRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT w.id, w.user_id, u.email, w.public_slug, w.status,
                   w.created_at, w.updated_at,
                   COALESCE(array_agg(DISTINCT t.creator_type)
                       FILTER (WHERE t.creator_type IS NOT NULL), ARRAY[]::text[])
            FROM creator_workspaces w
            JOIN educator_profiles ep ON ep.user_id = w.user_id
            JOIN academy_users u ON u.id = ep.user_id
            LEFT JOIN creator_profile_types t ON t.creator_profile_id = w.id
            WHERE w.status = 'pending_review'
            GROUP BY w.id, w.user_id, u.email, w.public_slug, w.status,
                     w.created_at, w.updated_at
            ORDER BY w.created_at ASC
            LIMIT 500;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            workspaces.Add(new AdminCreatorWorkspaceRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                reader.GetString(3), reader.GetString(4),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                reader.GetFieldValue<string[]>(7)));
        }
        return workspaces;
    }

    public async Task<CreatorWorkspaceRecord?> GetByUserIdAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, public_slug, status, created_at, updated_at, review_notes, reviewed_at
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
        var reviewNotes = reader.IsDBNull(5) ? null : reader.GetString(5);
        var reviewedAt = reader.IsDBNull(6)
            ? (DateTimeOffset?)null
            : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc));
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
            types, reviewNotes, reviewedAt);
    }

    public async Task<CreatorWorkspaceRecord?> GetBySlugAsync(string publicSlug, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(publicSlug)) return null;

        var slug = publicSlug.Trim().ToLowerInvariant();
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

    public async Task<string?> ResubmitWorkspaceAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_workspaces
            SET status = 'pending_review',
                review_notes = NULL,
                reviewed_by = NULL,
                reviewed_at = NULL,
                updated_at = now()
            WHERE user_id = @user_id AND status IN ('rejected', 'draft')
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        if (await command.ExecuteScalarAsync(cancellationToken) is not null) return null;

        await using var exists = new NpgsqlCommand(
            "SELECT status FROM creator_workspaces WHERE user_id = @user_id;", connection);
        exists.Parameters.AddWithValue("user_id", userId);
        var status = await exists.ExecuteScalarAsync(cancellationToken) as string;
        return status is null ? "workspace_not_found" : "workspace_not_resubmittable";
    }

    public async Task<string?> ReviewWorkspaceAsync(
        Guid workspaceId, Guid reviewerUserId, string decision, string? notes,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (decision is not ("approve" or "reject")) return "invalid_review_decision";
        var normalizedNotes = notes?.Trim();
        if (decision == "reject" && string.IsNullOrWhiteSpace(normalizedNotes))
            return "review_rejection_reason_required";
        if (normalizedNotes?.Length > 2000) return "review_notes_too_long";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_workspaces
            SET status = @status,
                review_notes = @notes,
                reviewed_by = @reviewer,
                reviewed_at = now(),
                updated_at = now()
            WHERE id = @id AND status = 'pending_review'
              AND user_id <> @reviewer
            RETURNING user_id;
            """, connection);
        command.Parameters.AddWithValue("id", workspaceId);
        command.Parameters.AddWithValue("reviewer", reviewerUserId);
        command.Parameters.AddWithValue("status", decision == "approve" ? "active" : "rejected");
        command.Parameters.AddWithValue("notes", (object?)normalizedNotes ?? DBNull.Value);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is not null) return null;

        await using var exists = new NpgsqlCommand(
            "SELECT status, user_id FROM creator_workspaces WHERE id = @id;", connection);
        exists.Parameters.AddWithValue("id", workspaceId);
        await using var reader = await exists.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return "workspace_not_found";
        if (reader.GetGuid(1) == reviewerUserId) return "creator_cannot_review_own_workspace";
        return "workspace_not_awaiting_review";
    }

    public async Task<(string? Error)> UpdateStatusAsync(
        Guid workspaceId,
        Guid actorUserId,
        string newStatus,
        bool isSuperAdmin,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (newStatus is not ("draft" or "pending_review" or "active" or "suspended" or "closed"))
            return "invalid_status";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);

        // Ownership or super_admin
        await using (var ownerCheck = new NpgsqlCommand("""
            SELECT user_id FROM creator_workspaces WHERE id = @id;
            """, connection))
        {
            ownerCheck.Parameters.AddWithValue("id", workspaceId);
            var owner = await ownerCheck.ExecuteScalarAsync(cancellationToken);
            if (owner is null) return "workspace_not_found";
            if (!isSuperAdmin && (Guid)owner != actorUserId)
                return "forbidden";
        }

        // Only super_admin can set active/suspended/closed from pending_review
        if (newStatus is "active" or "suspended" or "closed" && !isSuperAdmin)
            return "forbidden_status_change";

        await using var update = new NpgsqlCommand("""
            UPDATE creator_workspaces
            SET status = @status, updated_at = now()
            WHERE id = @id;
            """, connection);
        update.Parameters.AddWithValue("id", workspaceId);
        update.Parameters.AddWithValue("status", newStatus);
        await update.ExecuteNonQueryAsync(cancellationToken);
        return null;
    }

    public async Task<(CreatorExternalChannelRecord? Channel, string? Error)> LinkYouTubeChannelAsync(
        Guid userId,
        string externalChannelId,
        string channelTitle,
        string channelUrl,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(externalChannelId) || externalChannelId.Length > 128)
            return (null, "invalid_channel_id");
        if (string.IsNullOrWhiteSpace(channelTitle) || channelTitle.Length > 300)
            return (null, "invalid_channel_title");
        if (!IsValidYouTubeChannelUrl(channelUrl))
            return (null, "invalid_channel_url");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);

        Guid workspaceId;
        await using (var ws = new NpgsqlCommand(
            "SELECT id FROM creator_workspaces WHERE user_id = @user_id;", connection))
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
                """, connection);
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("workspace_id", workspaceId);
            insert.Parameters.AddWithValue("external_id", externalChannelId.Trim());
            insert.Parameters.AddWithValue("title", channelTitle.Trim());
            insert.Parameters.AddWithValue("url", channelUrl.Trim());

            var created = (DateTime)(await insert.ExecuteScalarAsync(cancellationToken) ?? DateTime.UtcNow);
            return (new CreatorExternalChannelRecord(
                id, workspaceId, "youtube", externalChannelId.Trim(),
                channelTitle.Trim(), channelUrl.Trim(), "pending", null,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "channel_already_linked");
        }
    }


    public static bool IsValidYouTubeChannelUrl(string? channelUrl)
    {
        if (string.IsNullOrWhiteSpace(channelUrl) || channelUrl.Length > 2048
            || !Uri.TryCreate(channelUrl.Trim(), UriKind.Absolute, out var uri))
            return false;

        // Only accept HTTPS links hosted by YouTube; reject lookalike domains,
        // embedded credentials, and non-standard ports.
        if (uri.Scheme != Uri.UriSchemeHttps || !string.IsNullOrEmpty(uri.UserInfo)
            || !uri.IsDefaultPort)
            return false;

        var host = uri.IdnHost.TrimEnd('.').ToLowerInvariant();
        if (host is not ("youtube.com" or "www.youtube.com" or "m.youtube.com"))
            return false;

        // This endpoint links creator channels, not arbitrary YouTube videos.
        var path = uri.AbsolutePath.Trim('/');
        if (path.StartsWith("@", StringComparison.Ordinal))
            return path.Length > 1;

        var segments = path.Split('/', StringSplitOptions.RemoveEmptyEntries);
        return segments.Length == 2
            && segments[1].Length > 0
            && segments[0] is "channel" or "c" or "user";
    }

    public async Task<IReadOnlyList<CreatorExternalChannelRecord>> ListChannelsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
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

    /// <summary>
    /// Ownership check used by API layer to enforce isolation.
    /// </summary>
    public async Task<bool> OwnsWorkspaceAsync(Guid userId, Guid workspaceId, CancellationToken cancellationToken)
    {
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
    public async Task<(Guid? RequestId, string? Error)> CreatePayoutRequestAsync(
        Guid userId, string currencyCode, long amountMinor, string payoutProvider,
        string destinationReference, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(currencyCode)
            || !System.Text.RegularExpressions.Regex.IsMatch(currencyCode.Trim().ToUpperInvariant(), "^[A-Z]{3}$"))
            return (null, "invalid_currency");
        if (!CreatorPayoutAmountPolicy.IsValid(amountMinor))
            return (null, "invalid_payout_amount");
        var provider = payoutProvider?.Trim().ToLowerInvariant() ?? string.Empty;
        if (provider is not ("bank_transfer" or "paypal" or "wise" or "local_wallet" or "other"))
            return (null, "invalid_payout_provider");
        var destination = destinationReference?.Trim() ?? string.Empty;
        if (destination.Length is < 3 or > 250)
            return (null, "invalid_payout_destination");

        var currency = currencyCode.Trim().ToUpperInvariant();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            Guid workspaceId;
            await using (var workspace = new NpgsqlCommand("""
                SELECT id FROM creator_workspaces
                WHERE user_id = @user AND status = 'active'
                FOR UPDATE;
                """, connection, transaction))
            {
                workspace.Parameters.AddWithValue("user", userId);
                var value = await workspace.ExecuteScalarAsync(cancellationToken);
                if (value is not Guid id) return (null, "active_creator_workspace_required");
                workspaceId = id;
            }

            long available;
            await using (var balance = new NpgsqlCommand("""
                SELECT COALESCE(SUM(creator_amount_minor), 0)::bigint
                FROM marketplace_commission_entries
                WHERE creator_profile_id = @workspace
                  AND currency_code = @currency
                  AND status = 'available'
                  AND (available_at IS NULL OR available_at <= now());
                """, connection, transaction))
            {
                balance.Parameters.AddWithValue("workspace", workspaceId);
                balance.Parameters.AddWithValue("currency", currency);
                available = Convert.ToInt64(await balance.ExecuteScalarAsync(cancellationToken) ?? 0L);
            }

            long reserved;
            await using (var pending = new NpgsqlCommand("""
                SELECT COALESCE(SUM(amount_minor), 0)::bigint
                FROM creator_payout_requests
                WHERE creator_profile_id = @workspace
                  AND currency_code = @currency
                  AND status IN ('requested','under_review','approved','processing','paid');
                """, connection, transaction))
            {
                pending.Parameters.AddWithValue("workspace", workspaceId);
                pending.Parameters.AddWithValue("currency", currency);
                reserved = Convert.ToInt64(await pending.ExecuteScalarAsync(cancellationToken) ?? 0L);
            }

            if (amountMinor > Math.Max(0L, available - reserved))
                return (null, "insufficient_available_balance");

            var requestId = Guid.NewGuid();
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO creator_payout_requests
                    (id, creator_profile_id, currency_code, amount_minor,
                     payout_provider, destination_reference, status)
                VALUES (@id, @workspace, @currency, @amount, @provider, @destination, 'requested');
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", requestId);
                insert.Parameters.AddWithValue("workspace", workspaceId);
                insert.Parameters.AddWithValue("currency", currency);
                insert.Parameters.AddWithValue("amount", amountMinor);
                insert.Parameters.AddWithValue("provider", provider);
                insert.Parameters.AddWithValue("destination", destination);
                await insert.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return (requestId, null);
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<IReadOnlyList<object>> ListAdminPayoutRequestsAsync(
        string? status, int limit, int offset, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        var allowed = new HashSet<string>(StringComparer.Ordinal)
            { "requested", "under_review", "approved", "processing", "paid", "rejected", "failed", "cancelled" };
        if (!string.IsNullOrWhiteSpace(status) && !allowed.Contains(status)) return [];
        var rows = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.id, p.creator_profile_id, w.user_id, u.email,
                   w.public_slug, p.currency_code, p.amount_minor,
                   p.payout_provider, p.destination_reference, p.status,
                   p.reviewed_by, p.provider_payout_reference,
                   p.created_at, p.updated_at
            FROM creator_payout_requests p
            JOIN creator_workspaces w ON w.id = p.creator_profile_id
            JOIN academy_users u ON u.id = w.user_id
            WHERE (@status IS NULL OR p.status = @status)
            ORDER BY p.created_at ASC, p.id ASC
            LIMIT @limit OFFSET @offset;
            """, connection);
        command.Parameters.AddWithValue("status", NpgsqlTypes.NpgsqlDbType.Text, (object?)status ?? DBNull.Value);
        command.Parameters.AddWithValue("limit", Math.Clamp(limit, 1, 100));
        command.Parameters.AddWithValue("offset", Math.Max(0, offset));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            rows.Add(new
            {
                id = reader.GetGuid(0),
                creatorProfileId = reader.GetGuid(1),
                userId = reader.GetGuid(2),
                email = reader.GetString(3),
                publicSlug = reader.GetString(4),
                currencyCode = reader.GetString(5).Trim(),
                amountMinor = reader.GetInt64(6),
                payoutProvider = reader.GetString(7),
                destinationReference = reader.GetString(8),
                status = reader.GetString(9),
                reviewedBy = reader.IsDBNull(10) ? (Guid?)null : reader.GetGuid(10),
                providerPayoutReference = reader.IsDBNull(11) ? null : reader.GetString(11),
                createdAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc)),
                updatedAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))
            });
        }
        return rows;
    }

    public async Task<string?> ReviewPayoutRequestAsync(
        Guid requestId, Guid reviewerId, string newStatus, string? providerReference,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (newStatus is not ("under_review" or "approved" or "processing" or "paid" or "rejected" or "failed"))
            return "invalid_payout_status";
        var reference = string.IsNullOrWhiteSpace(providerReference) ? null : providerReference.Trim();
        if (reference?.Length > 180) return "invalid_provider_reference";
        if (newStatus == "paid" && string.IsNullOrWhiteSpace(reference))
            return "provider_reference_required_for_paid";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT status, creator_profile_id, currency_code, amount_minor
            FROM creator_payout_requests WHERE id = @id FOR UPDATE;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", requestId);
        string current;
        Guid workspaceId;
        string currency;
        long amount;
        await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
        {
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(CancellationToken.None);
                return "payout_request_not_found";
            }
            current = reader.GetString(0);
            workspaceId = reader.GetGuid(1);
            currency = reader.GetString(2).Trim();
            amount = reader.GetInt64(3);
        }

        var permitted = current switch
        {
            "requested" => newStatus is "under_review" or "rejected",
            "under_review" => newStatus is "approved" or "rejected",
            "approved" => newStatus is "processing" or "rejected",
            "processing" => newStatus is "paid" or "failed",
            _ => false
        };
        if (!permitted)
        {
            await transaction.RollbackAsync(CancellationToken.None);
            return "invalid_payout_transition";
        }

        // Serialize payout settlement with new payout requests for this creator.
        // Both flows lock the same workspace row before calculating reserved funds,
        // preventing a request from being created while a payment is being finalized.
        await using (var workspaceLock = new NpgsqlCommand(
            "SELECT id FROM creator_workspaces WHERE id = @workspace FOR UPDATE;",
            connection, transaction))
        {
            workspaceLock.Parameters.AddWithValue("workspace", workspaceId);
            if (await workspaceLock.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(CancellationToken.None);
                return "creator_workspace_not_found";
            }
        }

        if (newStatus == "paid")
        {
            await using var balance = new NpgsqlCommand("""
                SELECT COALESCE(SUM(creator_amount_minor), 0)::bigint
                FROM marketplace_commission_entries
                WHERE creator_profile_id = @workspace AND currency_code = @currency
                  AND status = 'available'
                  AND (available_at IS NULL OR available_at <= now());
                """, connection, transaction);
            balance.Parameters.AddWithValue("workspace", workspaceId);
            balance.Parameters.AddWithValue("currency", currency);
            var available = Convert.ToInt64(await balance.ExecuteScalarAsync(cancellationToken) ?? 0L);
            await using var otherReservations = new NpgsqlCommand("""
                SELECT COALESCE(SUM(amount_minor), 0)::bigint
                FROM creator_payout_requests
                WHERE creator_profile_id = @workspace AND currency_code = @currency
                  AND id <> @id
                  AND status IN ('requested','under_review','approved','processing','paid');
                """, connection, transaction);
            otherReservations.Parameters.AddWithValue("workspace", workspaceId);
            otherReservations.Parameters.AddWithValue("currency", currency);
            otherReservations.Parameters.AddWithValue("id", requestId);
            var reserved = Convert.ToInt64(await otherReservations.ExecuteScalarAsync(cancellationToken) ?? 0L);
            if (amount > Math.Max(0L, available - reserved))
            {
                await transaction.RollbackAsync(CancellationToken.None);
                return "payout_balance_no_longer_available";
            }
        }

        await using var update = new NpgsqlCommand("""
            UPDATE creator_payout_requests
            SET status = @status, reviewed_by = @reviewer,
                provider_payout_reference = COALESCE(@reference, provider_payout_reference),
                updated_at = now()
            WHERE id = @id;
            """, connection, transaction);
        update.Parameters.AddWithValue("status", newStatus);
        update.Parameters.AddWithValue("reviewer", reviewerId);
        update.Parameters.AddWithValue("reference", (object?)reference ?? DBNull.Value);
        update.Parameters.AddWithValue("id", requestId);
        await update.ExecuteNonQueryAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<object?> GetFinanceSnapshotAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        Guid workspaceId;
        await using (var workspace = new NpgsqlCommand(
            "SELECT id FROM creator_workspaces WHERE user_id = @user_id;", connection))
        {
            workspace.Parameters.AddWithValue("user_id", userId);
            var value = await workspace.ExecuteScalarAsync(cancellationToken);
            if (value is not Guid id) return null;
            workspaceId = id;
        }

        var balances = new List<object>();
        await using (var command = new NpgsqlCommand("""
            SELECT currency_code, status, COUNT(*)::bigint,
                   COALESCE(SUM(gross_amount_minor), 0)::bigint,
                   COALESCE(SUM(platform_amount_minor), 0)::bigint,
                   COALESCE(SUM(creator_amount_minor), 0)::bigint
            FROM marketplace_commission_entries
            WHERE creator_profile_id = @workspace_id
            GROUP BY currency_code, status
            ORDER BY currency_code, status;
            """, connection))
        {
            command.Parameters.AddWithValue("workspace_id", workspaceId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                balances.Add(new
                {
                    currencyCode = reader.GetString(0).Trim(),
                    status = reader.GetString(1),
                    entryCount = reader.GetInt64(2),
                    grossAmountMinor = reader.GetInt64(3),
                    platformAmountMinor = reader.GetInt64(4),
                    creatorAmountMinor = reader.GetInt64(5)
                });
            }
        }

        var commissions = new List<object>();
        await using (var command = new NpgsqlCommand("""
            SELECT id, transaction_id, currency_code, gross_amount_minor,
                   platform_amount_minor, creator_amount_minor, status,
                   available_at, created_at
            FROM marketplace_commission_entries
            WHERE creator_profile_id = @workspace_id
            ORDER BY created_at DESC, id DESC
            LIMIT 100;
            """, connection))
        {
            command.Parameters.AddWithValue("workspace_id", workspaceId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                commissions.Add(new
                {
                    id = reader.GetGuid(0),
                    transactionId = reader.GetGuid(1),
                    currencyCode = reader.GetString(2).Trim(),
                    grossAmountMinor = reader.GetInt64(3),
                    platformAmountMinor = reader.GetInt64(4),
                    creatorAmountMinor = reader.GetInt64(5),
                    status = reader.GetString(6),
                    availableAt = reader.IsDBNull(7) ? (DateTimeOffset?)null :
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                    createdAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))
                });
            }
        }

        var payouts = new List<object>();
        await using (var command = new NpgsqlCommand("""
            SELECT id, currency_code, amount_minor, payout_provider, status,
                   destination_reference, created_at, updated_at
            FROM creator_payout_requests
            WHERE creator_profile_id = @workspace_id
            ORDER BY created_at DESC, id DESC
            LIMIT 100;
            """, connection))
        {
            command.Parameters.AddWithValue("workspace_id", workspaceId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                payouts.Add(new
                {
                    id = reader.GetGuid(0),
                    currencyCode = reader.GetString(1).Trim(),
                    amountMinor = reader.GetInt64(2),
                    payoutProvider = reader.GetString(3),
                    status = reader.GetString(4),
                    destinationReference = reader.GetString(5),
                    createdAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                    updatedAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc))
                });
            }
        }

        return new { workspaceId, balances, recentCommissions = commissions, payoutRequests = payouts };
    }


}
