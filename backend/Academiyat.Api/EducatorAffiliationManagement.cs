using System.Security.Claims;
using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record ManagedEducatorAffiliation(
    Guid Id, Guid UserId, string EducatorDisplayName, string AcademyId,
    string AcademyName, string Role, string Status, DateTimeOffset CreatedAt,
    DateTimeOffset? ApprovedAt);

public sealed class EducatorAffiliationManagementStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;
    private readonly ILogger<EducatorAffiliationManagementStore> _logger;

    public EducatorAffiliationManagementStore(
        IConfiguration configuration, ILogger<EducatorAffiliationManagementStore> logger)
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

    public async Task<(IReadOnlyList<ManagedEducatorAffiliation> Items, string? Error)> ListAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            return (Array.Empty<ManagedEducatorAffiliation>(), "database_unavailable");
        try
        {
            var items = new List<ManagedEducatorAffiliation>();
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT ea.id, ea.user_id,
                       COALESCE(NULLIF(ep.display_name, ''), 'مدرّس بدون اسم'),
                       ea.academy_id,
                       COALESCE(a.display_name->>'ar', a.display_name->>'en', a.id),
                       ea.role, ea.status, ea.created_at, ea.approved_at
                FROM educator_affiliations ea
                INNER JOIN educator_profiles ep ON ep.user_id = ea.user_id
                INNER JOIN academies a ON a.id = ea.academy_id
                WHERE ea.status IN ('active', 'suspended')
                ORDER BY ea.academy_id, ep.display_name, ea.created_at DESC
                LIMIT 1000;
                """, connection);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                items.Add(new ManagedEducatorAffiliation(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                    reader.GetString(3), reader.GetString(4), reader.GetString(5),
                    reader.GetString(6),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                    reader.IsDBNull(8) ? null :
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
            }
            return (items, null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Managed educator affiliations could not be loaded");
            return (Array.Empty<ManagedEducatorAffiliation>(), "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Managed educator affiliation query timed out");
            return (Array.Empty<ManagedEducatorAffiliation>(), "database_unavailable");
        }
    }

    public async Task<string?> ChangeStatusAsync(
        Guid actorUserId, Guid affiliationId, string requestedStatus,
        CancellationToken cancellationToken)
    {
        if (actorUserId == Guid.Empty) return "invalid_actor";
        if (affiliationId == Guid.Empty) return "invalid_affiliation";
        if (requestedStatus is not ("active" or "suspended" or "ended"))
            return "invalid_affiliation_status";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            string academyId;
            string previousStatus;
            Guid educatorUserId;
            string role;
            await using (var update = new NpgsqlCommand("""
                WITH current_affiliation AS (
                    SELECT id, status
                    FROM educator_affiliations
                    WHERE id = @id
                      AND status IN ('active', 'suspended')
                      AND (@status <> 'active' OR status = 'suspended')
                      AND (@status <> 'suspended' OR status = 'active')
                    FOR UPDATE
                ),
                changed AS (
                    UPDATE educator_affiliations ea
                    SET status = @status,
                        ends_at = CASE WHEN @status = 'ended' THEN now()
                                       WHEN @status = 'active' THEN NULL
                                       ELSE ea.ends_at END
                    FROM current_affiliation prior_affiliation
                    WHERE ea.id = prior_affiliation.id
                    RETURNING ea.academy_id, ea.user_id, ea.role, prior_affiliation.status AS previous_status
                )
                SELECT academy_id, user_id, role, previous_status FROM changed;
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("status", requestedStatus);
                update.Parameters.AddWithValue("id", affiliationId);
                await using var reader = await update.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return "managed_affiliation_not_found_or_invalid_transition";
                academyId = reader.GetString(0);
                educatorUserId = reader.GetGuid(1);
                role = reader.GetString(2);
                previousStatus = reader.GetString(3);
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy_id, 'educator.affiliation_status_changed',
                     'educator_affiliation', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", actorUserId);
                audit.Parameters.AddWithValue("academy_id", academyId);
                audit.Parameters.AddWithValue("resource_id", affiliationId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject
                    {
                        ["previousStatus"] = previousStatus,
                        ["status"] = requestedStatus,
                        ["educatorUserId"] = educatorUserId.ToString(),
                        ["role"] = role
                    }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Affiliation status transition failed for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Affiliation status transition timed out for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
    }
}

public static class EducatorAffiliationManagementEndpoints
{
    public static void MapEducatorAffiliationManagementEndpoints(this WebApplication app)
    {
        app.MapGet("/api/v1/admin/educator-affiliations/managed", async (
            EducatorAffiliationManagementStore store, CancellationToken ct) =>
        {
            var (items, error) = await store.ListAsync(ct);
            return error is not null
                ? Results.Problem(statusCode: 503, title: error)
                : Results.Ok(items);
        }).RequireAuthorization("SuperAdmin");

        app.MapPatch("/api/v1/admin/educator-affiliations/{affiliationId:guid}/status", async (
            Guid affiliationId, ChangeEducatorAffiliationStatusRequest request,
            ClaimsPrincipal principal, EducatorAffiliationManagementStore store,
            CancellationToken ct) =>
        {
            var actor = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(actor, out var actorId)) return Results.Unauthorized();
            var error = await store.ChangeStatusAsync(
                actorId, affiliationId, request.Status ?? "", ct);
            return error switch
            {
                null => Results.Ok(new { affiliationId, status = request.Status }),
                "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                "managed_affiliation_not_found_or_invalid_transition" =>
                    Results.Conflict(new { code = error }),
                _ => Results.BadRequest(new { code = error })
            };
        }).RequireAuthorization("SuperAdmin");
    }
}

public sealed record ChangeEducatorAffiliationStatusRequest(string? Status);
