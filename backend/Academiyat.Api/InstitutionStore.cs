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

public sealed record InstitutionAdminView(
    Guid InstitutionId,
    string Slug,
    string LegalName,
    JsonElement DisplayName,
    string? CountryCode,
    string Status,
    DateTimeOffset CreatedAt);

public sealed record InstitutionAcademyView(
    string AcademyId,
    JsonElement DisplayName,
    string Stage,
    string Status,
    DateTimeOffset LinkedAt);

public sealed record InstitutionRecoveryCandidate(
    Guid UserId, string Email, string Role, DateTimeOffset JoinedAt);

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
        string ownerEmail,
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
        if (!MembershipEmailPolicy.IsValid(ownerEmail))
            return (null, "invalid_owner_email");
        var normalizedOwnerEmail = ownerEmail.Trim().ToUpperInvariant();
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
            Guid ownerUserId;
            await using (var ownerLookup = new NpgsqlCommand("""
                SELECT id FROM public.academy_users
                WHERE normalized_email = @email AND is_active = true
                LIMIT 1
                FOR SHARE;
                """, connection, transaction))
            {
                ownerLookup.Parameters.AddWithValue("email", normalizedOwnerEmail);
                var ownerResult = await ownerLookup.ExecuteScalarAsync(cancellationToken);
                if (ownerResult is not Guid id)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return (null, "owner_account_not_found");
                }
                ownerUserId = id;
            }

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

    public async Task<IReadOnlyList<InstitutionAdminView>> ListAllForAdminAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        const string sql = """
            SELECT id, slug, legal_name, display_name::text, country_code, status, created_at
            FROM public.institutions
            ORDER BY created_at DESC, id;
            """;
        var results = new List<InstitutionAdminView>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var displayName = JsonDocument.Parse(reader.GetString(3));
            results.Add(new InstitutionAdminView(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                displayName.RootElement.Clone(),
                reader.IsDBNull(4) ? null : reader.GetString(4).Trim(),
                reader.GetString(5),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc))));
        }
        return results;
    }

    public async Task<string?> UpdateProfileAsync(
        Guid actorUserId, Guid institutionId, string legalName,
        string displayNameJson, string? countryCode,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        legalName = (legalName ?? string.Empty).Trim();
        countryCode = string.IsNullOrWhiteSpace(countryCode)
            ? null : countryCode.Trim().ToUpperInvariant();
        if (legalName.Length is < 2 or > 200) return "invalid_institution_name";
        if (countryCode is not null && !Regex.IsMatch(countryCode, "^[A-Z]{2}$"))
            return "invalid_country_code";
        try
        {
            using var displayName = JsonDocument.Parse(displayNameJson);
            if (displayName.RootElement.ValueKind != JsonValueKind.Object)
                return "invalid_display_name";
        }
        catch (JsonException)
        {
            return "invalid_display_name";
        }

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE i.id = @institution_id AND m.user_id = @actor_id
              AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin')
            FOR UPDATE OF i, m, u;
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("institution_id", institutionId);
            access.Parameters.AddWithValue("actor_id", actorUserId);
            var status = await access.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_forbidden";
            }
        }

        await using (var update = new NpgsqlCommand("""
            UPDATE public.institutions
            SET legal_name = @legal_name,
                display_name = @display_name::jsonb,
                country_code = @country_code,
                updated_at = now()
            WHERE id = @institution_id AND status = 'active';
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("institution_id", institutionId);
            update.Parameters.AddWithValue("legal_name", legalName);
            update.Parameters.AddWithValue("display_name", displayNameJson);
            update.Parameters.AddWithValue("country_code", (object?)countryCode ?? DBNull.Value);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_not_found";
            }
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.profile_updated", "institution", institutionId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> SetStatusAsync(
        Guid actorUserId, Guid institutionId, string status,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (status is not ("active" or "suspended" or "archived"))
            return "invalid_institution_status";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var update = new NpgsqlCommand("""
            UPDATE public.institutions
            SET status = @status, updated_at = now()
            WHERE id = @institution_id AND status <> 'archived'
            RETURNING status;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("institution_id", institutionId);
            update.Parameters.AddWithValue("status", status);
            var updatedStatus = await update.ExecuteScalarAsync(cancellationToken);
            if (updatedStatus is null || updatedStatus is DBNull)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_not_found_or_archived";
            }
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            $"institution.status_{status}", "institution", institutionId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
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
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.user_id = @user_id AND m.status = 'active'
              AND i.status = 'active'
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
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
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
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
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
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.user_id = @user_id AND m.institution_id = @institution_id
              AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin', 'institution_academic_manager')
            FOR UPDATE OF i, m, u;
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("user_id", userId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            var status = await access.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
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
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.user_id = @user_id AND m.institution_id = @institution_id
              AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin', 'institution_academic_manager')
            FOR UPDATE OF i, m, u;
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("user_id", userId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            var status = await access.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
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


    public async Task<object?> GetOverviewReportAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH access AS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
            ),
            linked AS (
                SELECT ia.academy_id
                FROM public.institution_academies ia
                JOIN public.academies a
                  ON a.id = ia.academy_id AND a.status = 'active'
                WHERE ia.institution_id = @institution_id
            ),
            academy_totals AS (
                SELECT count(*)::integer AS academy_count
                FROM linked
            ),
            learner_totals AS (
                SELECT count(DISTINCT am.user_id)::integer AS active_learner_count
                FROM linked l
                JOIN public.academy_memberships am ON am.academy_id = l.academy_id
                JOIN public.academy_users u ON u.id = am.user_id AND u.is_active = true
                WHERE am.role = 'student' AND am.status = 'active'
            ),
            instructor_totals AS (
                SELECT count(DISTINCT am.user_id)::integer AS active_instructor_count
                FROM linked l
                JOIN public.academy_memberships am ON am.academy_id = l.academy_id
                JOIN public.academy_users u ON u.id = am.user_id AND u.is_active = true
                WHERE am.role = 'instructor' AND am.status = 'active'
            ),
            enrollment_totals AS (
                SELECT
                    count(*) FILTER (WHERE ce.status = 'active')::integer AS active_enrollment_count,
                    count(*) FILTER (WHERE ce.status = 'completed')::integer AS completed_enrollment_count
                FROM linked l
                JOIN public.course_enrollments ce ON ce.academy_id = l.academy_id
            )
            SELECT
                (SELECT count(*) FROM access) > 0,
                at.academy_count,
                lt.active_learner_count,
                it.active_instructor_count,
                et.active_enrollment_count,
                et.completed_enrollment_count,
                now()
            FROM academy_totals at
            CROSS JOIN learner_totals lt
            CROSS JOIN instructor_totals it
            CROSS JOIN enrollment_totals et;
            """, connection);
        command.Parameters.AddWithValue("user_id", actorUserId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken) || !reader.GetBoolean(0))
            return null;
        return new
        {
            institutionId,
            academyCount = reader.GetInt32(1),
            activeLearnerCount = reader.GetInt32(2),
            activeInstructorCount = reader.GetInt32(3),
            activeEnrollmentCount = reader.GetInt32(4),
            completedEnrollmentCount = reader.GetInt32(5),
            generatedAt = new DateTimeOffset(reader.GetDateTime(6))
        };
    }

    public async Task<IReadOnlyList<object>?> GetCourseEnrollmentReportAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        if (await GetOverviewReportAsync(actorUserId, institutionId, cancellationToken) is null)
            return null;
        const string sql = """
            WITH access AS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
            ),
            linked AS (
                SELECT ia.academy_id
                FROM public.institution_academies ia
                JOIN public.academies a ON a.id = ia.academy_id AND a.status = 'active'
                WHERE ia.institution_id = @institution_id
            )
            SELECT
                e.academy_id,
                e.course_id,
                COALESCE(
                    (SELECT oi.course_title
                     FROM public.marketplace_course_order_items oi
                     JOIN public.marketplace_course_orders o ON o.id = oi.order_id
                     WHERE o.academy_id = e.academy_id
                       AND oi.course_id = e.course_id
                       AND o.status IN ('paid','partially_refunded','refunded')
                       AND oi.course_title <> '{}'::jsonb
                     ORDER BY o.paid_at DESC NULLS LAST, o.created_at DESC
                     LIMIT 1),
                    jsonb_build_object('en', e.course_id)
                ) AS course_title,
                count(*) FILTER (WHERE e.status = 'active')::integer AS active_enrollment_count,
                count(*) FILTER (WHERE e.status = 'completed')::integer AS completed_enrollment_count,
                count(DISTINCT e.user_id)::integer AS enrolled_learner_count,
                max(e.enrolled_at) AS latest_enrollment_at
            FROM linked l
            JOIN public.course_enrollments e ON e.academy_id = l.academy_id
            WHERE e.status IN ('active','completed')
              AND EXISTS (SELECT 1 FROM access)
            GROUP BY e.academy_id, e.course_id
            ORDER BY active_enrollment_count DESC, completed_enrollment_count DESC,
                     e.academy_id, e.course_id;
            """;
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", actorUserId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var courseTitle = JsonDocument.Parse(reader.GetString(2));
            results.Add(new
            {
                academyId = reader.GetString(0),
                courseId = reader.GetString(1),
                courseTitle = courseTitle.RootElement.Clone(),
                activeEnrollmentCount = reader.GetInt32(3),
                completedEnrollmentCount = reader.GetInt32(4),
                enrolledLearnerCount = reader.GetInt32(5),
                latestEnrollmentAt = new DateTimeOffset(DateTime.SpecifyKind(
                    reader.GetDateTime(6), DateTimeKind.Utc))
            });
        }
        return results;
    }

    public async Task<IReadOnlyList<object>?> GetCourseProgressReportAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        if (await GetOverviewReportAsync(actorUserId, institutionId, cancellationToken) is null)
            return null;
        const string sql = """
            WITH access AS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
            ),
            linked AS (
                SELECT ia.academy_id
                FROM public.institution_academies ia
                JOIN public.academies a ON a.id = ia.academy_id AND a.status = 'active'
                WHERE ia.institution_id = @institution_id
            )
            SELECT
                e.academy_id,
                e.course_id,
                COALESCE(
                    (SELECT oi.course_title
                     FROM public.marketplace_course_order_items oi
                     JOIN public.marketplace_course_orders o ON o.id = oi.order_id
                     WHERE o.academy_id = e.academy_id
                       AND oi.course_id = e.course_id
                       AND o.status IN ('paid','partially_refunded','refunded')
                       AND oi.course_title <> '{}'::jsonb
                     ORDER BY o.paid_at DESC NULLS LAST, o.created_at DESC
                     LIMIT 1),
                    jsonb_build_object('en', e.course_id)
                ) AS course_title,
                count(DISTINCT e.user_id)::integer AS enrolled_learner_count,
                count(lp.id)::integer AS tracked_lesson_records,
                count(lp.id) FILTER (WHERE lp.state = 'completed')::integer AS completed_lesson_records,
                count(lp.id) FILTER (WHERE lp.state = 'in_progress')::integer AS in_progress_lesson_records,
                count(lp.id) FILTER (WHERE lp.state = 'not_started')::integer AS not_started_lesson_records,
                COALESCE(round(avg(lp.progress_percent), 2), 0)::numeric(5,2) AS average_recorded_progress,
                max(lp.updated_at) AS latest_progress_update
            FROM linked l
            JOIN public.course_enrollments e ON e.academy_id = l.academy_id
            LEFT JOIN public.lesson_progress lp ON lp.enrollment_id = e.id
            WHERE e.status IN ('active','completed')
              AND EXISTS (SELECT 1 FROM access)
            GROUP BY e.academy_id, e.course_id
            ORDER BY average_recorded_progress DESC, e.academy_id, e.course_id;
            """;
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", actorUserId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var courseTitle = JsonDocument.Parse(reader.GetString(2));
            results.Add(new
            {
                academyId = reader.GetString(0),
                courseId = reader.GetString(1),
                courseTitle = courseTitle.RootElement.Clone(),
                enrolledLearnerCount = reader.GetInt32(3),
                trackedLessonRecords = reader.GetInt32(4),
                completedLessonRecords = reader.GetInt32(5),
                inProgressLessonRecords = reader.GetInt32(6),
                notStartedLessonRecords = reader.GetInt32(7),
                averageRecordedProgress = reader.GetDecimal(8),
                latestProgressUpdate = reader.IsDBNull(9)
                    ? (DateTimeOffset?)null
                    : new DateTimeOffset(DateTime.SpecifyKind(
                        reader.GetDateTime(9), DateTimeKind.Utc))
            });
        }
        return results;
    }

    public async Task<IReadOnlyList<object>?> GetAssessmentPerformanceReportAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        if (await GetOverviewReportAsync(actorUserId, institutionId, cancellationToken) is null)
            return null;
        const string sql = """
            WITH access AS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
            ),
            linked AS (
                SELECT ia.academy_id
                FROM public.institution_academies ia
                JOIN public.academies a ON a.id = ia.academy_id AND a.status = 'active'
                WHERE ia.institution_id = @institution_id
            )
            SELECT
                e.academy_id,
                e.course_id,
                COALESCE(
                    (SELECT oi.course_title
                     FROM public.marketplace_course_order_items oi
                     JOIN public.marketplace_course_orders o ON o.id = oi.order_id
                     WHERE o.academy_id = e.academy_id
                       AND oi.course_id = e.course_id
                       AND o.status IN ('paid','partially_refunded','refunded')
                       AND oi.course_title <> '{}'::jsonb
                     ORDER BY o.paid_at DESC NULLS LAST, o.created_at DESC
                     LIMIT 1),
                    jsonb_build_object('en', e.course_id)
                ) AS course_title,
                count(a.id)::integer AS total_attempts,
                count(a.id) FILTER (WHERE a.submitted_at IS NOT NULL)::integer AS submitted_attempts,
                count(a.id) FILTER (WHERE a.submitted_at IS NOT NULL AND a.passed IS NOT NULL)::integer AS evaluated_attempts,
                count(a.id) FILTER (WHERE a.submitted_at IS NOT NULL AND a.passed = true)::integer AS passed_attempts,
                count(DISTINCT e.user_id) FILTER (WHERE a.submitted_at IS NOT NULL)::integer AS learners_with_submissions,
                COALESCE(
                    round(
                        100.0 * count(a.id) FILTER (WHERE a.submitted_at IS NOT NULL AND a.passed = true)
                        / NULLIF(count(a.id) FILTER (WHERE a.submitted_at IS NOT NULL AND a.passed IS NOT NULL), 0),
                        2
                    ),
                    0
                )::numeric(5,2) AS pass_rate_percent,
                COALESCE(
                    round(avg(100.0 * a.score / NULLIF(a.max_score, 0))
                        FILTER (WHERE a.submitted_at IS NOT NULL AND a.score IS NOT NULL
                                AND a.max_score IS NOT NULL AND a.max_score > 0), 2),
                    0
                )::numeric(5,2) AS average_score_percent,
                max(a.submitted_at) AS latest_submission_at
            FROM linked l
            JOIN public.course_enrollments e ON e.academy_id = l.academy_id
            LEFT JOIN public.assessment_attempts a ON a.enrollment_id = e.id
            WHERE e.status IN ('active','completed')
              AND EXISTS (SELECT 1 FROM access)
            GROUP BY e.academy_id, e.course_id
            HAVING count(a.id) > 0
            ORDER BY pass_rate_percent DESC, e.academy_id, e.course_id;
            """;
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", actorUserId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var courseTitle = JsonDocument.Parse(reader.GetString(2));
            results.Add(new
            {
                academyId = reader.GetString(0),
                courseId = reader.GetString(1),
                courseTitle = courseTitle.RootElement.Clone(),
                totalAttempts = reader.GetInt32(3),
                submittedAttempts = reader.GetInt32(4),
                evaluatedAttempts = reader.GetInt32(5),
                passedAttempts = reader.GetInt32(6),
                learnersWithSubmissions = reader.GetInt32(7),
                passRatePercent = reader.GetDecimal(8),
                averageScorePercent = reader.GetDecimal(9),
                latestSubmissionAt = reader.IsDBNull(10)
                    ? (DateTimeOffset?)null
                    : new DateTimeOffset(DateTime.SpecifyKind(
                        reader.GetDateTime(10), DateTimeKind.Utc))
            });
        }
        return results;
    }

    public async Task<IReadOnlyList<object>?> GetEnrollmentTrendReportAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        const string sql = """
            WITH access AS (
                SELECT 1
                FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id
                  AND m.institution_id = @institution_id
                  AND m.status = 'active'
                  AND i.status = 'active'
            ),
            linked AS (
                SELECT ia.academy_id
                FROM public.institution_academies ia
                JOIN public.academies a ON a.id = ia.academy_id AND a.status = 'active'
                WHERE ia.institution_id = @institution_id
            ),
            months AS (
                SELECT generate_series(
                    date_trunc('month', now()) - interval '11 months',
                    date_trunc('month', now()),
                    interval '1 month'
                ) AS month_start
            ),
            totals AS (
                SELECT date_trunc('month', e.enrolled_at) AS month_start,
                       count(*)::integer AS enrollment_count,
                       count(DISTINCT e.user_id)::integer AS learner_count
                FROM linked l
                JOIN public.course_enrollments e ON e.academy_id = l.academy_id
                WHERE e.status IN ('active','completed')
                  AND e.enrolled_at >= date_trunc('month', now()) - interval '11 months'
                  AND e.enrolled_at < date_trunc('month', now()) + interval '1 month'
                  AND EXISTS (SELECT 1 FROM access)
                GROUP BY date_trunc('month', e.enrolled_at)
            )
            SELECT m.month_start,
                   COALESCE(t.enrollment_count, 0)::integer,
                   COALESCE(t.learner_count, 0)::integer
            FROM months m
            CROSS JOIN access
            LEFT JOIN totals t USING (month_start)
            ORDER BY m.month_start;
            """;
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", actorUserId);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var authorized = false;
        while (await reader.ReadAsync(cancellationToken))
        {
            authorized = true;
            results.Add(new
            {
                month = new DateTimeOffset(DateTime.SpecifyKind(
                    reader.GetDateTime(0), DateTimeKind.Utc)).ToString("yyyy-MM"),
                enrollmentCount = reader.GetInt32(1),
                learnerCount = reader.GetInt32(2)
            });
        }
        if (!authorized)
        {
            await reader.DisposeAsync();
            await using var access = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM public.institution_memberships m
                    JOIN public.institutions i ON i.id = m.institution_id
                    JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                    WHERE m.user_id = @user_id AND m.institution_id = @institution_id
                      AND m.status = 'active' AND i.status = 'active'
                );
                """, connection);
            access.Parameters.AddWithValue("user_id", actorUserId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            if (!((bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false)))
                return null;
        }
        return results;
    }

    public async Task<string?> ResendInvitationAsync(
        Guid actorUserId, Guid institutionId, Guid memberUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        string? email = null;
        string? role = null;
        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        {
            await using (var access = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1
                    FROM public.institution_memberships actor
                    JOIN public.institutions i ON i.id = actor.institution_id
                    JOIN public.academy_users actor_user ON actor_user.id = actor.user_id AND actor_user.is_active = true
                    WHERE actor.institution_id = @institution_id
                      AND actor.user_id = @actor_id
                      AND actor.status = 'active'
                      AND actor.role IN ('institution_owner', 'institution_admin')
                      AND i.status = 'active'
                );
                """, connection))
            {
                access.Parameters.AddWithValue("institution_id", institutionId);
                access.Parameters.AddWithValue("actor_id", actorUserId);
                if (!(bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false))
                    return "institution_forbidden";
            }

            await using var command = new NpgsqlCommand("""
                SELECT u.email, m.role
                FROM public.institution_memberships m
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.institution_id = @institution_id
                  AND m.user_id = @member_id
                  AND m.status = 'pending';
                """, connection);
            command.Parameters.AddWithValue("institution_id", institutionId);
            command.Parameters.AddWithValue("member_id", memberUserId);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                email = reader.GetString(0);
                role = reader.GetString(1);
            }
        }
        if (email is null || role is null) return "invitation_not_resendable";
        return await AddMemberAsync(actorUserId, institutionId, email, role,
            cancellationToken, resendPendingInvitation: true);
    }

    public async Task<IReadOnlyList<object>?> ListMembersAsync(
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM public.institution_memberships m
                JOIN public.institutions i ON i.id = m.institution_id
                JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.user_id = @user_id AND m.institution_id = @institution_id
                  AND m.status = 'active' AND i.status = 'active'
            );
            """, connection))
        {
            access.Parameters.AddWithValue("user_id", actorUserId);
            access.Parameters.AddWithValue("institution_id", institutionId);
            if (!(bool)(await access.ExecuteScalarAsync(cancellationToken) ?? false))
                return null;
        }

        var members = new List<object>();
        await using var command = new NpgsqlCommand("""
            SELECT m.user_id, u.email, m.role, m.status, m.joined_at, m.created_at,
                   m.invitation_expires_at
            FROM public.institution_memberships m
            JOIN public.academy_users u ON u.id = m.user_id
            WHERE m.institution_id = @institution_id
            ORDER BY CASE m.role
                WHEN 'institution_owner' THEN 0
                WHEN 'institution_admin' THEN 1
                ELSE 2 END, u.email;
            """, connection);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            members.Add(new
            {
                userId = reader.GetGuid(0),
                email = reader.GetString(1),
                role = reader.GetString(2),
                status = reader.GetString(3),
                joinedAt = reader.IsDBNull(4) ? (DateTimeOffset?)null :
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                createdAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                expiresAt = reader.IsDBNull(6) ? (DateTimeOffset?)null :
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc))
            });
        }
        return members;
    }

    public async Task<string?> AddMemberAsync(
        Guid actorUserId, Guid institutionId, string email, string role,
        CancellationToken cancellationToken, bool resendPendingInvitation = false)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!MembershipEmailPolicy.IsValid(email)) return "invalid_email";
        var normalizedEmail = email.Trim().ToUpperInvariant();
        if (role is not ("institution_admin" or "institution_academic_manager"
            or "institution_finance" or "institution_viewer"))
            return "invalid_institution_role";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE i.id = @institution_id AND m.user_id = @actor_id
              AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin')
            FOR UPDATE OF i, m, u;
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("institution_id", institutionId);
            access.Parameters.AddWithValue("actor_id", actorUserId);
            var status = await access.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_forbidden";
            }
        }

        Guid targetUserId;
        await using (var target = new NpgsqlCommand("""
            SELECT id FROM public.academy_users
            WHERE normalized_email = @email AND is_active = true
            LIMIT 1
            FOR SHARE;
            """, connection, transaction))
        {
            target.Parameters.AddWithValue("email", normalizedEmail);
            var result = await target.ExecuteScalarAsync(cancellationToken);
            if (result is not Guid id)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "active_user_not_found";
            }
            targetUserId = id;
        }

        await using (var existing = new NpgsqlCommand("""
            SELECT role FROM public.institution_memberships
            WHERE institution_id = @institution_id AND user_id = @user_id
            FOR UPDATE;
            """, connection, transaction))
        {
            existing.Parameters.AddWithValue("institution_id", institutionId);
            existing.Parameters.AddWithValue("user_id", targetUserId);
            var existingRole = await existing.ExecuteScalarAsync(cancellationToken);
            if (existingRole is string currentRole && currentRole == "institution_owner")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_owner_protected";
            }
        }

        await using (var existing = new NpgsqlCommand("""
            SELECT CASE
                WHEN status = 'pending' AND invitation_expires_at <= now() THEN 'expired'
                ELSE status
            END
            FROM public.institution_memberships
            WHERE institution_id = @institution_id AND user_id = @user_id
            FOR UPDATE;
            """, connection, transaction))
        {
            existing.Parameters.AddWithValue("institution_id", institutionId);
            existing.Parameters.AddWithValue("user_id", targetUserId);
            var status = await existing.ExecuteScalarAsync(cancellationToken);
            if (status is string currentStatus && currentStatus == "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "user_already_member";
            }
            if (status is string pendingStatus && pendingStatus == "pending"
                && !resendPendingInvitation)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "invitation_already_pending";
            }
        }

        await using (var invitation = new NpgsqlCommand("""
            INSERT INTO public.institution_memberships
                (institution_id, user_id, role, status, invited_by, joined_at,
                 invitation_expires_at)
            VALUES (@institution_id, @user_id, @role, 'pending', @actor_id, NULL,
                    now() + interval '30 days')
            ON CONFLICT (institution_id, user_id) DO UPDATE
            SET role = EXCLUDED.role, status = 'pending',
                invited_by = EXCLUDED.invited_by, joined_at = NULL,
                invitation_expires_at = EXCLUDED.invitation_expires_at;
            """, connection, transaction))
        {
            invitation.Parameters.AddWithValue("institution_id", institutionId);
            invitation.Parameters.AddWithValue("user_id", targetUserId);
            invitation.Parameters.AddWithValue("role", role);
            invitation.Parameters.AddWithValue("actor_id", actorUserId);
            await invitation.ExecuteNonQueryAsync(cancellationToken);
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            resendPendingInvitation ? "institution.invitation_resent" : "institution.invitation_created",
            "membership", targetUserId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<IReadOnlyList<object>> ListInvitationsForUserAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        var invitations = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var expire = new NpgsqlCommand("""
            WITH expired AS (
                UPDATE public.institution_memberships
                SET status = 'expired'
                WHERE user_id = @user_id
                  AND status = 'pending'
                  AND invitation_expires_at <= now()
                RETURNING institution_id, user_id
            )
            INSERT INTO public.institution_audit_events
                (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
            SELECT gen_random_uuid(), institution_id, NULL,
                   'institution.invitation_expired', 'membership', user_id::text,
                   '{}'::jsonb
            FROM expired;
            """, connection))
        {
            expire.Parameters.AddWithValue("user_id", userId);
            await expire.ExecuteNonQueryAsync(cancellationToken);
        }
        await using var command = new NpgsqlCommand("""
            SELECT i.id, i.slug, i.legal_name, i.display_name::text,
                   m.role, m.created_at, m.invitation_expires_at, inviter.email
            FROM public.institution_memberships m
            JOIN public.institutions i ON i.id = m.institution_id
            JOIN public.academy_users invitee ON invitee.id = m.user_id AND invitee.is_active = true
            LEFT JOIN public.academy_users inviter ON inviter.id = m.invited_by
            WHERE m.user_id = @user_id AND m.status = 'pending'
              AND m.invitation_expires_at > now()
              AND i.status = 'active'
            ORDER BY m.created_at DESC, i.id;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var displayName = JsonDocument.Parse(reader.GetString(3));
            invitations.Add(new
            {
                institutionId = reader.GetGuid(0),
                slug = reader.GetString(1),
                legalName = reader.GetString(2),
                displayName = displayName.RootElement.Clone(),
                role = reader.GetString(4),
                invitedAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                expiresAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                invitedByEmail = reader.IsDBNull(7) ? null : reader.GetString(7)
            });
        }
        return invitations;
    }

    public async Task<string?> AcceptInvitationAsync(
        Guid userId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var accept = new NpgsqlCommand("""
            UPDATE public.institution_memberships m
            SET status = 'active', joined_at = now()
            FROM public.institutions i
            WHERE m.institution_id = @institution_id
              AND m.user_id = @user_id
              AND m.status = 'pending'
              AND m.invitation_expires_at > now()
              AND i.id = m.institution_id
              AND i.status = 'active'
              AND EXISTS (
                  SELECT 1 FROM public.academy_users u
                  WHERE u.id = m.user_id AND u.is_active = true
              )
            RETURNING m.role;
            """, connection, transaction))
        {
            accept.Parameters.AddWithValue("institution_id", institutionId);
            accept.Parameters.AddWithValue("user_id", userId);
            var role = await accept.ExecuteScalarAsync(cancellationToken);
            if (role is null || role is DBNull)
            {
                await using var expire = new NpgsqlCommand("""
                    UPDATE public.institution_memberships
                    SET status = 'expired'
                    WHERE institution_id = @institution_id AND user_id = @user_id
                      AND status = 'pending' AND invitation_expires_at <= now()
                    RETURNING user_id;
                    """, connection, transaction);
                expire.Parameters.AddWithValue("institution_id", institutionId);
                expire.Parameters.AddWithValue("user_id", userId);
                var expiredUser = await expire.ExecuteScalarAsync(cancellationToken);
                if (expiredUser is Guid)
                {
                    await RecordAuditAsync(connection, transaction, institutionId, userId,
                        "institution.invitation_expired", "membership",
                        userId.ToString("D"), cancellationToken);
                    await transaction.CommitAsync(cancellationToken);
                    return "invitation_expired";
                }
                await transaction.RollbackAsync(cancellationToken);
                return "invitation_not_found";
            }
        }

        await RecordAuditAsync(connection, transaction, institutionId, userId,
            "institution.invitation_accepted", "membership", userId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> DeclineInvitationAsync(
        Guid userId, Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var decline = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET status = 'revoked'
            WHERE institution_id = @institution_id
              AND user_id = @user_id
              AND status = 'pending'
              AND invitation_expires_at > now()
              AND EXISTS (
                  SELECT 1 FROM public.academy_users u
                  WHERE u.id = public.institution_memberships.user_id AND u.is_active = true
              )
            RETURNING user_id;
            """, connection, transaction);
        decline.Parameters.AddWithValue("institution_id", institutionId);
        decline.Parameters.AddWithValue("user_id", userId);
        var declined = await decline.ExecuteScalarAsync(cancellationToken);
        if (declined is not Guid)
        {
            await using var expire = new NpgsqlCommand("""
                UPDATE public.institution_memberships
                SET status = 'expired'
                WHERE institution_id = @institution_id AND user_id = @user_id
                  AND status = 'pending' AND invitation_expires_at <= now()
                RETURNING user_id;
                """, connection, transaction);
            expire.Parameters.AddWithValue("institution_id", institutionId);
            expire.Parameters.AddWithValue("user_id", userId);
            var expired = await expire.ExecuteScalarAsync(cancellationToken);
            if (expired is Guid)
            {
                await RecordAuditAsync(connection, transaction, institutionId, userId,
                    "institution.invitation_expired", "membership",
                    userId.ToString("D"), cancellationToken);
                await transaction.CommitAsync(cancellationToken);
                return "invitation_expired";
            }
            await transaction.RollbackAsync(cancellationToken);
            return "invitation_not_found";
        }

        await RecordAuditAsync(connection, transaction, institutionId, userId,
            "institution.invitation_declined", "membership", userId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> RevokeMemberAsync(
        Guid actorUserId, Guid institutionId, Guid memberUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (actorUserId == memberUserId) return "cannot_revoke_self";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using (var access = new NpgsqlCommand("""
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE i.id = @institution_id AND m.user_id = @actor_id
              AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin')
            FOR UPDATE OF i;
            """, connection, transaction))
        {
            access.Parameters.AddWithValue("institution_id", institutionId);
            access.Parameters.AddWithValue("actor_id", actorUserId);
            var status = await access.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_forbidden";
            }
        }

        await using (var target = new NpgsqlCommand("""
            SELECT role FROM public.institution_memberships
            WHERE institution_id = @institution_id AND user_id = @member_id
            FOR UPDATE;
            """, connection, transaction))
        {
            target.Parameters.AddWithValue("institution_id", institutionId);
            target.Parameters.AddWithValue("member_id", memberUserId);
            var role = await target.ExecuteScalarAsync(cancellationToken);
            if (role is null || role is DBNull)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_member_not_found";
            }
            if ((string)role == "institution_owner")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_owner_protected";
            }
        }

        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET status = 'revoked'
            WHERE institution_id = @institution_id AND user_id = @member_id;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("institution_id", institutionId);
            revoke.Parameters.AddWithValue("member_id", memberUserId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.member_revoked", "membership", memberUserId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> TransferOwnershipAsync(
        Guid actorUserId, Guid institutionId, Guid newOwnerUserId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (actorUserId == newOwnerUserId) return "same_owner";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await using (var institutionLock = new NpgsqlCommand("""
            SELECT i.status
            FROM public.institutions i
            JOIN public.institution_memberships current_owner
              ON current_owner.institution_id = i.id
            JOIN public.academy_users current_owner_user
              ON current_owner_user.id = current_owner.user_id AND current_owner_user.is_active = true
            WHERE i.id = @institution_id
              AND current_owner.user_id = @actor_id
              AND current_owner.role = 'institution_owner'
              AND current_owner.status = 'active'
            FOR UPDATE OF i, current_owner, current_owner_user;
            """, connection, transaction))
        {
            institutionLock.Parameters.AddWithValue("institution_id", institutionId);
            institutionLock.Parameters.AddWithValue("actor_id", actorUserId);
            var status = await institutionLock.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_owner_required";
            }
        }

        await using (var target = new NpgsqlCommand("""
            SELECT m.role
            FROM public.institution_memberships m
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.institution_id = @institution_id
              AND m.user_id = @new_owner_id
              AND m.status = 'active'
              AND m.role = 'institution_admin'
            FOR UPDATE OF m, u;
            """, connection, transaction))
        {
            target.Parameters.AddWithValue("institution_id", institutionId);
            target.Parameters.AddWithValue("new_owner_id", newOwnerUserId);
            var role = await target.ExecuteScalarAsync(cancellationToken);
            if (role is null || role is DBNull)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "new_owner_must_be_active_member";
            }
        }

        await using (var demote = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET role = 'institution_admin'
            WHERE institution_id = @institution_id
              AND user_id = @actor_id
              AND role = 'institution_owner'
              AND status = 'active';
            """, connection, transaction))
        {
            demote.Parameters.AddWithValue("institution_id", institutionId);
            demote.Parameters.AddWithValue("actor_id", actorUserId);
            if (await demote.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_owner_required";
            }
        }

        await using (var promote = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET role = 'institution_owner'
            WHERE institution_id = @institution_id
              AND user_id = @new_owner_id
              AND status = 'active';
            """, connection, transaction))
        {
            promote.Parameters.AddWithValue("institution_id", institutionId);
            promote.Parameters.AddWithValue("new_owner_id", newOwnerUserId);
            if (await promote.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "new_owner_must_be_active_member";
            }
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.ownership_transferred", "membership",
            newOwnerUserId.ToString("D"), cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<IReadOnlyList<InstitutionRecoveryCandidate>?> ListRecoveryCandidatesAsync(
        Guid institutionId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        const string sql = """
            SELECT m.user_id, u.email, m.role, m.joined_at
            FROM public.institution_memberships m
            JOIN public.institutions i ON i.id = m.institution_id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.institution_id = @institution_id
              AND m.status = 'active'
              AND m.role = 'institution_admin'
              AND i.status = 'active'
            ORDER BY m.joined_at, u.email;
            """;
        var results = new List<InstitutionRecoveryCandidate>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("institution_id", institutionId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new InstitutionRecoveryCandidate(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(3), DateTimeKind.Utc))));
        }
        return results;
    }

    public async Task<string?> RecoverOwnershipAsync(
        Guid superAdminUserId, Guid institutionId, Guid newOwnerUserId,
        string reason, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        reason = (reason ?? string.Empty).Trim();
        if (reason.Length is < 12 or > 1000) return "invalid_recovery_reason";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await using (var institutionLock = new NpgsqlCommand("""
            SELECT status
            FROM public.institutions
            WHERE id = @institution_id
            FOR UPDATE;
            """, connection, transaction))
        {
            institutionLock.Parameters.AddWithValue("institution_id", institutionId);
            var status = await institutionLock.ExecuteScalarAsync(cancellationToken);
            if (status is null || status is DBNull || (string)status != "active")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "institution_not_active";
            }
        }

        await using (var target = new NpgsqlCommand("""
            SELECT m.role
            FROM public.institution_memberships m
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE m.institution_id = @institution_id
              AND m.user_id = @new_owner_id
              AND m.status = 'active'
              AND m.role = 'institution_admin'
            FOR UPDATE OF m, u;
            """, connection, transaction))
        {
            target.Parameters.AddWithValue("institution_id", institutionId);
            target.Parameters.AddWithValue("new_owner_id", newOwnerUserId);
            var role = await target.ExecuteScalarAsync(cancellationToken);
            if (role is null || role is DBNull)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "recovery_target_must_be_active_member";
            }
            if ((string)role == "institution_owner")
            {
                await transaction.RollbackAsync(cancellationToken);
                return "recovery_target_already_owner";
            }
        }

        var activeOwnerCount = 0;
        var reachableOwnerExists = false;
        await using (var currentOwner = new NpgsqlCommand("""
            SELECT u.is_active
            FROM public.institution_memberships m
            JOIN public.academy_users u ON u.id = m.user_id
            WHERE m.institution_id = @institution_id
              AND m.role = 'institution_owner'
              AND m.status = 'active'
            FOR UPDATE OF m, u;
            """, connection, transaction))
        {
            currentOwner.Parameters.AddWithValue("institution_id", institutionId);
            await using var reader = await currentOwner.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                activeOwnerCount++;
                reachableOwnerExists |= reader.GetBoolean(0);
            }
        }
        if (activeOwnerCount > 1)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "multiple_active_owners_detected";
        }
        if (reachableOwnerExists)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "owner_recovery_not_eligible";
        }

        await using (var demote = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET role = 'institution_admin'
            WHERE institution_id = @institution_id
              AND role = 'institution_owner'
              AND status = 'active';
            """, connection, transaction))
        {
            demote.Parameters.AddWithValue("institution_id", institutionId);
            var affected = await demote.ExecuteNonQueryAsync(cancellationToken);
            if (affected > 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "multiple_active_owners_detected";
            }
        }

        await using (var promote = new NpgsqlCommand("""
            UPDATE public.institution_memberships
            SET role = 'institution_owner'
            WHERE institution_id = @institution_id
              AND user_id = @new_owner_id
              AND status = 'active';
            """, connection, transaction))
        {
            promote.Parameters.AddWithValue("institution_id", institutionId);
            promote.Parameters.AddWithValue("new_owner_id", newOwnerUserId);
            if (await promote.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "recovery_target_must_be_active_member";
            }
        }

        var metadata = JsonSerializer.Serialize(new
        {
            reason,
            recoveryMethod = "super_admin",
            previousOwnerRole = "institution_admin"
        });
        await RecordAuditAsync(connection, transaction, institutionId, superAdminUserId,
            "institution.ownership_recovered", "membership",
            newOwnerUserId.ToString("D"), cancellationToken, metadata);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    private static async Task RecordAuditAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid institutionId, Guid actorUserId, string action,
        string resourceType, string resourceId, CancellationToken cancellationToken,
        string? metadataJson = null)
    {
        await using var audit = new NpgsqlCommand("""
            INSERT INTO public.institution_audit_events
                (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @institution_id, @actor_id, @action, @resource_type, @resource_id,
                    @metadata::jsonb);
            """, connection, transaction);
        audit.Parameters.AddWithValue("id", Guid.NewGuid());
        audit.Parameters.AddWithValue("institution_id", institutionId);
        audit.Parameters.AddWithValue("actor_id", actorUserId);
        audit.Parameters.AddWithValue("action", action);
        audit.Parameters.AddWithValue("resource_type", resourceType);
        audit.Parameters.AddWithValue("resource_id", resourceId);
        audit.Parameters.AddWithValue("metadata", metadataJson ?? "{}");
        await audit.ExecuteNonQueryAsync(cancellationToken);
    }

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}
