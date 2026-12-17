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
    IReadOnlyList<string> Categories,
    string? ReviewNotes = null,
    DateTimeOffset? ReviewedAt = null);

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

public sealed record AdminEducatorReviewRecord(
    Guid UserId,
    string Email,
    string DisplayName,
    string Biography,
    string? CountryCode,
    short? ExperienceYears,
    string[] Languages,
    string[] TeachingModes,
    IReadOnlyList<string> Categories,
    DateTimeOffset SubmittedAt,
    string? ReviewNotes = null);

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
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(displayName) || displayName.Length > 200)
            return (null, "invalid_display_name");
        if (biography.Length > 4000) return (null, "biography_too_long");
        if (!EducatorProfileInputPolicy.IsValidCountryCode(countryCode))
            return (null, "invalid_country_code");
        if (timeZone?.Length > 100) return (null, "invalid_time_zone");
        if (!EducatorProfileInputPolicy.IsValidSelectionList(languages, 20, 16))
            return (null, "invalid_languages");
        if (!EducatorProfileInputPolicy.IsValidSelectionList(teachingModes, 10, 32))
            return (null, "invalid_teaching_modes");
        if (!EducatorProfileInputPolicy.IsValidSelectionList(categoryCodes, 25, 64))
            return (null, "invalid_categories");
        if (experienceYears is < 0 or > 80) return (null, "invalid_experience_years");

        var normalizedCountryCode = string.IsNullOrWhiteSpace(countryCode)
            ? null
            : countryCode.Trim().ToUpperInvariant();
        var normalizedTimeZone = string.IsNullOrWhiteSpace(timeZone) ? null : timeZone.Trim();
        var safeLanguages = languages.Where(l => !string.IsNullOrWhiteSpace(l))
            .Select(l => l.Trim().ToLowerInvariant()).Distinct(StringComparer.Ordinal).ToArray();
        var safeModes = teachingModes.Where(m => !string.IsNullOrWhiteSpace(m))
            .Select(m => m.Trim().ToLowerInvariant()).Distinct(StringComparer.Ordinal).ToArray();
        var safeCategories = categoryCodes.Where(c => !string.IsNullOrWhiteSpace(c))
            .Select(c => c.Trim().ToLowerInvariant()).Distinct(StringComparer.Ordinal).ToArray();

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
                    -- Any edit invalidates the previous review submission.
                    status = 'draft',
                    review_notes = NULL,
                    reviewed_by = NULL,
                    reviewed_at = NULL,
                    updated_at = now()
                RETURNING status, created_at, updated_at;
                """, connection, transaction))
            {
                upsert.Parameters.AddWithValue("user_id", userId);
                upsert.Parameters.AddWithValue("display_name", displayName.Trim());
                upsert.Parameters.AddWithValue("biography", biography ?? "");
                upsert.Parameters.AddWithValue("country_code", (object?)normalizedCountryCode ?? DBNull.Value);
                upsert.Parameters.AddWithValue("time_zone", (object?)normalizedTimeZone ?? DBNull.Value);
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

                await transaction.CommitAsync(cancellationToken);

                return (new EducatorProfileRecord(
                    userId,
                    displayName.Trim(),
                    biography ?? "",
                    normalizedCountryCode,
                    normalizedTimeZone,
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
                   experience_years, public_profile, status, created_at, updated_at,
                   review_notes, reviewed_at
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
        var reviewNotes = reader.IsDBNull(11) ? null : reader.GetString(11);
        var reviewedAt = reader.IsDBNull(12)
            ? (DateTimeOffset?)null
            : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc));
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
            categories, reviewNotes, reviewedAt);
    }

    public async Task<IReadOnlyList<AdminEducatorReviewRecord>> ListPendingProfilesAsync(
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<AdminEducatorReviewRecord>();
        var profiles = new List<AdminEducatorReviewRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.user_id, u.email, p.display_name, p.biography, p.country_code,
                   p.experience_years, p.languages, p.teaching_modes,
                   COALESCE(array_agg(DISTINCT pc.category_code)
                       FILTER (WHERE pc.category_code IS NOT NULL), ARRAY[]::text[]),
                   p.updated_at, p.review_notes
            FROM educator_profiles p
            JOIN academy_users u ON u.id = p.user_id
            LEFT JOIN educator_profile_categories pc ON pc.user_id = p.user_id
            WHERE p.status = 'submitted'
            GROUP BY p.user_id, u.email, p.display_name, p.biography, p.country_code,
                     p.experience_years, p.languages, p.teaching_modes, p.updated_at, p.review_notes
            ORDER BY p.updated_at ASC
            LIMIT 500;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            profiles.Add(new AdminEducatorReviewRecord(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
                reader.IsDBNull(4) ? null : reader.GetString(4),
                reader.IsDBNull(5) ? null : reader.GetInt16(5),
                reader.GetFieldValue<string[]>(6), reader.GetFieldValue<string[]>(7),
                reader.GetFieldValue<string[]>(8),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
                reader.IsDBNull(10) ? null : reader.GetString(10)));
        }
        return profiles;
    }

    public async Task<string?> ReviewProfileAsync(
        Guid educatorUserId, Guid reviewerUserId, string decision, string? notes,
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
            UPDATE educator_profiles
            SET status = @status, review_notes = @notes, reviewed_by = @reviewer,
                reviewed_at = now(), updated_at = now()
            WHERE user_id = @user_id AND status = 'submitted' AND user_id <> @reviewer
            RETURNING user_id;
            """, connection);
        command.Parameters.AddWithValue("user_id", educatorUserId);
        command.Parameters.AddWithValue("reviewer", reviewerUserId);
        command.Parameters.AddWithValue("status", decision == "approve" ? "published" : "rejected");
        command.Parameters.AddWithValue("notes", (object?)normalizedNotes ?? DBNull.Value);
        if (await command.ExecuteScalarAsync(cancellationToken) is not null) return null;

        await using var exists = new NpgsqlCommand(
            "SELECT status FROM educator_profiles WHERE user_id = @user_id;", connection);
        exists.Parameters.AddWithValue("user_id", educatorUserId);
        var status = await exists.ExecuteScalarAsync(cancellationToken) as string;
        if (status is null) return "profile_not_found";
        if (educatorUserId == reviewerUserId) return "educator_cannot_review_own_profile";
        return "profile_not_awaiting_review";
    }

    public async Task<(string? Error)> SubmitForReviewAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE educator_profiles AS profile
            SET status = 'submitted', updated_at = now()
            WHERE profile.user_id = @user_id
              AND profile.status IN ('draft', 'submitted')
              AND length(btrim(profile.display_name)) > 0
              AND cardinality(profile.languages) > 0
              AND cardinality(profile.teaching_modes) > 0
              AND EXISTS (
                  SELECT 1
                  FROM educator_profile_categories AS profile_category
                  JOIN educator_categories AS category
                    ON category.code = profile_category.category_code
                  WHERE profile_category.user_id = profile.user_id
                    AND category.is_active = true
              )
            RETURNING status;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is not null) return null;

        // Distinguish an incomplete draft from a missing profile or a terminal state.
        await using var check = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM educator_profiles
                WHERE user_id = @user_id AND status IN ('draft', 'submitted')
            );
            """, connection);
        check.Parameters.AddWithValue("user_id", userId);
        var hasSubmittableProfile = await check.ExecuteScalarAsync(cancellationToken);
        return hasSubmittableProfile is true
            ? "profile_incomplete"
            : "profile_not_found_or_invalid_state";
    }


    public async Task<bool> RegisterCredentialEvidenceAsync(
        Guid assetId, Guid userId, string storageKey, long sizeBytes, string sha256,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO educator_evidence_assets
                (id, uploaded_by, storage_key, content_type, size_bytes, sha256, status, created_at)
            SELECT @id, @user, @key, 'application/pdf', @size, @sha, 'ready', now()
            WHERE EXISTS (SELECT 1 FROM educator_profiles WHERE user_id = @user)
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", assetId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("key", storageKey);
        command.Parameters.AddWithValue("size", sizeBytes);
        command.Parameters.AddWithValue("sha", sha256);
        return await command.ExecuteScalarAsync(cancellationToken) is Guid;
    }

    public async Task<string?> GetCredentialEvidenceStorageKeyAsync(
        Guid credentialId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT e.storage_key
            FROM educator_credentials c
            JOIN educator_evidence_assets e
              ON e.storage_key = c.evidence_storage_key
             AND e.uploaded_by = c.user_id
             AND e.status = 'ready'
            WHERE c.id = @credential_id;
            """, connection);
        command.Parameters.AddWithValue("credential_id", credentialId);
        return await command.ExecuteScalarAsync(cancellationToken) as string;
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
        if (!EducatorProfileInputPolicy.IsValidCountryCode(issuingCountry))
            return (null, "invalid_issuing_country");
        if (expiresOn.HasValue && issuedOn.HasValue && expiresOn < issuedOn)
            return (null, "invalid_date_range");
        if (!string.IsNullOrWhiteSpace(evidenceStorageKey))
        {
            if (evidenceStorageKey.Length > 512
                || !System.Text.RegularExpressions.Regex.IsMatch(
                    evidenceStorageKey,
                    "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}/[a-fA-F0-9]{32}\\.pdf$"))
                return (null, "invalid_evidence_storage_key");
        }
        else
        {
            evidenceStorageKey = null;
        }

        var id = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);

        // A credential may only reference a ready PDF uploaded by this same educator.
        // Never trust a client-supplied storage key as proof of ownership.
        if (evidenceStorageKey is not null)
        {
            await using var evidenceCheck = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM educator_evidence_assets
                    WHERE storage_key = @storage_key
                      AND uploaded_by = @user_id
                      AND content_type = 'application/pdf'
                      AND status = 'ready'
                );
                """, connection);
            evidenceCheck.Parameters.AddWithValue("storage_key", evidenceStorageKey);
            evidenceCheck.Parameters.AddWithValue("user_id", userId);
            if (await evidenceCheck.ExecuteScalarAsync(cancellationToken) is not true)
                return (null, "evidence_not_owned_or_not_ready");
        }

        // Ensure profile exists
        await using (var check = new NpgsqlCommand(
            "SELECT 1 FROM educator_profiles WHERE user_id = @user_id;", connection))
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
            """, connection);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("credential_type", credentialType);
        command.Parameters.AddWithValue("title", title.Trim());
        command.Parameters.AddWithValue("issuing_organization", issuingOrganization.Trim());
        command.Parameters.AddWithValue("issuing_country", (object?)issuingCountry?.Trim().ToUpperInvariant() ?? DBNull.Value);
        command.Parameters.AddWithValue("issued_on", (object?)issuedOn ?? DBNull.Value);
        command.Parameters.AddWithValue("expires_on", (object?)expiresOn ?? DBNull.Value);
        command.Parameters.AddWithValue("evidence", (object?)evidenceStorageKey ?? DBNull.Value);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return (null, "insert_failed");

        var createdAt = reader.GetDateTime(0);
        var updatedAt = reader.GetDateTime(1);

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
        if (_dataSource is null) return (null, "database_unavailable");
        if (role is not ("teacher" or "trainer" or "lecturer" or "teaching_assistant" or "academic_reviewer" or "department_head"))
            return (null, "invalid_affiliation_role");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, "invalid_academy_id");

        var id = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);

        // Profile required
        await using (var check = new NpgsqlCommand(
            "SELECT 1 FROM educator_profiles WHERE user_id = @user_id;", connection))
        {
            check.Parameters.AddWithValue("user_id", userId);
            if (await check.ExecuteScalarAsync(cancellationToken) is null)
                return (null, "educator_profile_required");
        }

        // Academy must exist and be active
        await using (var academyCheck = new NpgsqlCommand(
            "SELECT 1 FROM academies WHERE id = @id AND status = 'active';", connection))
        {
            academyCheck.Parameters.AddWithValue("id", academyId);
            if (await academyCheck.ExecuteScalarAsync(cancellationToken) is null)
                return (null, "academy_not_found");
        }

        try
        {
            await using var command = new NpgsqlCommand("""
                INSERT INTO educator_affiliations (
                    id, user_id, academy_id, role, status, created_at)
                VALUES (@id, @user_id, @academy_id, @role, 'pending', now())
                ON CONFLICT (user_id, academy_id, role) DO UPDATE
                SET status = 'pending',
                    approved_by = NULL,
                    approved_at = NULL,
                    starts_at = NULL,
                    ends_at = NULL,
                    created_at = now()
                WHERE educator_affiliations.status = ANY(@resubmittable_statuses)
                RETURNING created_at;
                """, connection);
            command.Parameters.AddWithValue("id", id);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("academy_id", academyId);
            command.Parameters.AddWithValue("role", role);
            command.Parameters.AddWithValue(
                "resubmittable_statuses", EducatorAffiliationResubmissionPolicy.ResubmittableStatuses);

            var createdValue = await command.ExecuteScalarAsync(cancellationToken);
            if (createdValue is not DateTime created)
                return (null, "affiliation_already_exists");
            return (new EducatorAffiliationRecord(
                id, userId, academyId, role, "pending",
                null, null, null, null,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "affiliation_already_exists");
        }
    }

    public async Task<IReadOnlyList<EducatorAffiliationRecord>> ListAffiliationsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<EducatorAffiliationRecord>();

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

        return list;
    }


    public async Task<IReadOnlyList<EducatorCredentialRecord>> ListPendingCredentialsAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<EducatorCredentialRecord>();
        var list = new List<EducatorCredentialRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, user_id, credential_type, title, issuing_organization, issuing_country,
                   issued_on, expires_on, verification_status, evidence_storage_key,
                   reviewer_user_id, reviewed_at, reviewer_note, created_at, updated_at
            FROM educator_credentials
            WHERE verification_status = 'pending_review'
            ORDER BY created_at ASC
            LIMIT 500;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            list.Add(new EducatorCredentialRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
                reader.GetString(4), reader.IsDBNull(5) ? null : reader.GetString(5),
                reader.IsDBNull(6) ? null : DateOnly.FromDateTime(reader.GetDateTime(6)),
                reader.IsDBNull(7) ? null : DateOnly.FromDateTime(reader.GetDateTime(7)),
                reader.GetString(8), reader.IsDBNull(9) ? null : reader.GetString(9),
                reader.IsDBNull(10) ? null : reader.GetGuid(10),
                reader.IsDBNull(11) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(11), DateTimeKind.Utc)),
                reader.IsDBNull(12) ? null : reader.GetString(12),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(14), DateTimeKind.Utc))));
        return list;
    }

    public async Task<string?> SubmitCredentialForReviewAsync(Guid userId, Guid credentialId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE educator_credentials
            SET verification_status = 'pending_review', reviewer_user_id = NULL,
                reviewed_at = NULL, reviewer_note = NULL, updated_at = now()
            WHERE id = @id AND user_id = @user_id
              AND verification_status IN ('unsubmitted','rejected')
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", credentialId);
        command.Parameters.AddWithValue("user_id", userId);
        if (await command.ExecuteScalarAsync(cancellationToken) is not null) return null;
        await using var check = new NpgsqlCommand(
            "SELECT verification_status FROM educator_credentials WHERE id = @id AND user_id = @user_id;", connection);
        check.Parameters.AddWithValue("id", credentialId);
        check.Parameters.AddWithValue("user_id", userId);
        var status = await check.ExecuteScalarAsync(cancellationToken) as string;
        return status is null ? "credential_not_found" : "credential_not_submittable";
    }

    public async Task<string?> ReviewCredentialAsync(Guid credentialId, Guid reviewerId, string decision, string? notes, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (decision is not ("verify" or "reject")) return "invalid_review_decision";
        var normalized = notes?.Trim();
        if (decision == "reject" && string.IsNullOrWhiteSpace(normalized)) return "review_rejection_reason_required";
        if (normalized?.Length > 2000) return "review_notes_too_long";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE educator_credentials
            SET verification_status = @status, reviewer_user_id = @reviewer,
                reviewed_at = now(), reviewer_note = @notes, updated_at = now()
            WHERE id = @id AND verification_status = 'pending_review' AND user_id <> @reviewer
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", credentialId);
        command.Parameters.AddWithValue("reviewer", reviewerId);
        command.Parameters.AddWithValue("status", decision == "verify" ? "verified" : "rejected");
        command.Parameters.AddWithValue("notes", (object?)normalized ?? DBNull.Value);
        if (await command.ExecuteScalarAsync(cancellationToken) is not null) return null;
        await using var check = new NpgsqlCommand("SELECT user_id FROM educator_credentials WHERE id = @id;", connection);
        check.Parameters.AddWithValue("id", credentialId);
        var owner = await check.ExecuteScalarAsync(cancellationToken);
        if (owner is null) return "credential_not_found";
        return owner is Guid ownerId && ownerId == reviewerId
            ? "educator_cannot_review_own_credential" : "credential_not_awaiting_review";
    }


    public async Task<bool> HasActiveTeachingAffiliationAsync(Guid userId, string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(academyId)) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM educator_profiles p
                JOIN educator_affiliations a ON a.user_id = p.user_id
                WHERE p.user_id = @user_id
                  AND p.status = 'published'
                  AND a.academy_id = @academy_id
                  AND a.status = 'active'
                  AND a.role IN ('teacher','trainer','lecturer','department_head')
                  AND (a.starts_at IS NULL OR a.starts_at <= now())
                  AND (a.ends_at IS NULL OR a.ends_at > now())
            );
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("academy_id", academyId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<EducatorAffiliationRecord>> ListPendingAffiliationsAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<EducatorAffiliationRecord>();
        var list = new List<EducatorAffiliationRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, user_id, academy_id, role, status, approved_by, approved_at, starts_at, ends_at, created_at
            FROM educator_affiliations WHERE status = 'pending'
            ORDER BY created_at ASC LIMIT 500;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            list.Add(new EducatorAffiliationRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3), reader.GetString(4),
                reader.IsDBNull(5) ? null : reader.GetGuid(5),
                reader.IsDBNull(6) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
                reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc))));
        return list;
    }

    public async Task<string?> ReviewAffiliationAsync(Guid affiliationId, Guid reviewerId, string decision, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (decision is not ("approve" or "reject")) return "invalid_review_decision";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE educator_affiliations
            SET status = @status, approved_by = @reviewer, approved_at = now(),
                starts_at = CASE WHEN @status = 'active' THEN now() ELSE starts_at END,
                ends_at = NULL
            WHERE id = @id AND status = 'pending' AND user_id <> @reviewer
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", affiliationId);
        command.Parameters.AddWithValue("reviewer", reviewerId);
        command.Parameters.AddWithValue("status", decision == "approve" ? "active" : "rejected");
        if (await command.ExecuteScalarAsync(cancellationToken) is not null) return null;
        await using var check = new NpgsqlCommand("SELECT user_id FROM educator_affiliations WHERE id = @id;", connection);
        check.Parameters.AddWithValue("id", affiliationId);
        var owner = await check.ExecuteScalarAsync(cancellationToken);
        if (owner is null) return "affiliation_not_found";
        return owner is Guid ownerId && ownerId == reviewerId
            ? "educator_cannot_review_own_affiliation" : "affiliation_not_pending";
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
}
