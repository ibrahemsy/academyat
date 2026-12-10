using Npgsql;

namespace Academiyat.Api;

public sealed record CreatorEarningsSummary(
    string CurrencyCode, long GrossMinor, long PlatformCommissionMinor,
    long CreatorNetMinor, long PendingMinor, long AvailableMinor,
    long HeldMinor, long PaidMinor);

public sealed class MarketplaceCreatorEarningsStore(IConfiguration configuration) : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource = CreateDataSource(configuration);

    private static NpgsqlDataSource? CreateDataSource(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        return string.IsNullOrWhiteSpace(connectionString)
            ? null
            : NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<IReadOnlyList<CreatorEarningsSummary>> GetSummaryAsync(
        Guid creatorUserId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("Database unavailable.");

        const string sql = """
            WITH allocated AS (
                SELECT a.commission_entry_id,
                       SUM(a.amount_minor)::bigint AS reserved_minor,
                       SUM(a.amount_minor) FILTER (WHERE p.status='paid')::bigint AS paid_minor
                FROM creator_payout_allocations a
                JOIN creator_payout_requests p ON p.id=a.payout_request_id
                WHERE p.status NOT IN ('rejected','failed','cancelled')
                GROUP BY a.commission_entry_id
            ),
            refunded AS (
                SELECT commission_entry_id,
                       SUM(creator_refund_amount_minor)::bigint AS creator_refunded_minor,
                       SUM(platform_refund_amount_minor)::bigint AS platform_refunded_minor
                FROM marketplace_commission_refund_adjustments
                GROUP BY commission_entry_id
            )
            SELECT e.currency_code,
                   COALESCE(SUM(e.gross_amount_minor),0)::bigint,
                   COALESCE(SUM(GREATEST(e.platform_amount_minor - COALESCE(r.platform_refunded_minor,0),0)),0)::bigint,
                   COALESCE(SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0),0)),0)::bigint,
                   COALESCE(SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0) - COALESCE(a.reserved_minor,0),0)) FILTER (
                       WHERE e.status='pending' AND (e.available_at IS NULL OR e.available_at > now())
                   ),0)::bigint,
                   COALESCE(SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0) - COALESCE(a.reserved_minor,0),0)) FILTER (
                       WHERE e.status='available'
                          OR (e.status='pending' AND e.available_at <= now())
                   ),0)::bigint,
                   COALESCE(SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0),0)) FILTER (WHERE e.status='held'),0)::bigint,
                   (COALESCE(SUM(GREATEST(e.creator_amount_minor - COALESCE(r.creator_refunded_minor,0),0)) FILTER (WHERE e.status='paid'),0)
                    + COALESCE(SUM(GREATEST(a.paid_minor - COALESCE(r.creator_refunded_minor,0),0)) FILTER (WHERE e.status <> 'paid'),0))::bigint
            FROM creator_workspaces w
            JOIN marketplace_commission_entries e ON e.creator_profile_id=w.id
            LEFT JOIN allocated a ON a.commission_entry_id=e.id
            LEFT JOIN refunded r ON r.commission_entry_id=e.id
            WHERE w.user_id=@user AND w.status='active'
              AND e.status <> 'reversed'
            GROUP BY e.currency_code
            ORDER BY e.currency_code;
            """;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user", creatorUserId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var results = new List<CreatorEarningsSummary>();
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CreatorEarningsSummary(
                reader.GetString(0).Trim(), reader.GetInt64(1), reader.GetInt64(2),
                reader.GetInt64(3), reader.GetInt64(4), reader.GetInt64(5),
                reader.GetInt64(6), reader.GetInt64(7)));
        }
        return results;
    }

    public async Task<(Guid? RequestId, string? Error)> RequestPayoutAsync(
        Guid creatorUserId, long amountMinor, string currencyCode,
        string payoutProvider, string destinationReference, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (amountMinor <= 0) return (null, "invalid_amount");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        Guid creatorProfileId;
        await using (var workspace = new NpgsqlCommand("""
            SELECT id FROM creator_workspaces
            WHERE user_id=@user AND status='active'
            FOR UPDATE;
            """, connection, transaction))
        {
            workspace.Parameters.AddWithValue("user", creatorUserId);
            var value = await workspace.ExecuteScalarAsync(cancellationToken);
            if (value is not Guid id) return (null, "active_creator_workspace_required");
            creatorProfileId = id;
        }

        var payoutId = Guid.NewGuid();
        await using (var request = new NpgsqlCommand("""
            INSERT INTO creator_payout_requests
                (id, creator_profile_id, currency_code, amount_minor,
                 payout_provider, destination_reference, status)
            VALUES (@id, @creator, @currency, @amount, @provider, @destination, 'requested');
            """, connection, transaction))
        {
            request.Parameters.AddWithValue("id", payoutId);
            request.Parameters.AddWithValue("creator", creatorProfileId);
            request.Parameters.AddWithValue("currency", currencyCode);
            request.Parameters.AddWithValue("amount", amountMinor);
            request.Parameters.AddWithValue("provider", payoutProvider);
            request.Parameters.AddWithValue("destination", destinationReference);
            await request.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var allocate = new NpgsqlCommand("""
            WITH available AS (
                SELECT e.id,
                       e.creator_amount_minor
                         - COALESCE((SELECT SUM(r.creator_refund_amount_minor)
                                     FROM marketplace_commission_refund_adjustments r
                                     WHERE r.commission_entry_id=e.id),0)
                         - COALESCE((SELECT SUM(a.amount_minor)
                                     FROM creator_payout_allocations a
                                     JOIN creator_payout_requests p ON p.id=a.payout_request_id
                                     WHERE a.commission_entry_id=e.id
                                       AND p.status NOT IN ('rejected','failed','cancelled')),0) AS remaining,
                       e.created_at
                FROM marketplace_commission_entries e
                WHERE e.creator_profile_id=@creator
                  AND e.currency_code=@currency
                  AND (e.status='available'
                       OR (e.status='pending' AND e.available_at IS NOT NULL AND e.available_at <= now()))
            ),
            ordered AS (
                SELECT id, remaining,
                       COALESCE(SUM(remaining) OVER (
                           ORDER BY created_at, id
                           ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0) AS used_before
                FROM available
                WHERE remaining > 0
            )
            INSERT INTO creator_payout_allocations(id, payout_request_id, commission_entry_id, amount_minor)
            SELECT gen_random_uuid(), @payout, id,
                   LEAST(remaining, @amount - used_before)
            FROM ordered
            WHERE used_before < @amount;
            """, connection, transaction))
        {
            allocate.Parameters.AddWithValue("creator", creatorProfileId);
            allocate.Parameters.AddWithValue("currency", currencyCode);
            allocate.Parameters.AddWithValue("payout", payoutId);
            allocate.Parameters.AddWithValue("amount", amountMinor);
            await allocate.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var total = new NpgsqlCommand("""
            SELECT COALESCE(SUM(amount_minor),0)::bigint
            FROM creator_payout_allocations WHERE payout_request_id=@payout;
            """, connection, transaction))
        {
            total.Parameters.AddWithValue("payout", payoutId);
            var allocated = (long)(await total.ExecuteScalarAsync(cancellationToken) ?? 0L);
            if (allocated != amountMinor)
                return (null, "insufficient_available_balance");
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, NULL, 'creator.payout.requested',
                    'creator_payout', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", creatorUserId);
            audit.Parameters.AddWithValue("resource", payoutId.ToString("D"));
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new
                {
                    currencyCode, amountMinor, provider = payoutProvider
                });
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (payoutId, null);
    }

    public async Task<IReadOnlyList<object>> GetCreatorPayoutRequestsAsync(
        Guid creatorUserId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("Database unavailable.");
        const string sql = """
            SELECT p.id, p.currency_code, p.amount_minor, p.payout_provider,
                   p.status, p.created_at, p.updated_at, p.provider_payout_reference
            FROM creator_payout_requests p
            JOIN creator_workspaces w ON w.id=p.creator_profile_id
            WHERE w.user_id=@user
            ORDER BY p.created_at DESC
            LIMIT 100;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user", creatorUserId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var rows = new List<object>();
        while (await reader.ReadAsync(cancellationToken))
            rows.Add(new {
                requestId = reader.GetGuid(0), currencyCode = reader.GetString(1).Trim(),
                amountMinor = reader.GetInt64(2), payoutProvider = reader.GetString(3),
                status = reader.GetString(4), createdAt = reader.GetDateTime(5),
                updatedAt = reader.GetDateTime(6),
                providerPayoutReference = reader.IsDBNull(7) ? null : reader.GetString(7)
            });
        return rows;
    }

    public async Task<IReadOnlyList<object>> GetPendingPayoutsAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("Database unavailable.");
        const string sql = """
            SELECT p.id, p.creator_profile_id, w.user_id, p.currency_code,
                   p.amount_minor, p.payout_provider,
                   p.status, p.created_at,
                   (p.destination_reference IS NOT NULL AND btrim(p.destination_reference) <> '')
                       AS destination_reference_available
            FROM creator_payout_requests p
            JOIN creator_workspaces w ON w.id=p.creator_profile_id
            WHERE p.status IN ('requested','under_review','approved','processing')
            ORDER BY p.created_at;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var rows = new List<object>();
        while (await reader.ReadAsync(cancellationToken))
            rows.Add(new {
                requestId = reader.GetGuid(0), creatorProfileId = reader.GetGuid(1),
                creatorUserId = reader.GetGuid(2), currencyCode = reader.GetString(3).Trim(),
                amountMinor = reader.GetInt64(4), payoutProvider = reader.GetString(5),
                status = reader.GetString(6), createdAt = reader.GetDateTime(7),
                destinationReferenceAvailable = reader.GetBoolean(8)
            });
        return rows;
    }

    public async Task<(string? DestinationReference, string? Error)> RevealPayoutDestinationAsync(
        Guid requestId, Guid reviewerUserId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        string destination;
        await using (var read = new NpgsqlCommand("""
            SELECT destination_reference
            FROM creator_payout_requests
            WHERE id=@id AND status IN ('requested','under_review','approved','processing')
            FOR UPDATE;
            """, connection, transaction))
        {
            read.Parameters.AddWithValue("id", requestId);
            var value = await read.ExecuteScalarAsync(cancellationToken);
            if (value is not string reference) return (null, "payout_destination_not_available");
            destination = reference;
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, NULL, 'creator.payout.destination_revealed',
                    'creator_payout', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerUserId);
            audit.Parameters.AddWithValue("resource", requestId.ToString("D"));
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new { requestId });
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (destination, null);
    }

    public async Task<string?> ReviewPayoutAsync(
        Guid requestId, Guid reviewerUserId, string nextStatus,
        string? providerReference, string? reviewNote, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        string currentStatus;
        await using (var read = new NpgsqlCommand("""
            SELECT status FROM creator_payout_requests WHERE id=@id FOR UPDATE;
            """, connection, transaction))
        {
            read.Parameters.AddWithValue("id", requestId);
            var value = await read.ExecuteScalarAsync(cancellationToken);
            if (value is not string status) return "payout_request_not_found";
            currentStatus = status;
        }

        if (!CreatorPayoutPolicy.CanTransition(currentStatus, nextStatus))
            return "invalid_payout_status_transition";
        if (nextStatus == "paid" && string.IsNullOrWhiteSpace(providerReference))
            return "provider_payout_reference_required";

        await using (var update = new NpgsqlCommand("""
            UPDATE creator_payout_requests
            SET status=@status, reviewed_by=@reviewer, reviewed_at=now(),
                provider_payout_reference=COALESCE(@providerReference, provider_payout_reference),
                review_note=@note, updated_at=now()
            WHERE id=@id;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("status", nextStatus);
            update.Parameters.AddWithValue("reviewer", reviewerUserId);
            update.Parameters.AddWithValue("providerReference", (object?)providerReference ?? DBNull.Value);
            update.Parameters.AddWithValue("note", (object?)reviewNote ?? DBNull.Value);
            update.Parameters.AddWithValue("id", requestId);
            await update.ExecuteNonQueryAsync(cancellationToken);
        }

        if (nextStatus == "paid")
        {
            await using var markPaid = new NpgsqlCommand("""
                UPDATE marketplace_commission_entries e
                SET status='paid'
                WHERE e.id IN (
                    SELECT a.commission_entry_id
                    FROM creator_payout_allocations a
                    WHERE a.payout_request_id=@id
                    GROUP BY a.commission_entry_id
                    HAVING SUM(a.amount_minor) >= e.creator_amount_minor
                );
                """, connection, transaction);
            markPaid.Parameters.AddWithValue("id", requestId);
            await markPaid.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, NULL, @action,
                    'creator_payout', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerUserId);
            audit.Parameters.AddWithValue("action", "creator.payout." + nextStatus);
            audit.Parameters.AddWithValue("resource", requestId.ToString("D"));
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new
                {
                    providerReference, reviewNote, status = nextStatus
                });
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
