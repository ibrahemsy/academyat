using System.Security.Claims;
using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record ManagedEducatorAffiliation(
    Guid Id, Guid UserId, string EducatorDisplayName, string AcademyId,
    string AcademyName, string Role, string Status, DateTimeOffset CreatedAt,
    DateTimeOffset? ApprovedAt, string? MembershipRole, string? MembershipStatus,
    bool WithinValidityPeriod);

public sealed record ManagedEducatorAffiliationPage(
    IReadOnlyList<ManagedEducatorAffiliation> Items, int TotalCount, int Page,
    int PageSize, string Status, string Search);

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

    public async Task<(ManagedEducatorAffiliationPage? Page, string? Error)> ListAsync(
        string? search, string? status, int page, int pageSize,
        CancellationToken cancellationToken)
    {
        var normalizedStatus = string.IsNullOrWhiteSpace(status) ? "all" : status.Trim().ToLowerInvariant();
        if (normalizedStatus is not ("all" or "active" or "suspended"))
            return (null, "invalid_affiliation_status_filter");
        var normalizedSearch = (search ?? "").Trim();
        if (normalizedSearch.Length > 120) return (null, "search_too_long");
        if (_dataSource is null) return (null, "database_unavailable");
        page = Math.Clamp(page, 1, 100000);
        pageSize = Math.Clamp(pageSize, 1, 100);
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            const string where = """
                WHERE ea.status IN ('active', 'suspended')
                  AND (@status = 'all' OR ea.status = @status)
                  AND (@search = '' OR
                       ep.display_name ILIKE '%' || @search || '%' OR
                       a.id ILIKE '%' || @search || '%' OR
                       COALESCE(a.display_name->>'ar', '') ILIKE '%' || @search || '%' OR
                       COALESCE(a.display_name->>'en', '') ILIKE '%' || @search || '%' OR
                       ea.user_id::text ILIKE '%' || @search || '%')
                """;
            int totalCount;
            await using (var count = new NpgsqlCommand($"""
                SELECT COUNT(*)
                FROM educator_affiliations ea
                INNER JOIN educator_profiles ep ON ep.user_id = ea.user_id
                INNER JOIN academies a ON a.id = ea.academy_id
                {where};
                """, connection))
            {
                count.Parameters.AddWithValue("status", normalizedStatus);
                count.Parameters.AddWithValue("search", normalizedSearch);
                totalCount = Convert.ToInt32(await count.ExecuteScalarAsync(cancellationToken));
            }

            var items = new List<ManagedEducatorAffiliation>();
            await using (var command = new NpgsqlCommand($"""
                SELECT ea.id, ea.user_id,
                       COALESCE(NULLIF(ep.display_name, ''), 'مدرّس بدون اسم'),
                       ea.academy_id,
                       COALESCE(a.display_name->>'ar', a.display_name->>'en', a.id),
                       ea.role, ea.status, ea.created_at, ea.approved_at,
                       membership.role, membership.status,
                       (ea.starts_at IS NULL OR ea.starts_at <= now())
                       AND (ea.ends_at IS NULL OR ea.ends_at > now()) AS within_validity_period
                FROM educator_affiliations ea
                INNER JOIN educator_profiles ep ON ep.user_id = ea.user_id
                INNER JOIN academies a ON a.id = ea.academy_id
                LEFT JOIN academy_memberships membership
                  ON membership.academy_id = ea.academy_id
                 AND membership.user_id = ea.user_id
                {where}
                ORDER BY ea.created_at DESC, ea.id
                LIMIT @limit OFFSET @offset;
                """, connection))
            {
                command.Parameters.AddWithValue("status", normalizedStatus);
                command.Parameters.AddWithValue("search", normalizedSearch);
                command.Parameters.AddWithValue("limit", pageSize);
                command.Parameters.AddWithValue("offset", (page - 1) * pageSize);
                await using var reader = await command.ExecuteReaderAsync(cancellationToken);
                while (await reader.ReadAsync(cancellationToken))
                {
                    items.Add(new ManagedEducatorAffiliation(
                        reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                        reader.GetString(3), reader.GetString(4), reader.GetString(5),
                        reader.GetString(6),
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                        reader.IsDBNull(8) ? null :
                            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                        reader.IsDBNull(9) ? null : reader.GetString(9),
                        reader.IsDBNull(10) ? null : reader.GetString(10),
                        reader.GetBoolean(11)));
                }
            }
            return (new ManagedEducatorAffiliationPage(items, totalCount, page, pageSize,
                normalizedStatus, normalizedSearch), null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Managed educator affiliations could not be loaded");
            return (null, "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Managed educator affiliation query timed out");
            return (null, "database_unavailable");
        }
    }

    public static bool IsProvisionableTeachingRole(string role) =>
        role is "teacher" or "trainer" or "lecturer" or "teaching_assistant";

    public async Task<string?> ProvisionMembershipAsync(
        Guid actorUserId, Guid affiliationId, CancellationToken cancellationToken)
    {
        if (actorUserId == Guid.Empty) return "invalid_actor";
        if (affiliationId == Guid.Empty) return "invalid_affiliation";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            string academyId;
            Guid educatorUserId;
            string educatorRole;
            string affiliationStatus;
            string academyStatus;
            bool educatorActive;
            bool affiliationWithinDates;
            await using (var read = new NpgsqlCommand("""
                SELECT ea.academy_id, ea.user_id, ea.role, ea.status, a.status, u.is_active,
                       (ea.starts_at IS NULL OR ea.starts_at <= now())
                       AND (ea.ends_at IS NULL OR ea.ends_at > now())
                FROM educator_affiliations ea
                JOIN academies a ON a.id = ea.academy_id
                JOIN academy_users u ON u.id = ea.user_id
                WHERE ea.id = @id
                FOR UPDATE OF ea;
                """, connection, transaction))
            {
                read.Parameters.AddWithValue("id", affiliationId);
                await using var reader = await read.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return "affiliation_not_found";
                academyId = reader.GetString(0);
                educatorUserId = reader.GetGuid(1);
                educatorRole = reader.GetString(2);
                affiliationStatus = reader.GetString(3);
                academyStatus = reader.GetString(4);
                educatorActive = reader.GetBoolean(5);
                affiliationWithinDates = reader.GetBoolean(6);
            }

            if (affiliationStatus != "active") return "affiliation_not_active";
            if (!affiliationWithinDates) return "affiliation_not_current";
            if (academyStatus != "active") return "academy_not_active";
            if (!educatorActive) return "educator_account_inactive";
            if (!IsProvisionableTeachingRole(educatorRole))
                return "affiliation_role_not_eligible";

            string? existingRole = null;
            string? existingStatus = null;
            await using (var existing = new NpgsqlCommand("""
                SELECT role, status
                FROM academy_memberships
                WHERE academy_id = @academy AND user_id = @user
                FOR UPDATE;
                """, connection, transaction))
            {
                existing.Parameters.AddWithValue("academy", academyId);
                existing.Parameters.AddWithValue("user", educatorUserId);
                await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
                if (await reader.ReadAsync(cancellationToken))
                {
                    existingRole = reader.GetString(0);
                    existingStatus = reader.GetString(1);
                }
            }

            if (existingRole is not null)
            {
                if (existingRole != "instructor") return "membership_role_conflict";
                if (existingStatus != "active") return "membership_not_active";
                return "already_provisioned";
            }

            await using (var insert = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                SELECT @academy, @user, 'instructor', 'active'
                FROM academies a
                JOIN academy_users u ON u.id = @user AND u.is_active = true
                WHERE a.id = @academy AND a.status = 'active'
                ON CONFLICT (academy_id, user_id) DO NOTHING;
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("academy", academyId);
                insert.Parameters.AddWithValue("user", educatorUserId);
                if (await insert.ExecuteNonQueryAsync(cancellationToken) != 1)
                    return "membership_changed_concurrently";
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy, 'educator.affiliation_provisioned',
                     'educator_affiliation', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", actorUserId);
                audit.Parameters.AddWithValue("academy", academyId);
                audit.Parameters.AddWithValue("resource_id", affiliationId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject
                    {
                        ["educatorUserId"] = educatorUserId.ToString(),
                        ["educatorRole"] = educatorRole,
                        ["membershipRole"] = "instructor",
                        ["membershipStatus"] = "active"
                    }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Educator affiliation provisioning failed for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator affiliation provisioning timed out for {AffiliationId}", affiliationId);
            return "database_unavailable";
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
            string? search, string? status, int? page, int? pageSize,
            EducatorAffiliationManagementStore store, CancellationToken ct) =>
        {
            var (result, error) = await store.ListAsync(
                search, status, page ?? 1, pageSize ?? 25, ct);
            return error switch
            {
                "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                null => Results.Ok(result),
                _ => Results.BadRequest(new { code = error })
            };
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educator-affiliations/{affiliationId:guid}/provision", async (
            Guid affiliationId, ClaimsPrincipal principal,
            EducatorAffiliationManagementStore store, CancellationToken ct) =>
        {
            var actor = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(actor, out var actorId)) return Results.Unauthorized();
            var error = await store.ProvisionMembershipAsync(actorId, affiliationId, ct);
            return error switch
            {
                null => Results.Created($"/api/v1/admin/educator-affiliations/{affiliationId}/membership",
                    new { affiliationId, membershipRole = "instructor", membershipStatus = "active" }),
                "already_provisioned" => Results.Ok(new
                    { affiliationId, membershipRole = "instructor", membershipStatus = "active", result = error }),
                "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                "affiliation_not_found" => Results.NotFound(new { code = error }),
                "affiliation_not_active" or "affiliation_not_current" or "academy_not_active" or "educator_account_inactive"
                    or "membership_role_conflict" or "membership_not_active"
                    or "membership_changed_concurrently" or "affiliation_role_not_eligible"
                    => Results.Conflict(new { code = error }),
                _ => Results.BadRequest(new { code = error })
            };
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
