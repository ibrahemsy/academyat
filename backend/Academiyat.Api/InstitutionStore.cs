using System.Text.Json;
using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

public sealed record InstitutionMembershipView(
    Guid InstitutionId,
    string Slug,
    string LegalName,
    JsonElement DisplayName,
    string? CountryCode,
    string InstitutionStatus,
    string Role,
    string MembershipStatus,
    DateTimeOffset? JoinedAt);

public sealed record InstitutionAcademyView(
    string AcademyId,
    JsonElement DisplayName,
    string Stage,
    string Status,
    DateTimeOffset LinkedAt);

public sealed class InstitutionStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public InstitutionStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<(Guid? Id, string? Error)> CreateAsync(
        string slug,
        string legalName,
        string displayNameJson,
        string? countryCode,
        Guid ownerUserId,
        Guid actorUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        slug = (slug ?? string.Empty).Trim().ToLowerInvariant();
        legalName = (legalName ?? string.Empty).Trim();
        countryCode = string.IsNullOrWhiteSpace(countryCode)
            ? null : countryCode.Trim().ToUpperInvariant();

        if (!Regex.IsMatch(slug, "^[a-z0-9][a-z0-9-]{1,62}$"))
            return (null, "invalid_institution_slug");
        if (legalName.Length is < 2 or > 200)
            return (null, "invalid_institution_name");
        if (countryCode is not null && !Regex.IsMatch(countryCode, "^[A-Z]{2}$"))
            return (null, "invalid_country_code");
        try
        {
            using var displayName = JsonDocument.Parse(displayNameJson);
            if (displayName.RootElement.ValueKind != JsonValueKind.Object)
                return (null, "invalid_display_name");
        }
        catch (JsonException)
        {
            return (null, "invalid_display_name");
        }

        var institutionId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            await using (var create = new NpgsqlCommand("""
                INSERT INTO public.institutions
                    (id, slug, legal_name, display_name, country_code, status, created_by)
                VALUES
                    (@id, @slug, @legal_name, @display_name::jsonb, @country_code, 'active', @actor_id);
                """, connection, transaction))
            {
                create.Parameters.AddWithValue("id", institutionId);
                create.Parameters.AddWithValue("slug", slug);
                create.Parameters.AddWithValue("legal_name", legalName);
                create.Parameters.AddWithValue("display_name", displayNameJson);
                create.Parameters.AddWithValue("country_code", (object?)countryCode ?? DBNull.Value);
                create.Parameters.AddWithValue("actor_id", actorUserId);
                await create.ExecuteNonQueryAsync(cancellationToken);
            }

            await using (var owner = new NpgsqlCommand("""
                INSERT INTO public.institution_memberships
                    (institution_id, user_id, role, status, invited_by, joined_at)
                VALUES (@institution_id, @owner_id, 'institution_owner', 'active', @actor_id, now());
                """, connection, transaction))
            {
                owner.Parameters.AddWithValue("institution_id", institutionId);
                owner.Parameters.AddWithValue("owner_id", ownerUserId);
                owner.Parameters.AddWithValue("actor_id", actorUserId);
                await owner.ExecuteNonQueryAsync(cancellationToken);
            }

            await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
                "institution.created", "institution", institutionId.ToString("D"), cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (institutionId, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "institution_slug_or_owner_conflict");
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.ForeignKeyViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "owner_account_not_found");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<IReadOnlyList<InstitutionMembershipView>> ListForUserAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        const string sql = """
            SELECT i.id, i.slug, i.legal_name, i.display_name::text, i.country_code,
                   i.status, m.role, m.status, m.joined_at
            FROM public.institution_memberships m
            JOIN public.institutions i ON i.id = m.institution_id
            WHERE m.user_id = @user_id AND m.status = 'active'
            ORDER BY i.legal_name, i.id;
            """;
        var results = new List<InstitutionMembershipView>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var displayName = JsonDocument.Parse(reader.GetString(3));
            results.Add(new InstitutionMembershipView(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                displayName.RootElement.Clone(),
                reader.IsDBNull(4) ? null : reader.GetString(4).Trim(),
                reader.GetString(5), reader.GetString(6), reader.GetString(7),
                reader.IsDBNull(8) ? null : new DateTimeOffset(
                    DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
        }
        return results;
    }

    public async Task<bool> HasRoleAsync(
        Guid userId, Guid institutionId, string[] roles,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || roles.Length == 0) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
                  AND m.role = ANY(@roles)
            );
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        command.Parameters.AddWithValue("roles", roles);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<InstitutionAcademyView>?> ListAcademiesAsync(
        Guid userId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                WHERE m.user_id = @user_id AND m.institution_id = @institution_id
                  AND m.status = 'active' AND i.status = 'active'
            );
            """, connection))
        {
            access.Parameters.AddWithValue("user_id", userId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            if (!(bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false))
                return null;
        }

        const string sql = """
            SELECT a.id, a.display_name::text, a.stage, a.status, ia.linked_at
            FROM public.institution_academies ia
            JOIN public.academies a ON a.id = ia.academy_id
            WHERE ia.institution_id = @institution_id
            ORDER BY a.id;
            """;
        var results = new List<InstitutionAcademyView>();
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var displayName = JsonDocument.Parse(reader.GetString(1));
            results.Add(new InstitutionAcademyView(
                reader.GetString(0), displayName.RootElement.Clone(),
                reader.GetString(2), reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc))));
        }
        return results;
    }

    public async Task<string?> LinkAcademyAsync(
        Guid userId, Guid institutionId, string academyId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        academyId = (academyId ?? string.Empty).Trim();
        if (academyId.Length is < 1 or > 160) return "invalid_academy_id";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await using (var access = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                WHERE m.user_id = @user_id AND m.institution_id = @institution_id
                  AND m.status = 'active' AND i.status = 'active'
                  AND m.role IN ('institution_owner', 'institution_admin', 'institution_academic_manager')
            );
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("user_id", userId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            if (!(bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false))
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_forbidden";
            }
        }

        await using (var academy = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM public.academies WHERE id = @academy_id);",
            connection, transaction))
        {
            academy.Parameters.AddWithValue("academy_id", academyId);
            if (!(bool)(await academy.ExecuteScalarAsync(cancellationToken) ?? false))
            {
                await transaction.RollbackAsync(cancellationToken);
                return "academy_not_found";
            }
        }

        await using var link = new NpgsqlCommand("""
            INSERT INTO public.institution_academies (academy_id, institution_id, linked_by)
            VALUES (@academy_id, @institution_id, @user_id)
            ON CONFLICT (academy_id) DO NOTHING;
            """, connection, transaction);
        link.Parameters.AddWithValue("academy_id", academyId);
        link.Parameters.AddWithValue("institution_id", institutionId);
        link.Parameters.AddWithValue("user_id", userId);
        var inserted = await link.ExecuteNonQueryAsync(cancellationToken);
        if (inserted == 0)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "academy_already_linked";
        }

        await RecordAuditAsync(connection, transaction, institutionId, userId,
            "institution.academy_linked", "academy", academyId, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> UnlinkAcademyAsync(
        Guid userId, Guid institutionId, string academyId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                WHERE m.user_id = @user_id AND m.institution_id = @institution_id
                  AND m.status = 'active' AND i.status = 'active'
                  AND m.role IN ('institution_owner', 'institution_admin', 'institution_academic_manager')
            );
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("user_id", userId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            if (!(bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false))
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_forbidden";
            }
        }

        await using var unlink = new NpgsqlCommand("""
            DELETE FROM public.institution_academies
            WHERE institution_id = @institution_id AND academy_id = @academy_id;
            """, connection, transaction);
        unlink.Parameters.AddWithValue("institution_id", institutionId);
        unlink.Parameters.AddWithValue("academy_id", academyId);
        var deleted = await unlink.ExecuteNonQueryAsync(cancellationToken);
        if (deleted == 0)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "academy_link_not_found";
        }

        await RecordAuditAsync(connection, transaction, institutionId, userId,
            "institution.academy_unlinked", "academy", academyId, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    private static async Task RecordAuditAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid institutionId, Guid actorUserId, string action,
        string resourceType, string resourceId, CancellationToken cancellationToken)
    {
        await using var audit = new NpgsqlCommand("""
            INSERT INTO public.institution_audit_events
                (id, institution_id, actor_user_id, action, resource_type, resource_id)
            VALUES (@id, @institution_id, @actor_id, @action, @resource_type, @resource_id);
            """, connection, transaction);
        audit.Parameters.AddWithValue("id", Guid.NewGuid());
        audit.Parameters.AddWithValue("institution_id", institutionId);
        audit.Parameters.AddWithValue("actor_id", actorUserId);
        audit.Parameters.AddWithValue("action", action);
        audit.Parameters.AddWithValue("resource_type", resourceType);
        audit.Parameters.AddWithValue("resource_id", resourceId);
        await audit.ExecuteNonQueryAsync(cancellationToken);
    }

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}
