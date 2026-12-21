using Npgsql;
using NpgsqlTypes;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

/// <summary>
/// Applies administrative lifecycle changes to an educator's academy affiliation.
/// Ended and rejected affiliations are terminal; re-engagement requires a new request.
/// </summary>
public sealed class EducatorAffiliationManagementStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;
    private readonly ILogger<EducatorAffiliationManagementStore> _logger;

    public EducatorAffiliationManagementStore(
        IConfiguration configuration,
        ILogger<EducatorAffiliationManagementStore> logger)
    {
        _logger = logger;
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

    public static bool CanTransition(string currentStatus, string requestedStatus)
    {
        var current = currentStatus.Trim().ToLowerInvariant();
        var requested = requestedStatus.Trim().ToLowerInvariant();
        return (current, requested) switch
        {
            ("active", "suspended") => true,
            ("active", "ended") => true,
            ("suspended", "active") => true,
            ("suspended", "ended") => true,
            _ => false
        };
    }

    public async Task<string?> ChangeStatusAsync(
        Guid actorUserId,
        Guid affiliationId,
        string requestedStatus,
        CancellationToken cancellationToken)
    {
        if (actorUserId == Guid.Empty) return "invalid_actor";
        if (affiliationId == Guid.Empty) return "invalid_affiliation";

        var status = requestedStatus?.Trim().ToLowerInvariant();
        if (status is not ("active" or "suspended" or "ended"))
            return "invalid_affiliation_status";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            // Lock the row before checking the transition so concurrent admin
            // requests cannot reactivate or terminate the same affiliation twice.
            string? currentStatus;
            string? academyId;
            await using (var current = new NpgsqlCommand("""
                SELECT status, academy_id
                FROM educator_affiliations
                WHERE id = @id
                FOR UPDATE;
                """, connection, transaction))
            {
                current.Parameters.AddWithValue("id", affiliationId);
                await using var reader = await current.ExecuteReaderAsync(cancellationToken);
                if (await reader.ReadAsync(cancellationToken))
                {
                    currentStatus = reader.GetString(0);
                    academyId = reader.GetString(1);
                }
                else
                {
                    currentStatus = null;
                    academyId = null;
                }
            }

            if (currentStatus is null || academyId is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "affiliation_not_found";
            }

            if (!CanTransition(currentStatus, status))
            {
                await transaction.RollbackAsync(cancellationToken);
                return currentStatus.Equals("ended", StringComparison.OrdinalIgnoreCase)
                    ? "affiliation_already_ended"
                    : "invalid_affiliation_transition";
            }

            await using var update = new NpgsqlCommand("""
                UPDATE educator_affiliations
                SET status = @status,
                    approved_by = CASE WHEN @status = 'active' THEN @actor ELSE approved_by END,
                    approved_at = CASE WHEN @status = 'active' THEN COALESCE(approved_at, now()) ELSE approved_at END,
                    starts_at = CASE WHEN @status = 'active' THEN COALESCE(starts_at, now()) ELSE starts_at END,
                    ends_at = CASE WHEN @status = 'ended' THEN now() ELSE NULL END
                WHERE id = @id AND status = @current_status;
                """, connection, transaction);
            update.Parameters.AddWithValue("status", status);
            update.Parameters.AddWithValue("actor", actorUserId);
            update.Parameters.AddWithValue("id", affiliationId);
            update.Parameters.AddWithValue("current_status", currentStatus);

            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "affiliation_state_changed";
            }

            // Persist the audit record in the same transaction as the lifecycle
            // update. A failed audit insert must roll back the status transition.
            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES (@id, @actor, @academy, @action, @resource_type, @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", actorUserId);
                audit.Parameters.AddWithValue("academy", academyId);
                audit.Parameters.AddWithValue("action", "educator.affiliation_status_changed");
                audit.Parameters.AddWithValue("resource_type", "educator_affiliation");
                audit.Parameters.AddWithValue("resource_id", affiliationId.ToString("D"));
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["status"] = status }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (Exception exception)
        {
            await transaction.RollbackAsync(cancellationToken);
            _logger.LogError(exception,
                "Failed to change educator affiliation {AffiliationId} to {Status} by {ActorUserId}",
                affiliationId, status, actorUserId);
            throw;
        }
    }
}
