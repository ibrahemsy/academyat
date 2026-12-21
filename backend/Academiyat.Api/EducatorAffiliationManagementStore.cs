using Npgsql;

namespace Academiyat.Api;

/// <summary>
/// Applies administrative lifecycle changes to an educator's academy affiliation.
/// An ended affiliation is terminal; re-engagement must create a new affiliation request.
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

    public async Task<string?> ChangeStatusAsync(
        Guid actorUserId,
        Guid affiliationId,
        string requestedStatus,
        CancellationToken cancellationToken)
    {
        // Validate request shape before checking database availability. This keeps
        // invalid requests deterministic and makes the policy independently testable.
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
            await using var update = new NpgsqlCommand("""
                UPDATE educator_affiliations
                SET status = @status,
                    approved_by = CASE WHEN @status = 'active' THEN @actor ELSE approved_by END,
                    approved_at = CASE WHEN @status = 'active' THEN COALESCE(approved_at, now()) ELSE approved_at END,
                    starts_at = CASE WHEN @status = 'active' THEN COALESCE(starts_at, now()) ELSE starts_at END,
                    ends_at = CASE WHEN @status = 'ended' THEN COALESCE(ends_at, now()) ELSE ends_at END
                WHERE id = @id
                  AND status <> 'ended'
                RETURNING id;
                """, connection, transaction);
            update.Parameters.AddWithValue("status", status);
            update.Parameters.AddWithValue("actor", actorUserId);
            update.Parameters.AddWithValue("id", affiliationId);

            if (await update.ExecuteScalarAsync(cancellationToken) is not null)
            {
                await transaction.CommitAsync(cancellationToken);
                return null;
            }

            await using var current = new NpgsqlCommand("""
                SELECT status
                FROM educator_affiliations
                WHERE id = @id;
                """, connection, transaction);
            current.Parameters.AddWithValue("id", affiliationId);
            var existingStatus = await current.ExecuteScalarAsync(cancellationToken) as string;
            await transaction.RollbackAsync(cancellationToken);

            return existingStatus is null
                ? "affiliation_not_found"
                : "affiliation_already_ended";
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
