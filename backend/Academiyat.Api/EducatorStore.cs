using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record EducatorProfileRecord(
    Guid UserId,
    string DisplayName,
    string Biography,
    string? CountryCode,
    string? TimeZone,
    string[] Languages,
    string[] TeachingModes,
    short? ExperienceYears,
    bool PublicProfile,
    string Status,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    IReadOnlyList<string> Categories);

public sealed record PublicEducatorProfileRecord(
    string DisplayName,
    string Biography,
    string? CountryCode,
    string[] Languages,
    string[] TeachingModes,
    short? ExperienceYears,
    IReadOnlyList<string> Categories);

public sealed record EducatorCredentialRecord(
    Guid Id,
    Guid UserId,
    string CredentialType,
    string Title,
    string IssuingOrganization,
    string? IssuingCountry,
    DateOnly? IssuedOn,
    DateOnly? ExpiresOn,
    string VerificationStatus,
    string? EvidenceStorageKey,
    Guid? ReviewerUserId,
    DateTimeOffset? ReviewedAt,
    string? ReviewerNote,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record EducatorAffiliationReviewQueueItem(
    Guid Id,
    Guid UserId,
    string EducatorDisplayName,
    string AcademyId,
    string AcademyName,
    string Role,
    DateTimeOffset CreatedAt);

public sealed record EducatorAffiliationRecord(
    Guid Id,
    Guid UserId,
    string AcademyId,
    string Role,
    string Status,
    Guid? ApprovedBy,
    DateTimeOffset? ApprovedAt,
    DateTimeOffset? StartsAt,
    DateTimeOffset? EndsAt,
    DateTimeOffset CreatedAt);

public sealed class EducatorStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;
    private readonly ILogger<EducatorStore> _logger;

    public EducatorStore(IConfiguration configuration, ILogger<EducatorStore> logger)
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

    public async Task<(EducatorProfileRecord? Profile, string? Error)> UpsertProfileAsync(
        Guid userId,
        string displayName,
        string biography,
        string? countryCode,
        string? timeZone,
        IReadOnlyList<string> languages,
        IReadOnlyList<string> teachingModes,
        short? experienceYears,
        bool publicProfile,
        IReadOnlyList<string> categoryCodes,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return (null, "invalid_user");
        if (string.IsNullOrWhiteSpace(displayName) || displayName.Length > 200)
            return (null, "invalid_display_name");
        var safeBiography = biography ?? string.Empty;
        if (safeBiography.Length > 4000) return (null, "biography_too_long");
        if (countryCode is not null && (countryCode.Length != 2 || !countryCode.All(char.IsLetter)))
            return (null, "invalid_country_code");
        if (experienceYears is < 0 or > 80) return (null, "invalid_experience_years");
        if (languages is null || teachingModes is null || categoryCodes is null)
            return (null, "invalid_profile_options");
        if (_dataSource is null) return (null, "database_unavailable");

        var safeLanguages = languages.Where(l => !string.IsNullOrWhiteSpace(l)).Select(l => l.Trim().ToLowerInvariant()).Distinct().Take(20).ToArray();
        var safeModes = teachingModes.Where(m => !string.IsNullOrWhiteSpace(m)).Select(m => m.Trim().ToLowerInvariant()).Distinct().Take(10).ToArray();
        var safeCategories = categoryCodes.Where(c => !string.IsNullOrWhiteSpace(c)).Select(c => c.Trim()).Distinct().ToArray();

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            // Ensure user exists
            await using (var userCheck = new NpgsqlCommand(
                "SELECT 1 FROM academy_users WHERE id = @id AND is_active = true;", connection, transaction))
            {
                userCheck.Parameters.AddWithValue("id", userId);
                if (await userCheck.ExecuteScalarAsync(cancellationToken) is null)
                    return (null, "user_not_found");
            }

            // Validate categories exist
            if (safeCategories.Length > 0)
            {
                await using var catCheck = new NpgsqlCommand("""
                    SELECT count(*) FROM educator_categories
                    WHERE code = ANY(@codes) AND is_active = true;
                    """, connection, transaction);
                catCheck.Parameters.AddWithValue("codes", safeCategories);
                var found = Convert.ToInt64(await catCheck.ExecuteScalarAsync(cancellationToken));
                if (found != safeCategories.Length)
                    return (null, "invalid_category");
            }

            await using (var upsert = new NpgsqlCommand("""
                INSERT INTO educator_profiles (
                    user_id, display_name, biography, country_code, time_zone,
                    languages, teaching_modes, experience_years, public_profile, status,
                    created_at, updated_at)
                VALUES (
                    @user_id, @display_name, @biography, @country_code, @time_zone,
                    @languages, @teaching_modes, @experience_years, @public_profile, 'draft',
                    now(), now())
                ON CONFLICT (user_id) DO UPDATE SET
                    display_name = EXCLUDED.display_name,
                    biography = EXCLUDED.biography,
                    country_code = EXCLUDED.country_code,
                    time_zone = EXCLUDED.time_zone,
                    languages = EXCLUDED.languages,
                    teaching_modes = EXCLUDED.teaching_modes,
                    experience_years = EXCLUDED.experience_years,
                    public_profile = EXCLUDED.public_profile,
                    status = 'draft',
                    updated_at = now()
                RETURNING status, created_at, updated_at;
                """, connection, transaction))
            {
                upsert.Parameters.AddWithValue("user_id", userId);
                upsert.Parameters.AddWithValue("display_name", displayName.Trim());
                upsert.Parameters.AddWithValue("biography", safeBiography);
                upsert.Parameters.AddWithValue("country_code", (object?)countryCode?.ToUpperInvariant() ?? DBNull.Value);
                upsert.Parameters.AddWithValue("time_zone", (object?)timeZone ?? DBNull.Value);
                upsert.Parameters.AddWithValue("languages", safeLanguages);
                upsert.Parameters.AddWithValue("teaching_modes", safeModes);
                upsert.Parameters.AddWithValue("experience_years", (object?)experienceYears ?? DBNull.Value);
                upsert.Parameters.AddWithValue("public_profile", publicProfile);

                await using var reader = await upsert.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return (null, "profile_upsert_failed");
                var status = reader.GetString(0);
                var createdAt = reader.GetDateTime(1);
                var updatedAt = reader.GetDateTime(2);
                await reader.CloseAsync();

                // Replace categories
                await using (var clear = new NpgsqlCommand(
                    "DELETE FROM educator_profile_categories WHERE user_id = @user_id;", connection, transaction))
                {
                    clear.Parameters.AddWithValue("user_id", userId);
                    await clear.ExecuteNonQueryAsync(cancellationToken);
                }

                foreach (var code in safeCategories)
                {
                    await using var insertCat = new NpgsqlCommand("""
                        INSERT INTO educator_profile_categories (user_id, category_code)
                        VALUES (@user_id, @code)
                        ON CONFLICT DO NOTHING;
                        """, connection, transaction);
                    insertCat.Parameters.AddWithValue("user_id", userId);
                    insertCat.Parameters.AddWithValue("code", code);
                    await insertCat.ExecuteNonQueryAsync(cancellationToken);
                }

                await RecordAuditAsync(connection, transaction, userId,
                    "educator.profile_upserted", "educator_profile", userId.ToString(),
                    new JsonObject
                    {
                        ["status"] = status,
                        ["categoryCount"] = safeCategories.Length
                    }, cancellationToken);
                await transaction.CommitAsync(cancellationToken);

                return (new EducatorProfileRecord(
                    userId,
                    displayName.Trim(),
                    biography ?? "",
                    countryCode?.ToUpperInvariant(),
                    timeZone,
                    safeLanguages,
                    safeModes,
                    experienceYears,
                    publicProfile,
                    status,
                    new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
                    safeCategories), null);
            }
        }
        catch (Exception ex)
        {
            await transaction.RollbackAsync(cancellationToken);
            _logger.LogError(ex, "Failed to upsert educator profile for {UserId}", userId);
            throw;
        }
    }

    public async Task<EducatorProfileRecord?> GetProfileAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT display_name, biography, country_code, time_zone, languages, teaching_modes,
                   experience_years, public_profile, status, created_at, updated_at
            FROM educator_profiles
            WHERE user_id = @user_id;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;

        var displayName = reader.GetString(0);
        var biography = reader.GetString(1);
        var countryCode = reader.IsDBNull(2) ? null : reader.GetString(2);
        var timeZone = reader.IsDBNull(3) ? null : reader.GetString(3);
        var languages = reader.GetFieldValue<string[]>(4);
        var modes = reader.GetFieldValue<string[]>(5);
        short? experience = reader.IsDBNull(6) ? null : reader.GetInt16(6);
        var publicProfile = reader.GetBoolean(7);
        var status = reader.GetString(8);
        var createdAt = reader.GetDateTime(9);
        var updatedAt = reader.GetDateTime(10);
        await reader.CloseAsync();

        var categories = new List<string>();
        await using (var catCmd = new NpgsqlCommand("""
            SELECT category_code FROM educator_profile_categories
            WHERE user_id = @user_id ORDER BY category_code;
            """, connection))
        {
            catCmd.Parameters.AddWithValue("user_id", userId);
            await using var catReader = await catCmd.ExecuteReaderAsync(cancellationToken);
            while (await catReader.ReadAsync(cancellationToken))
                categories.Add(catReader.GetString(0));
        }

        return new EducatorProfileRecord(
            userId, displayName, biography, countryCode, timeZone,
            languages, modes, experience, publicProfile, status,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)),
            categories);
    }

    public async Task<PublicEducatorProfileRecord?> GetPublicProfileByCreatorSlugAsync(
        string slug, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        var normalizedSlug = slug?.Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(normalizedSlug) || normalizedSlug.Length > 80)
            return null;

        Guid userId;
        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        await using (var command = new NpgsqlCommand("""
            SELECT p.user_id
            FROM creator_workspaces w
            JOIN educator_profiles p ON p.user_id = w.user_id
            JOIN academy_users u ON u.id = p.user_id
            WHERE w.public_slug = @slug
              AND w.status = 'active'
              AND p.public_profile = true
              AND p.status = 'published'
              AND u.is_active = true
            LIMIT 1;
            """, connection))
        {
            command.Parameters.AddWithValue("slug", normalizedSlug);
            var result = await command.ExecuteScalarAsync(cancellationToken);
            if (result is null) return null;
            userId = (Guid)result;
        }

        var profile = await GetProfileAsync(userId, cancellationToken);
        if (profile is null || !profile.PublicProfile || profile.Status != "published")
            return null;

        return new PublicEducatorProfileRecord(
            profile.DisplayName, profile.Biography, profile.CountryCode,
            profile.Languages, profile.TeachingModes, profile.ExperienceYears,
            profile.Categories);
    }

    public async Task<string?> SubmitForReviewAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return "invalid_user";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE educator_profiles
            SET status = 'submitted', updated_at = now()
            WHERE user_id = @user_id AND status = 'draft'
            RETURNING status;
            """, connection, transaction);
        command.Parameters.AddWithValue("user_id", userId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is null)
        {
            // A retried request (including a concurrent request waiting on the same row)
            // must not fail after the first request has already submitted the profile.
            await using var current = new NpgsqlCommand(
                "SELECT status FROM educator_profiles WHERE user_id = @user_id;",
                connection, transaction);
            current.Parameters.AddWithValue("user_id", userId);
            var currentStatus = await current.ExecuteScalarAsync(cancellationToken) as string;
            if (currentStatus == "submitted")
            {
                await transaction.CommitAsync(cancellationToken);
                return null;
            }

            return "profile_not_found_or_invalid_state";
        }

        await RecordAuditAsync(connection, transaction, userId,
            "educator.profile_submitted", "educator_profile", userId.ToString(),
            new JsonObject { ["status"] = "submitted" }, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<(IReadOnlyList<EducatorProfileRecord> Profiles, string? Error)> ListSubmittedProfilesWithStatusAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            return (Array.Empty<EducatorProfileRecord>(), "database_unavailable");

        try
        {
            return (await ListSubmittedProfilesAsync(cancellationToken), null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Submitted educator profiles could not be loaded");
            return (Array.Empty<EducatorProfileRecord>(), "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Submitted educator profile query timed out");
            return (Array.Empty<EducatorProfileRecord>(), "database_unavailable");
        }
    }

    public async Task<IReadOnlyList<EducatorProfileRecord>> ListSubmittedProfilesAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<EducatorProfileRecord>();

        var profiles = new List<EducatorProfileRecord>();
        var userIds = new List<Guid>();

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var command = new NpgsqlCommand("""
            SELECT user_id, display_name, biography, country_code, time_zone,
                   languages, teaching_modes, experience_years, public_profile,
                   status, created_at, updated_at
            FROM educator_profiles
            WHERE status = 'submitted'
            ORDER BY updated_at, user_id
            LIMIT 200;
            """, connection))
        await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
        {
            while (await reader.ReadAsync(cancellationToken))
            {
                var userId = reader.GetGuid(0);
                userIds.Add(userId);
                profiles.Add(new EducatorProfileRecord(
                    userId,
                    reader.GetString(1),
                    reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetString(3),
                    reader.IsDBNull(4) ? null : reader.GetString(4),
                    reader.GetFieldValue<string[]>(5),
                    reader.GetFieldValue<string[]>(6),
                    reader.IsDBNull(7) ? null : reader.GetInt16(7),
                    reader.GetBoolean(8),
                    reader.GetString(9),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(11), DateTimeKind.Utc)),
                    Array.Empty<string>()));
            }
        }

        if (userIds.Count == 0) return profiles;

        var categoriesByUser = new Dictionary<Guid, List<string>>();
        await using (var categoriesCommand = new NpgsqlCommand("""
            SELECT user_id, category_code
            FROM educator_profile_categories
            WHERE user_id = ANY(@user_ids)
            ORDER BY user_id, category_code;
            """, connection))
        {
            categoriesCommand.Parameters.AddWithValue(
                "user_ids", NpgsqlDbType.Array | NpgsqlDbType.Uuid, userIds.ToArray());
            await using var categoriesReader = await categoriesCommand.ExecuteReaderAsync(cancellationToken);
            while (await categoriesReader.ReadAsync(cancellationToken))
            {
                var userId = categoriesReader.GetGuid(0);
                if (!categoriesByUser.TryGetValue(userId, out var categories))
                {
                    categories = new List<string>();
                    categoriesByUser.Add(userId, categories);
                }
                categories.Add(categoriesReader.GetString(1));
            }
        }

        return profiles.Select(profile => profile with
        {
            Categories = categoriesByUser.TryGetValue(profile.UserId, out var categories)
                ? categories
                : Array.Empty<string>()
        }).ToArray();
    }

    public async Task<string?> ReviewProfileAsync(
        Guid reviewerUserId, Guid educatorUserId, string status,
        CancellationToken cancellationToken)
    {
        if (reviewerUserId == Guid.Empty) return "invalid_reviewer";
        if (educatorUserId == Guid.Empty) return "invalid_educator";
        if (status is not ("published" or "suspended")) return "invalid_review_status";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            await using (var command = new NpgsqlCommand("""
                UPDATE educator_profiles
                SET status = @status, updated_at = now()
                WHERE user_id = @educator_user_id AND status = 'submitted';
                """, connection, transaction))
            {
                command.Parameters.AddWithValue("status", status);
                command.Parameters.AddWithValue("educator_user_id", educatorUserId);
                if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
                    return "submitted_educator_profile_not_found";
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, NULL, 'educator.profile_reviewed',
                     'educator_profile', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", reviewerUserId);
                audit.Parameters.AddWithValue("resource_id", educatorUserId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["status"] = status }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Educator profile review transaction failed for {EducatorUserId}", educatorUserId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator profile review timed out for {EducatorUserId}", educatorUserId);
            return "database_unavailable";
        }
    }

    public async Task<(EducatorCredentialRecord? Credential, string? Error)> AddCredentialAsync(
        Guid userId,
        string credentialType,
        string title,
        string issuingOrganization,
        string? issuingCountry,
        DateOnly? issuedOn,
        DateOnly? expiresOn,
        string? evidenceStorageKey,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (credentialType is not ("degree" or "teaching_certificate" or "professional_license" or "experience" or "other"))
            return (null, "invalid_credential_type");
        if (string.IsNullOrWhiteSpace(title) || title.Length > 300)
            return (null, "invalid_title");
        if (string.IsNullOrWhiteSpace(issuingOrganization) || issuingOrganization.Length > 300)
            return (null, "invalid_issuing_organization");
        if (expiresOn.HasValue && issuedOn.HasValue && expiresOn < issuedOn)
            return (null, "invalid_date_range");

        var id = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Ensure profile exists
        await using (var check = new NpgsqlCommand(
            "SELECT 1 FROM educator_profiles WHERE user_id = @user_id;", connection, transaction))
        {
            check.Parameters.AddWithValue("user_id", userId);
            if (await check.ExecuteScalarAsync(cancellationToken) is null)
                return (null, "educator_profile_required");
        }

        await using var command = new NpgsqlCommand("""
            INSERT INTO educator_credentials (
                id, user_id, credential_type, title, issuing_organization, issuing_country,
                issued_on, expires_on, verification_status, evidence_storage_key, created_at, updated_at)
            VALUES (
                @id, @user_id, @credential_type, @title, @issuing_organization, @issuing_country,
                @issued_on, @expires_on, 'unsubmitted', @evidence, now(), now())
            RETURNING created_at, updated_at;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("credential_type", credentialType);
        command.Parameters.AddWithValue("title", title.Trim());
        command.Parameters.AddWithValue("issuing_organization", issuingOrganization.Trim());
        command.Parameters.AddWithValue("issuing_country", (object?)issuingCountry?.ToUpperInvariant() ?? DBNull.Value);
        command.Parameters.AddWithValue("issued_on", (object?)issuedOn ?? DBNull.Value);
        command.Parameters.AddWithValue("expires_on", (object?)expiresOn ?? DBNull.Value);
        command.Parameters.AddWithValue("evidence", (object?)evidenceStorageKey ?? DBNull.Value);

        DateTime createdAt;
        DateTime updatedAt;
        await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
        {
            if (!await reader.ReadAsync(cancellationToken))
                return (null, "insert_failed");
            createdAt = reader.GetDateTime(0);
            updatedAt = reader.GetDateTime(1);
        }
        await RecordAuditAsync(connection, transaction, userId,
            "educator.credential_added", "educator_credential", id.ToString(),
            new JsonObject { ["type"] = credentialType }, cancellationToken);
        await transaction.CommitAsync(cancellationToken);

        return (new EducatorCredentialRecord(
            id, userId, credentialType, title.Trim(), issuingOrganization.Trim(),
            issuingCountry?.ToUpperInvariant(), issuedOn, expiresOn, "unsubmitted",
            evidenceStorageKey, null, null, null,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))), null);
    }

    public async Task<IReadOnlyList<EducatorCredentialRecord>> ListCredentialsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<EducatorCredentialRecord>();

        var list = new List<EducatorCredentialRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, credential_type, title, issuing_organization, issuing_country,
                   issued_on, expires_on, verification_status, evidence_storage_key,
                   reviewer_user_id, reviewed_at, reviewer_note, created_at, updated_at
            FROM educator_credentials
            WHERE user_id = @user_id
            ORDER BY created_at DESC;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            list.Add(new EducatorCredentialRecord(
                reader.GetGuid(0),
                userId,
                reader.GetString(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.IsDBNull(4) ? null : reader.GetString(4),
                reader.IsDBNull(5) ? null : DateOnly.FromDateTime(reader.GetDateTime(5)),
                reader.IsDBNull(6) ? null : DateOnly.FromDateTime(reader.GetDateTime(6)),
                reader.GetString(7),
                reader.IsDBNull(8) ? null : reader.GetString(8),
                reader.IsDBNull(9) ? null : reader.GetGuid(9),
                reader.IsDBNull(10) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc)),
                reader.IsDBNull(11) ? null : reader.GetString(11),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))));
        }

        return list;
    }

    public async Task<(EducatorAffiliationRecord? Affiliation, string? Error)> RequestAffiliationAsync(
        Guid userId,
        string academyId,
        string role,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return (null, "invalid_user");
        if (_dataSource is null) return (null, "database_unavailable");
        if (role is not ("teacher" or "trainer" or "lecturer" or "teaching_assistant" or "academic_reviewer" or "department_head"))
            return (null, "invalid_affiliation_role");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, "invalid_academy_id");

        var id = Guid.NewGuid();
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

            await using (var check = new NpgsqlCommand(
                "SELECT 1 FROM educator_profiles WHERE user_id = @user_id;", connection, transaction))
            {
                check.Parameters.AddWithValue("user_id", userId);
                if (await check.ExecuteScalarAsync(cancellationToken) is null)
                    return (null, "educator_profile_required");
            }

            await using (var academyCheck = new NpgsqlCommand(
                "SELECT 1 FROM academies WHERE id = @id AND status = 'active';", connection, transaction))
            {
                academyCheck.Parameters.AddWithValue("id", academyId);
                if (await academyCheck.ExecuteScalarAsync(cancellationToken) is null)
                    return (null, "academy_not_found");
            }

            DateTime created;
            await using (var command = new NpgsqlCommand("""
                INSERT INTO educator_affiliations (
                    id, user_id, academy_id, role, status, created_at)
                VALUES (@id, @user_id, @academy_id, @role, 'pending', now())
                RETURNING created_at;
                """, connection, transaction))
            {
                command.Parameters.AddWithValue("id", id);
                command.Parameters.AddWithValue("user_id", userId);
                command.Parameters.AddWithValue("academy_id", academyId);
                command.Parameters.AddWithValue("role", role);
                created = (DateTime)(await command.ExecuteScalarAsync(cancellationToken) ?? DateTime.UtcNow);
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy_id, 'educator.affiliation_requested',
                     'educator_affiliation', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", userId);
                audit.Parameters.AddWithValue("academy_id", academyId);
                audit.Parameters.AddWithValue("resource_id", id.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["role"] = role, ["academyId"] = academyId }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return (new EducatorAffiliationRecord(
                id, userId, academyId, role, "pending", null, null, null, null,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "affiliation_already_exists");
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Educator affiliation request failed for {UserId} and {AcademyId}", userId, academyId);
            return (null, "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator affiliation request timed out for {UserId} and {AcademyId}", userId, academyId);
            return (null, "database_unavailable");
        }
    }

    public async Task<(IReadOnlyList<EducatorAffiliationReviewQueueItem> Items, string? Error)> ListPendingAffiliationsAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null)
            return (Array.Empty<EducatorAffiliationReviewQueueItem>(), "database_unavailable");

        try
        {
            var list = new List<EducatorAffiliationReviewQueueItem>();
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT ea.id, ea.user_id,
                       COALESCE(NULLIF(ep.display_name, ''), 'مدرّس بدون اسم'),
                       ea.academy_id,
                       COALESCE(a.display_name->>'ar', a.display_name->>'en', a.id),
                       ea.role, ea.created_at
                FROM educator_affiliations ea
                INNER JOIN educator_profiles ep ON ep.user_id = ea.user_id
                INNER JOIN academies a ON a.id = ea.academy_id
                WHERE ea.status = 'pending'
                ORDER BY ea.created_at ASC, ea.id ASC
                LIMIT 500;
                """, connection);
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                list.Add(new EducatorAffiliationReviewQueueItem(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                    reader.GetString(3), reader.GetString(4), reader.GetString(5),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc))));
            }
            return (list, null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Pending educator affiliation queue could not be loaded");
            return (Array.Empty<EducatorAffiliationReviewQueueItem>(), "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Pending educator affiliation queue timed out");
            return (Array.Empty<EducatorAffiliationReviewQueueItem>(), "database_unavailable");
        }
    }

    public async Task<string?> ReviewAffiliationAsync(
        Guid reviewerUserId, Guid affiliationId, string requestedStatus,
        CancellationToken cancellationToken)
    {
        if (reviewerUserId == Guid.Empty) return "invalid_reviewer";
        if (affiliationId == Guid.Empty) return "invalid_affiliation";
        if (requestedStatus is not ("active" or "rejected")) return "invalid_affiliation_review_status";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            string academyId;
            Guid educatorUserId;
            string role;
            await using (var update = new NpgsqlCommand("""
                UPDATE educator_affiliations
                SET status = @status, approved_by = @reviewer_user_id, approved_at = now()
                WHERE id = @id AND status = 'pending'
                RETURNING academy_id, user_id, role;
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("status", requestedStatus);
                update.Parameters.AddWithValue("reviewer_user_id", reviewerUserId);
                update.Parameters.AddWithValue("id", affiliationId);
                await using var reader = await update.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return "pending_affiliation_not_found";
                academyId = reader.GetString(0);
                educatorUserId = reader.GetGuid(1);
                role = reader.GetString(2);
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy_id, 'educator.affiliation_reviewed',
                     'educator_affiliation', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", reviewerUserId);
                audit.Parameters.AddWithValue("academy_id", academyId);
                audit.Parameters.AddWithValue("resource_id", affiliationId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject
                    {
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
            _logger.LogError(exception, "Educator affiliation review failed for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator affiliation review timed out for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
    }

    public async Task<(IReadOnlyList<EducatorAffiliationRecord> Items, string? Error)> ListAffiliationsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty)
            return (Array.Empty<EducatorAffiliationRecord>(), "invalid_user");
        if (_dataSource is null)
            return (Array.Empty<EducatorAffiliationRecord>(), "database_unavailable");

        try
        {
            var list = new List<EducatorAffiliationRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT id, academy_id, role, status, approved_by, approved_at, starts_at, ends_at, created_at
                FROM educator_affiliations
                WHERE user_id = @user_id
                ORDER BY created_at DESC;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);

            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                list.Add(new EducatorAffiliationRecord(
                    reader.GetGuid(0),
                    userId,
                    reader.GetString(1),
                    reader.GetString(2),
                    reader.GetString(3),
                    reader.IsDBNull(4) ? null : reader.GetGuid(4),
                    reader.IsDBNull(5) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
                    reader.IsDBNull(6) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                    reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
            }

            return (list, null);
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Educator affiliation list failed for {UserId}", userId);
            return (Array.Empty<EducatorAffiliationRecord>(), "database_unavailable");
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator affiliation list timed out for {UserId}", userId);
            return (Array.Empty<EducatorAffiliationRecord>(), "database_unavailable");
        }
    }

    public async Task<string?> WithdrawAffiliationAsync(
        Guid userId, Guid affiliationId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty) return "invalid_user";
        if (affiliationId == Guid.Empty) return "invalid_affiliation";
        if (_dataSource is null) return "database_unavailable";

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
            string academyId;
            string role;
            await using (var update = new NpgsqlCommand("""
                UPDATE educator_affiliations
                SET status = 'withdrawn'
                WHERE id = @id AND user_id = @user_id AND status = 'pending'
                RETURNING academy_id, role;
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("id", affiliationId);
                update.Parameters.AddWithValue("user_id", userId);
                await using var reader = await update.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                    return "pending_affiliation_not_found";
                academyId = reader.GetString(0);
                role = reader.GetString(1);
            }

            await using (var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy_id, 'educator.affiliation_withdrawn',
                     'educator_affiliation', @resource_id, @metadata);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("actor", userId);
                audit.Parameters.AddWithValue("academy_id", academyId);
                audit.Parameters.AddWithValue("resource_id", affiliationId.ToString());
                audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                    new JsonObject { ["role"] = role }.ToJsonString();
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch (NpgsqlException exception)
        {
            _logger.LogError(exception, "Educator affiliation withdrawal failed for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
        catch (TimeoutException exception)
        {
            _logger.LogError(exception, "Educator affiliation withdrawal timed out for {AffiliationId}", affiliationId);
            return "database_unavailable";
        }
    }

    public async Task<IReadOnlyList<object>> ListActiveCategoriesAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();

        var list = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT code, display_name, sort_order
            FROM educator_categories
            WHERE is_active = true
            ORDER BY sort_order, code;
            """, connection);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var displayName = reader.GetFieldValue<string>(1); // jsonb as text for simplicity
            list.Add(new
            {
                code = reader.GetString(0),
                displayName = JsonNode.Parse(displayName),
                sortOrder = reader.GetInt32(2)
            });
        }

        return list;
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
