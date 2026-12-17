using Microsoft.AspNetCore.Identity;
using Npgsql;
using NpgsqlTypes;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public sealed record AcademyUser(
    Guid Id,
    string Email,
    string Role,
    bool EmailConfirmed,
    DateTimeOffset CreatedAt,
    string DisplayName = "");

public sealed record CourseLearnerProgressRecord(
    Guid EnrollmentId,
    Guid UserId,
    string Email,
    string EnrollmentStatus,
    DateTimeOffset EnrolledAt,
    long TrackedLessons,
    long CompletedLessons,
    decimal AverageProgressPercent,
    DateTimeOffset? LastActivityAt,
    long AssessmentAttempts,
    decimal? AverageAssessmentScore,
    bool HasIssuedCertificate);

public sealed class IdentityStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;
    private readonly PasswordHasher<AcademyUser> _passwordHasher = new();
    private readonly AcademyUser _timingCheckUser =
        new(Guid.Empty, "timing-check@invalid.local", "student", false, DateTimeOffset.UnixEpoch);
    private readonly string _timingCheckPasswordHash;
    private readonly ILogger<IdentityStore> _logger;

    public IdentityStore(IConfiguration configuration, ILogger<IdentityStore> logger)
    {
        _logger = logger;
        // Use the same password-hash verification work for unknown email addresses.
        _timingCheckPasswordHash = _passwordHasher.HashPassword(
            _timingCheckUser, "Academiyat timing-only password that is never accepted.");
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task InitializeAsync(
        IConfiguration configuration,
        CancellationToken cancellationToken = default)
    {
        if (_dataSource is null)
        {
            _logger.LogWarning("Database is not configured. Authentication endpoints will return 503.");
            return;
        }

        const string schema = """
            CREATE TABLE IF NOT EXISTS academy_users (
                id uuid PRIMARY KEY,
                email text NOT NULL,
                display_name text NOT NULL DEFAULT '',
                normalized_email text NOT NULL UNIQUE,
                password_hash text NOT NULL,
                global_role text NOT NULL DEFAULT 'student'
                    CHECK (global_role IN ('student','instructor','academy_admin','super_admin')),
                email_confirmed boolean NOT NULL DEFAULT false,
                is_active boolean NOT NULL DEFAULT true,
                failed_login_count integer NOT NULL DEFAULT 0,
                lockout_until timestamptz NULL,
                created_at timestamptz NOT NULL DEFAULT now(),
                last_login_at timestamptz NULL
            );
            ALTER TABLE academy_users ADD COLUMN IF NOT EXISTS display_name text NOT NULL DEFAULT '';
            CREATE TABLE IF NOT EXISTS auth_password_reset_tokens (
                id uuid PRIMARY KEY,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                token_hash char(64) NOT NULL UNIQUE
                    CHECK (token_hash ~ '^[A-F0-9]{64}
            CREATE TABLE IF NOT EXISTS academies (
                id text PRIMARY KEY,
                display_name jsonb NOT NULL,
                stage text NOT NULL DEFAULT 'professional'
                    CHECK (stage IN ('basic','secondary','university','professional')),
                registration_mode text NOT NULL DEFAULT 'approval'
                    CHECK (registration_mode IN ('open','approval','invite_only')),
                status text NOT NULL DEFAULT 'draft'
                    CHECK (status IN ('draft','active','suspended','archived')),
                created_at timestamptz NOT NULL DEFAULT now()
            );
            ALTER TABLE academies ADD COLUMN IF NOT EXISTS stage text NOT NULL DEFAULT 'professional';
            ALTER TABLE academies ADD COLUMN IF NOT EXISTS registration_mode text NOT NULL DEFAULT 'approval';
            CREATE TABLE IF NOT EXISTS academy_memberships (
                academy_id text NOT NULL REFERENCES academies(id) ON DELETE CASCADE,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                role text NOT NULL CHECK (role IN ('student','instructor','academy_admin')),
                status text NOT NULL DEFAULT 'active'
                    CHECK (status IN ('pending','active','suspended','revoked')),
                joined_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (academy_id, user_id)
            );
            CREATE INDEX IF NOT EXISTS ix_academy_memberships_user
                ON academy_memberships(user_id, status);
            CREATE TABLE IF NOT EXISTS academy_course_instructors (
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                assigned_by uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
                assigned_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (academy_id, course_id, user_id),
                FOREIGN KEY (academy_id, user_id)
                    REFERENCES academy_memberships(academy_id, user_id) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS ix_academy_course_instructors_user
                ON academy_course_instructors(user_id, academy_id);
            CREATE TABLE IF NOT EXISTS academy_media_assets (
                id uuid PRIMARY KEY,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                level_id text NULL,
                unit_id text NULL,
                lesson_id text NULL,
                kind text NOT NULL CHECK (kind IN ('video','pdf')),
                original_file_name text NOT NULL,
                content_type text NOT NULL,
                storage_key text NOT NULL UNIQUE,
                size_bytes bigint NOT NULL CHECK (size_bytes > 0),
                sha256 text NOT NULL,
                status text NOT NULL DEFAULT 'ready' CHECK (status IN ('pending','ready','blocked','deleted')),
                uploaded_by uuid NOT NULL REFERENCES academy_users(id),
                created_at timestamptz NOT NULL DEFAULT now()
            );
            ALTER TABLE academy_media_assets ADD COLUMN IF NOT EXISTS unit_id text NULL;
            ALTER TABLE academy_media_assets ALTER COLUMN level_id DROP NOT NULL;
            CREATE INDEX IF NOT EXISTS ix_academy_media_assets_target
                ON academy_media_assets(academy_id, course_id, level_id, lesson_id, status);
            CREATE TABLE IF NOT EXISTS course_enrollments (
                id uuid PRIMARY KEY,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                status text NOT NULL DEFAULT 'active'
                    CHECK (status IN ('pending','active','completed','cancelled','expired')),
                enrolled_at timestamptz NOT NULL DEFAULT now(),
                completed_at timestamptz NULL,
                UNIQUE (academy_id, course_id, user_id),
                FOREIGN KEY (academy_id, user_id)
                    REFERENCES academy_memberships(academy_id, user_id) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS ix_course_enrollments_user
                ON course_enrollments(user_id, status);
            CREATE TABLE IF NOT EXISTS lesson_progress (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL REFERENCES course_enrollments(id) ON DELETE CASCADE,
                level_id text NOT NULL,
                lesson_id text NOT NULL,
                state text NOT NULL DEFAULT 'not_started'
                    CHECK (state IN ('not_started','in_progress','completed')),
                progress_percent numeric(5,2) NOT NULL DEFAULT 0
                    CHECK (progress_percent >= 0 AND progress_percent <= 100),
                last_position_seconds integer NOT NULL DEFAULT 0,
                updated_at timestamptz NOT NULL DEFAULT now(),
                UNIQUE (enrollment_id, level_id, lesson_id)
            );
            CREATE INDEX IF NOT EXISTS ix_lesson_progress_enrollment_updated
                ON lesson_progress(enrollment_id, updated_at DESC);
            CREATE TABLE IF NOT EXISTS course_certificates (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL UNIQUE REFERENCES course_enrollments(id) ON DELETE CASCADE,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                certificate_number text NOT NULL UNIQUE,
                lesson_count integer NOT NULL CHECK (lesson_count > 0),
                status text NOT NULL DEFAULT 'issued' CHECK (status IN ('issued','revoked')),
                issued_at timestamptz NOT NULL DEFAULT now(),
                revoked_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_course_certificates_user
                ON course_certificates(user_id, issued_at DESC);
            CREATE TABLE IF NOT EXISTS assessment_attempts (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL REFERENCES course_enrollments(id) ON DELETE CASCADE,
                assessment_id text NOT NULL,
                assessment_version integer NOT NULL,
                answers jsonb NOT NULL,
                score numeric(7,2) NULL,
                max_score numeric(7,2) NULL,
                passed boolean NULL,
                started_at timestamptz NOT NULL DEFAULT now(),
                submitted_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_assessment_attempts_enrollment
                ON assessment_attempts(enrollment_id, assessment_id, started_at DESC);
            CREATE INDEX IF NOT EXISTS ix_assessment_attempts_enrollment_submitted
                ON assessment_attempts(enrollment_id, submitted_at)
                WHERE submitted_at IS NOT NULL;
            CREATE TABLE IF NOT EXISTS academy_audit_events (
                id uuid PRIMARY KEY,
                actor_user_id uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
                academy_id text NULL,
                action text NOT NULL,
                resource_type text NOT NULL,
                resource_id text NOT NULL,
                metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
                created_at timestamptz NOT NULL DEFAULT now()
            );
            CREATE INDEX IF NOT EXISTS ix_academy_audit_events_scope
                ON academy_audit_events(academy_id, created_at DESC);
            """;

        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        {
            await using (var command = new NpgsqlCommand(schema, connection))
                await command.ExecuteNonQueryAsync(cancellationToken);

            var migrationsDirectory = Path.Combine(AppContext.BaseDirectory, "Migrations");
            await SqlMigrationRunner.ApplyAsync(
                connection, migrationsDirectory, _logger, cancellationToken);
        }

        await EnsureBootstrapAdminAsync(
            configuration["BootstrapAdmin:Email"],
            configuration["BootstrapAdmin:Password"],
            cancellationToken);
    }

    public async Task<(AcademyUser? User, string? Error)> RegisterAsync(
        string email,
        string password,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow);
        var hash = _passwordHasher.HashPassword(user, password);
        const string sql = """
            INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role)
            VALUES (@id, @email, @normalized, @hash, 'student')
            RETURNING created_at;
            """;
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand(sql, connection);
            command.Parameters.AddWithValue("id", user.Id);
            command.Parameters.AddWithValue("email", user.Email);
            command.Parameters.AddWithValue("normalized", normalized);
            command.Parameters.AddWithValue("hash", hash);
            var created = (DateTime)(await command.ExecuteScalarAsync(cancellationToken)
                ?? DateTime.UtcNow);
            return (user with { CreatedAt = new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)) }, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "email_already_registered");
        }
    }

    public async Task<(AcademyUser? User, string? Error)> ValidateCredentialsAsync(
        string email,
        string password,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)
            || string.IsNullOrEmpty(password) || password.Length > 256)
            return (null, "invalid_credentials");
        if (_dataSource is null) return (null, "database_unavailable");
        const string sql = """
            SELECT id, email, password_hash, global_role, email_confirmed, is_active,
                   failed_login_count, lockout_until, created_at, display_name
            FROM academy_users
            WHERE normalized_email = @email
            LIMIT 1
            FOR UPDATE;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        // Serialize authentication attempts for one account. Without a row lock,
        // simultaneous valid/invalid attempts could bypass a newly-triggered lockout.
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            _passwordHasher.VerifyHashedPassword(_timingCheckUser, _timingCheckPasswordHash, password);
            return (null, "invalid_credentials");
        }

        var id = reader.GetGuid(0);
        var storedEmail = reader.GetString(1);
        var hash = reader.GetString(2);
        var role = reader.GetString(3);
        var confirmed = reader.GetBoolean(4);
        var active = reader.GetBoolean(5);
        var lockout = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
        var createdAt = reader.GetDateTime(8);
        var displayName = reader.GetString(9);
        await reader.CloseAsync();

        var user = new AcademyUser(
            id, storedEmail, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)), displayName);
        var verification = _passwordHasher.VerifyHashedPassword(user, hash, password);
        // Do not disclose whether an account is disabled or currently locked.
        if (!active || (lockout.HasValue && lockout.Value > DateTime.UtcNow))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "invalid_credentials");
        }
        if (verification == PasswordVerificationResult.Failed)
        {
            await using var failed = new NpgsqlCommand("""
                UPDATE academy_users
                SET failed_login_count = failed_login_count + 1,
                    lockout_until = CASE
                        WHEN failed_login_count + 1 >= 8 THEN now() + interval '15 minutes'
                        ELSE NULL
                    END
                WHERE id = @id;
                """, connection, transaction);
            failed.Parameters.AddWithValue("id", id);
            await failed.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, "invalid_credentials");
        }

        await using (var success = new NpgsqlCommand("""
            UPDATE academy_users
            SET failed_login_count = 0, lockout_until = NULL, last_login_at = now()
            WHERE id = @id;
            """, connection, transaction))
        {
            success.Parameters.AddWithValue("id", id);
            await success.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);

        return (user, null);
    }

    public async Task<(string? RawToken, string? Email, string? Error)> CreatePasswordResetTokenAsync(
        string email, CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, null);
        if (_dataSource is null) return (null, null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        string storedEmail;
        await using (var find = new NpgsqlCommand("""
            SELECT id, email
            FROM public.academy_users
            WHERE normalized_email = @email AND is_active = true
            FOR UPDATE;
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("email", NormalizeEmail(email));
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return (null, null, null);
            }
            userId = reader.GetGuid(0);
            storedEmail = reader.GetString(1);
        }

        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        var credential = AuthRefreshToken.Create();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.auth_password_reset_tokens
                (id, user_id, token_hash, expires_at)
            VALUES (@id, @user, @hash, @expires);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user", userId);
            insert.Parameters.AddWithValue("hash", credential.Sha256Hash);
            insert.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddMinutes(30));
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (credential.RawToken, storedEmail, null);
    }

    public async Task RevokePasswordResetTokenAsync(
        string rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE token_hash = @hash AND used_at IS NULL;
            """, connection);
        command.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<string?> ResetPasswordAsync(
        string rawToken, string newPassword, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return "invalid_reset_token";
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length < 12 || newPassword.Length > 256)
            return "password_policy";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var find = new NpgsqlCommand("""
            SELECT t.id, u.id, u.email, u.global_role, u.email_confirmed,
                   u.created_at, u.display_name
            FROM public.auth_password_reset_tokens t
            JOIN public.academy_users u ON u.id = t.user_id
            WHERE t.token_hash = @hash
              AND t.used_at IS NULL
              AND t.revoked_at IS NULL
              AND t.expires_at > now()
              AND u.is_active = true
            FOR UPDATE OF t, u;
            """, connection, transaction);
        find.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
        await using var reader = await find.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            return "invalid_reset_token";
        }

        var tokenId = reader.GetGuid(0);
        var userId = reader.GetGuid(1);
        var email = reader.GetString(2);
        var role = reader.GetString(3);
        var confirmed = reader.GetBoolean(4);
        var created = reader.GetDateTime(5);
        var displayName = reader.GetString(6);
        await reader.CloseAsync();

        var user = new AcademyUser(
            userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)), displayName);
        var replacement = _passwordHasher.HashPassword(user, newPassword);

        await using (var update = new NpgsqlCommand("""
            UPDATE public.academy_users
            SET password_hash = @hash, failed_login_count = 0, lockout_until = NULL
            WHERE id = @user AND is_active = true;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("hash", replacement);
            update.Parameters.AddWithValue("user", userId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "account_not_found";
            }
        }

        await using (var consume = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET used_at = now()
            WHERE id = @id AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", tokenId);
            if (await consume.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "invalid_reset_token";
            }
        }

        // Resetting a password revokes every active session for the account.
        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> ChangePasswordAsync(
        Guid userId, string currentPassword, string newPassword, CancellationToken cancellationToken)
    {
        if (string.IsNullOrEmpty(currentPassword)) return "current_password_required";
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length < 12 || newPassword.Length > 256)
            return "password_policy";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT email, password_hash, global_role, email_confirmed, created_at
            FROM academy_users WHERE id = @id AND is_active = true
            FOR UPDATE;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return "account_not_found";
        var email = reader.GetString(0);
        var hash = reader.GetString(1);
        var role = reader.GetString(2);
        var confirmed = reader.GetBoolean(3);
        var created = reader.GetDateTime(4);
        await reader.CloseAsync();

        var user = new AcademyUser(
            userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
        if (_passwordHasher.VerifyHashedPassword(user, hash, currentPassword) == PasswordVerificationResult.Failed)
            return "current_password_incorrect";

        var replacement = _passwordHasher.HashPassword(user, newPassword);
        // Re-check the account state and old hash in the write itself. This prevents
        // a concurrent password change or account deactivation from being overwritten
        // after the password was verified above.
        await using var update = new NpgsqlCommand("""
            UPDATE academy_users
            SET password_hash = @hash, failed_login_count = 0, lockout_until = NULL
            WHERE id = @id AND is_active = true AND password_hash = @current_hash;
            """, connection, transaction);
        update.Parameters.AddWithValue("hash", replacement);
        update.Parameters.AddWithValue("id", userId);
        update.Parameters.AddWithValue("current_hash", hash);
        var updated = await update.ExecuteNonQueryAsync(cancellationToken);
        if (updated != 1)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "current_password_incorrect";
        }

        // A password change invalidates every refresh-token family for this account.
        await using var revoke = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @id AND revoked_at IS NULL;
            """, connection, transaction);
        revoke.Parameters.AddWithValue("id", userId);
        await revoke.ExecuteNonQueryAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<AcademyUser?> FindByIdAsync(Guid id, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, email, global_role, email_confirmed, created_at, display_name
            FROM academy_users
            WHERE id = @id AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var created = reader.GetDateTime(4);
        return new AcademyUser(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetBoolean(3),
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)), reader.GetString(5));
    }

    public async Task<(AcademyUser? User, string? MembershipStatus, string? Error)> RegisterForAcademyAsync(
        string email, string password, string academyId, string displayName, CancellationToken cancellationToken)
    {
        var normalizedDisplayName = displayName?.Trim() ?? string.Empty;
        if (normalizedDisplayName.Length is < 1 or > 100 || normalizedDisplayName.Any(char.IsControl))
            return (null, null, "invalid_display_name");
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, null, "invalid_academy");
        if (_dataSource is null) return (null, null, "database_unavailable");
        var normalized = NormalizeEmail(email);

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            string registrationMode;
            await using (var academy = new NpgsqlCommand("""
                SELECT registration_mode FROM academies
                WHERE id = @id AND status = 'active';
                """, connection, transaction))
            {
                academy.Parameters.AddWithValue("id", academyId);
                var mode = await academy.ExecuteScalarAsync(cancellationToken);
                if (mode is not string value) return (null, null, "academy_not_found");
                registrationMode = value;
            }
            if (registrationMode == "invite_only") return (null, null, "registration_invite_only");
            var membershipStatus = registrationMode == "open" ? "active" : "pending";
            AcademyUser user;
            string? existingPasswordHash = null;

            // One identity is shared across all academies. Re-registration with the
            // same verified credentials adds a membership instead of creating a duplicate account.
            await using (var existing = new NpgsqlCommand("""
                SELECT id, email, password_hash, global_role, email_confirmed, created_at, display_name
                FROM academy_users
                WHERE normalized_email = @normalized AND is_active = true
                FOR UPDATE;
                """, connection, transaction))
            {
                existing.Parameters.AddWithValue("normalized", normalized);
                await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
                if (await reader.ReadAsync(cancellationToken))
                {
                    var created = reader.GetDateTime(5);
                    user = new AcademyUser(
                        reader.GetGuid(0),
                        reader.GetString(1),
                        reader.GetString(3),
                        reader.GetBoolean(4),
                        new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)),
                        reader.GetString(6));
                    existingPasswordHash = reader.GetString(2);
                }
                else
                {
                    user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow, normalizedDisplayName);
                }
            }

            if (existingPasswordHash is not null)
            {
                if (_passwordHasher.VerifyHashedPassword(user, existingPasswordHash, password)
                    == PasswordVerificationResult.Failed)
                    return (null, null, "invalid_credentials");

                // Existing accounts upgraded from the pre-display-name schema receive
                // the submitted name once, but an established name is never overwritten.
                if (string.IsNullOrWhiteSpace(user.DisplayName))
                {
                    await using var updateDisplayName = new NpgsqlCommand("""
                        UPDATE academy_users
                        SET display_name = @display_name
                        WHERE id = @id AND display_name = '';
                        """, connection, transaction);
                    updateDisplayName.Parameters.AddWithValue("display_name", normalizedDisplayName);
                    updateDisplayName.Parameters.AddWithValue("id", user.Id);
                    if (await updateDisplayName.ExecuteNonQueryAsync(cancellationToken) == 1)
                        user = user with { DisplayName = normalizedDisplayName };
                }
            }
            else
            {
                var hash = _passwordHasher.HashPassword(user, password);
                await using var insertUser = new NpgsqlCommand("""
                    INSERT INTO academy_users (id, email, display_name, normalized_email, password_hash, global_role)
                    VALUES (@id, @email, @display_name, @normalized, @hash, 'student');
                    """, connection, transaction);
                insertUser.Parameters.AddWithValue("id", user.Id);
                insertUser.Parameters.AddWithValue("email", user.Email);
                insertUser.Parameters.AddWithValue("display_name", normalizedDisplayName);
                insertUser.Parameters.AddWithValue("normalized", normalized);
                insertUser.Parameters.AddWithValue("hash", hash);
                await insertUser.ExecuteNonQueryAsync(cancellationToken);
            }

            await using (var membership = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                VALUES (@academy, @user, 'student', @status)
                ON CONFLICT (academy_id, user_id) DO NOTHING;
                """, connection, transaction))
            {
                membership.Parameters.AddWithValue("academy", academyId);
                membership.Parameters.AddWithValue("user", user.Id);
                membership.Parameters.AddWithValue("status", membershipStatus);
                var inserted = await membership.ExecuteNonQueryAsync(cancellationToken);
                if (inserted == 0) return (null, null, "membership_already_exists");
            }
            await transaction.CommitAsync(cancellationToken);
            return (user, membershipStatus, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "email_already_registered");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<(AcademyUser? User, string? Error)> CreateUserForAcademyAsync(
        string email, string password, string academyId, string role, string status,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, "invalid_academy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);
        if (role is not ("student" or "instructor" or "academy_admin"))
            return (null, "invalid_membership_role");
        if (status is not ("pending" or "active"))
            return (null, "invalid_membership_status");

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow);
        var passwordHash = _passwordHasher.HashPassword(user, password);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            await using (var academy = new NpgsqlCommand(
                "SELECT EXISTS (SELECT 1 FROM academies WHERE id = @id AND status = 'active');", connection, transaction))
            {
                academy.Parameters.AddWithValue("id", academyId);
                if (!(bool)(await academy.ExecuteScalarAsync(cancellationToken) ?? false))
                    return (null, "academy_not_found");
            }

            await using (var insertUser = new NpgsqlCommand("""
                INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role)
                VALUES (@id, @email, @normalized, @hash, 'student');
                """, connection, transaction))
            {
                insertUser.Parameters.AddWithValue("id", user.Id);
                insertUser.Parameters.AddWithValue("email", user.Email);
                insertUser.Parameters.AddWithValue("normalized", normalized);
                insertUser.Parameters.AddWithValue("hash", passwordHash);
                await insertUser.ExecuteNonQueryAsync(cancellationToken);
            }

            await using (var membership = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                VALUES (@academy, @user, @role, @status);
                """, connection, transaction))
            {
                membership.Parameters.AddWithValue("academy", academyId);
                membership.Parameters.AddWithValue("user", user.Id);
                membership.Parameters.AddWithValue("role", role);
                membership.Parameters.AddWithValue("status", status);
                await membership.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return (user, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "email_already_registered");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<IReadOnlyList<JsonObject>> ListActiveAcademiesAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<JsonObject>();

        var academies = new List<JsonObject>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, display_name::text, stage
            FROM academies
            WHERE status = 'active'
            ORDER BY id;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            JsonNode? displayName;
            try
            {
                displayName = JsonNode.Parse(reader.GetString(1));
            }
            catch (JsonException)
            {
                displayName = new JsonObject();
            }

            academies.Add(new JsonObject
            {
                ["id"] = reader.GetString(0),
                ["displayName"] = displayName?.DeepClone(),
                ["stage"] = reader.GetString(2)
            });
        }

        return academies;
    }

    public async Task<string?> CreateAcademyAsync(
        string academyId, JsonObject displayName, string stage, string registrationMode,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!System.Text.RegularExpressions.Regex.IsMatch(academyId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$"))
            return "invalid_academy_id";
        if (stage is not ("basic" or "secondary" or "university" or "professional"))
            return "invalid_academic_stage";
        if (registrationMode is not ("open" or "approval" or "invite_only"))
            return "invalid_registration_mode";
        if (!displayName.Any(pair => pair.Value is JsonValue value && value.TryGetValue<string>(out var text) && !string.IsNullOrWhiteSpace(text)))
            return "academy_title_required";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academies (id, display_name, stage, registration_mode, status)
            VALUES (@id, @display_name, @stage, @registration_mode, 'active')
            ON CONFLICT (id) DO NOTHING;
            """, connection);
        command.Parameters.AddWithValue("id", academyId);
        command.Parameters.AddWithValue("stage", stage);
        command.Parameters.AddWithValue("registration_mode", registrationMode);
        command.Parameters.Add("display_name", NpgsqlDbType.Jsonb).Value = displayName.ToJsonString();
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "academy_already_exists";
    }

    public async Task<string?> AddMembershipAsync(
        string academyId, string email, string role, string status,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(academyId) || !MembershipEmailPolicy.IsValid(email))
            return "invalid_membership_identity";
        if (role is not ("student" or "instructor" or "academy_admin")) return "invalid_membership_role";
        if (status is not ("pending" or "active" or "suspended")) return "invalid_membership_status";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Serialize membership changes per academy. This prevents two concurrent
        // administrators from both removing what appears to be the last active admin.
        await using (var academyLock = new NpgsqlCommand("""
            SELECT status FROM academies WHERE id = @academy_id FOR UPDATE;
            """, connection, transaction))
        {
            academyLock.Parameters.AddWithValue("academy_id", academyId);
            var academyStatus = await academyLock.ExecuteScalarAsync(cancellationToken) as string;
            if (academyStatus != "active") return "academy_or_user_not_found";
        }

        string? currentRole = null;
        string? currentStatus = null;
        await using (var current = new NpgsqlCommand("""
            SELECT m.role, m.status
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy_id
              AND u.normalized_email = @email
              AND u.is_active = true
            FOR UPDATE OF m;
            """, connection, transaction))
        {
            current.Parameters.AddWithValue("academy_id", academyId);
            current.Parameters.AddWithValue("email", NormalizeEmail(email));
            await using var reader = await current.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                currentRole = reader.GetString(0);
                currentStatus = reader.GetString(1);
            }
        }

        if (currentRole is not null)
        {
            await using var count = new NpgsqlCommand("""
                SELECT count(*)
                FROM academy_memberships m
                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.academy_id = @academy_id
                  AND m.role = 'academy_admin' AND m.status = 'active';
                """, connection, transaction);
            count.Parameters.AddWithValue("academy_id", academyId);
            var activeAdmins = Convert.ToInt32(await count.ExecuteScalarAsync(cancellationToken));
            var policyError = MembershipChangePolicy.Validate(
                currentRole, currentStatus!, role, status, activeAdmins);
            if (policyError is not null) return policyError;
        }

        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_memberships (academy_id, user_id, role, status)
            SELECT @academy_id, u.id, @role, @status
            FROM academy_users u
            WHERE u.normalized_email = @email AND u.is_active = true
            ON CONFLICT (academy_id, user_id)
            DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
            """, connection, transaction);
        command.Parameters.AddWithValue("academy_id", academyId);
        command.Parameters.AddWithValue("role", role);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed != 1) return "academy_or_user_not_found";

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<IReadOnlyList<object>> ListMembershipsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.id, u.email, m.role, m.status, m.joined_at
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id
            WHERE m.academy_id = @academy_id
            ORDER BY m.joined_at, u.email;
            """, connection);
        command.Parameters.AddWithValue("academy_id", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new
            {
                userId = reader.GetGuid(0),
                email = reader.GetString(1),
                role = reader.GetString(2),
                status = reader.GetString(3),
                joinedAt = reader.GetDateTime(4)
            });
        return results;
    }

    public async Task<Guid?> CreateMediaAssetAsync(
        Guid id, string academyId, string courseId, string? levelId, string? unitId, string? lessonId,
        string kind, string originalFileName, string contentType, string storageKey,
        long sizeBytes, string sha256, Guid uploadedBy, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_media_assets
                (id, academy_id, course_id, level_id, unit_id, lesson_id, kind, original_file_name,
                 content_type, storage_key, size_bytes, sha256, status, uploaded_by)
            SELECT @id, @academy, @course, @level, @unit, @lesson, @kind, @name,
                   @content_type, @storage_key, @size, @sha, 'ready', @user
            WHERE EXISTS (
                SELECT 1 FROM academy_memberships
                WHERE academy_id = @academy AND user_id = @user
                  AND status = 'active' AND role = 'academy_admin'
            ) OR EXISTS (
                SELECT 1 FROM academy_course_instructors i
                JOIN academy_memberships m
                  ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                WHERE i.academy_id = @academy AND i.course_id = @course
                  AND i.user_id = @user AND m.status = 'active' AND m.role = 'instructor'
            ) OR EXISTS (
                SELECT 1 FROM academy_users WHERE id = @user AND global_role = 'super_admin'
            )
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.Add("level", NpgsqlDbType.Text).Value = (object?)levelId ?? DBNull.Value;
        command.Parameters.Add("unit", NpgsqlDbType.Text).Value = (object?)unitId ?? DBNull.Value;
        command.Parameters.Add("lesson", NpgsqlDbType.Text).Value = (object?)lessonId ?? DBNull.Value;
        command.Parameters.AddWithValue("kind", kind);
        command.Parameters.AddWithValue("name", Path.GetFileName(originalFileName));
        command.Parameters.AddWithValue("content_type", contentType);
        command.Parameters.AddWithValue("storage_key", storageKey);
        command.Parameters.AddWithValue("size", sizeBytes);
        command.Parameters.AddWithValue("sha", sha256);
        command.Parameters.AddWithValue("user", uploadedBy);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is Guid assetId ? assetId : null;
    }

    public async Task<MediaAssetRecord?> GetMediaAssetAsync(Guid assetId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, academy_id, course_id, level_id, unit_id, lesson_id, kind, content_type,
                   storage_key, size_bytes, sha256, status
            FROM academy_media_assets WHERE id = @id;
            """, connection);
        command.Parameters.AddWithValue("id", assetId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new MediaAssetRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
            reader.IsDBNull(3) ? null : reader.GetString(3),
            reader.IsDBNull(4) ? null : reader.GetString(4),
            reader.IsDBNull(5) ? null : reader.GetString(5),
            reader.GetString(6), reader.GetString(7), reader.GetString(8),
            reader.GetInt64(9), reader.GetString(10), reader.GetString(11));
    }

    public async Task<bool> CanAccessMediaAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT
              EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND is_active = true)
              AND EXISTS (SELECT 1 FROM academies WHERE id = @academy AND status = 'active')
              AND (
                EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND global_role = 'super_admin')
                OR EXISTS (
                  SELECT 1 FROM academy_memberships
                  WHERE user_id = @user AND academy_id = @academy
                    AND status = 'active' AND role = 'academy_admin'
                )
                OR EXISTS (
                  SELECT 1 FROM academy_course_instructors i
                  JOIN academy_memberships m
                    ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                  WHERE i.user_id = @user AND i.academy_id = @academy
                    AND i.course_id = @course AND m.status = 'active' AND m.role = 'instructor'
                )
                OR EXISTS (
                  SELECT 1 FROM course_enrollments e
                  JOIN academy_memberships m
                    ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                  WHERE e.user_id = @user AND e.academy_id = @academy
                    AND e.course_id = @course AND e.status = 'active'
                    AND m.status = 'active' AND m.role = 'student'
                )
              );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task DeleteMediaAssetAsync(Guid assetId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "DELETE FROM academy_media_assets WHERE id = @id;", connection);
        command.Parameters.AddWithValue("id", assetId);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<bool> IsInstructorAssignedAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM academy_course_instructors i
                JOIN academy_users u ON u.id = i.user_id AND u.is_active = true
                JOIN academy_memberships m
                  ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
                WHERE i.user_id = @user AND i.academy_id = @academy
                  AND i.course_id = @course AND m.status = 'active' AND m.role = 'instructor'
            );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<string?> AssignCourseInstructorAsync(
        string academyId, string courseId, string email, Guid assignedBy,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return "invalid_instructor_email";
        if (string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || assignedBy == Guid.Empty)
            return "invalid_assignment_identity";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_course_instructors (academy_id, course_id, user_id, assigned_by)
            SELECT @academy, @course, u.id, @assigned_by
            FROM academy_users u
            JOIN academy_memberships m
              ON m.user_id = u.id AND m.academy_id = @academy
             AND m.role = 'instructor' AND m.status = 'active'
            JOIN academies a ON a.id = @academy AND a.status = 'active'
            WHERE u.normalized_email = @email AND u.is_active = true
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET assigned_by = EXCLUDED.assigned_by, assigned_at = now();
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("assigned_by", assignedBy);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "active_instructor_membership_required";
    }

    public async Task<string?> UnassignCourseInstructorAsync(
        string academyId, string courseId, string email, CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return "invalid_instructor_email";
        if (string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId))
            return "invalid_assignment_identity";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            DELETE FROM academy_course_instructors i
            USING academy_users u, academies a
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND u.id = i.user_id AND u.normalized_email = @email
              AND a.id = i.academy_id AND a.status = 'active';
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed > 0 ? null : "course_instructor_assignment_not_found";
    }

    public async Task<IReadOnlyList<CourseInstructorAssignmentRecord>> ListCourseInstructorsAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseInstructorAssignmentRecord>();
        var assignments = new List<CourseInstructorAssignmentRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.email, i.assigned_at
            FROM academy_course_instructors i
            JOIN academy_users u ON u.id = i.user_id
            JOIN academy_memberships m
              ON m.academy_id = i.academy_id AND m.user_id = i.user_id
            JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND m.status = 'active' AND m.role = 'instructor'
              AND u.is_active = true
            ORDER BY lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            assignments.Add(new CourseInstructorAssignmentRecord(
                reader.GetString(0), new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(1), DateTimeKind.Utc))));
        return assignments;
    }

    public async Task<IReadOnlyList<string>> GetAssignedCourseIdsAsync(
        Guid userId, string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<string>();
        var ids = new List<string>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT i.course_id
            FROM academy_course_instructors i
            JOIN academy_users u ON u.id = i.user_id AND u.is_active = true
            JOIN academy_memberships m
              ON m.academy_id = i.academy_id AND m.user_id = i.user_id
            JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
            WHERE i.user_id = @user AND i.academy_id = @academy
              AND m.status = 'active' AND m.role = 'instructor'
            ORDER BY i.assigned_at;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken)) ids.Add(reader.GetString(0));
        return ids;
    }

    public async Task<bool> IsAcademyActiveAsync(string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academies WHERE id = @academy AND status = 'active');",
            connection);
        command.Parameters.AddWithValue("academy", academyId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }


    public async Task<string?> CreateRefreshSessionAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        var credential = AuthRefreshToken.Create();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO auth_refresh_sessions
                (id, user_id, family_id, token_hash, expires_at)
            SELECT @id, id, @family, @hash, @expires
            FROM academy_users
            WHERE id = @user AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("family", Guid.NewGuid());
        command.Parameters.AddWithValue("hash", credential.Sha256Hash);
        command.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddDays(30));
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1
            ? credential.RawToken : null;
    }

    public async Task<(AcademyUser? User, string? RefreshToken, string? Error)> RotateRefreshSessionAsync(
        string rawToken, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return (null, null, "invalid_refresh_token");
        if (_dataSource is null) return (null, null, "database_unavailable");

        var hash = AuthRefreshToken.Hash(rawToken);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var find = new NpgsqlCommand("""
            SELECT s.id, s.user_id, s.family_id, s.expires_at, s.used_at,
                   s.revoked_at, u.email, u.global_role, u.email_confirmed,
                   u.created_at, u.is_active, u.display_name
            FROM auth_refresh_sessions s
            JOIN academy_users u ON u.id = s.user_id
            WHERE s.token_hash = @hash
            -- Lock the account row as well as the session so account deactivation
            -- cannot race the active-account check and refresh-token rotation.
            FOR UPDATE OF s, u;
            """, connection, transaction);
        find.Parameters.AddWithValue("hash", hash);
        await using var reader = await find.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        var sessionId = reader.GetGuid(0);
        var userId = reader.GetGuid(1);
        var familyId = reader.GetGuid(2);
        var expiresAt = reader.GetDateTime(3);
        var alreadyUsed = !reader.IsDBNull(4);
        var revoked = !reader.IsDBNull(5);
        var email = reader.GetString(6);
        var role = reader.GetString(7);
        var confirmed = reader.GetBoolean(8);
        var createdAt = reader.GetDateTime(9);
        var active = reader.GetBoolean(10);
        var displayName = reader.GetString(11);
        await reader.CloseAsync();

        if (alreadyUsed)
        {
            await using var replay = new NpgsqlCommand("""
                UPDATE auth_refresh_sessions
                SET revoked_at = COALESCE(revoked_at, now())
                WHERE family_id = @family;
                """, connection, transaction);
            replay.Parameters.AddWithValue("family", familyId);
            await replay.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, null, "refresh_token_reuse_detected");
        }

        if (revoked)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        if (!active || expiresAt <= DateTime.UtcNow)
        {
            await using var revoke = new NpgsqlCommand("""
                UPDATE auth_refresh_sessions
                SET revoked_at = COALESCE(revoked_at, now())
                WHERE family_id = @family;
                """, connection, transaction);
            revoke.Parameters.AddWithValue("family", familyId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        var replacement = AuthRefreshToken.Create();
        await using (var rotate = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET used_at = now(), replaced_by_hash = @replacement
            WHERE id = @id AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            rotate.Parameters.AddWithValue("id", sessionId);
            rotate.Parameters.AddWithValue("replacement", replacement.Sha256Hash);
            if (await rotate.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, "invalid_refresh_token");
            }
        }

        await using (var insert = new NpgsqlCommand("""
            INSERT INTO auth_refresh_sessions
                (id, user_id, family_id, token_hash, expires_at)
            VALUES (@id, @user, @family, @hash, @expires);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user", userId);
            insert.Parameters.AddWithValue("family", familyId);
            insert.Parameters.AddWithValue("hash", replacement.Sha256Hash);
            insert.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddDays(30));
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        var user = new AcademyUser(userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)), displayName);
        return (user, replacement.RawToken, null);
    }

    public async Task RevokeRefreshSessionAsync(
        string? rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return;
        var hash = AuthRefreshToken.Hash(rawToken);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE family_id = (
                SELECT family_id FROM auth_refresh_sessions WHERE token_hash = @hash
            );
            """, connection);
        command.Parameters.AddWithValue("hash", hash);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<bool> IsActiveUserAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND is_active = true);",
            connection);
        command.Parameters.AddWithValue("user", userId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<string?> GetActiveUserRoleAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT global_role FROM academy_users WHERE id = @user AND is_active = true;",
            connection);
        command.Parameters.AddWithValue("user", userId);
        return await command.ExecuteScalarAsync(cancellationToken) as string;
    }

    public async Task<bool> HasAcademyRoleAsync(
        Guid userId, string academyId, string[] allowedRoles,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || allowedRoles.Length == 0) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM academy_memberships m
                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                WHERE m.user_id = @user AND m.academy_id = @academy
                  AND m.status = 'active' AND m.role = ANY(@roles)
            );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("roles", allowedRoles);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<object>> GetUserMembershipsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT academy_id, role, status, joined_at
            FROM academy_memberships
            WHERE user_id = @user
            ORDER BY joined_at;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new
            {
                academyId = reader.GetString(0),
                role = reader.GetString(1),
                status = reader.GetString(2),
                joinedAt = reader.GetDateTime(3)
            });
        return results;
    }

    public async Task<(Guid? EnrollmentId, string? Error)> CreateEnrollmentAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || string.IsNullOrWhiteSpace(academyId)
            || string.IsNullOrWhiteSpace(courseId))
            return (null, "invalid_enrollment_identity");
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
            SELECT @id, @academy, @course, m.user_id, 'active'
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @user
              AND m.status = 'active' AND m.role = 'student'
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET status = CASE
                WHEN course_enrollments.status = 'completed' THEN 'completed'
                ELSE 'active'
            END
            WHERE course_enrollments.status IN ('active', 'completed')
            RETURNING id;
            """, connection);
        var enrollmentId = Guid.NewGuid();
        command.Parameters.AddWithValue("id", enrollmentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("user", userId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is Guid id) return (id, null);

        await using var existing = new NpgsqlCommand("""
            SELECT status
            FROM course_enrollments
            WHERE academy_id = @academy AND course_id = @course AND user_id = @user;
            """, connection);
        existing.Parameters.AddWithValue("academy", academyId);
        existing.Parameters.AddWithValue("course", courseId);
        existing.Parameters.AddWithValue("user", userId);
        var existingStatus = await existing.ExecuteScalarAsync(cancellationToken) as string;
        return existingStatus is not null && !EnrollmentReactivationPolicy.CanReuse(existingStatus)
            ? (null, "enrollment_state_conflict")
            : (null, "active_student_membership_required");
    }

    public async Task<string?> SaveLessonProgressAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string levelId, string lessonId, string state, decimal progressPercent, int lastPositionSeconds,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(levelId) || string.IsNullOrWhiteSpace(lessonId))
            return "invalid_progress_identity";
        if (state is not ("not_started" or "in_progress" or "completed"))
            return "invalid_progress_state";
        if (progressPercent is < 0 or > 100 || lastPositionSeconds < 0
            || (state == "completed" && progressPercent != 100)
            || (state == "in_progress" && progressPercent >= 100)
            || (state == "not_started" && (progressPercent != 0 || lastPositionSeconds != 0)))
            return "invalid_progress_value";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO lesson_progress
                (id, enrollment_id, level_id, lesson_id, state, progress_percent, last_position_seconds)
            SELECT @id, e.id, @level, @lesson, @state, @percent, @position
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course AND e.status = 'active'
            ON CONFLICT (enrollment_id, level_id, lesson_id)
            DO UPDATE SET
                state = CASE
                    WHEN lesson_progress.state = 'completed' THEN 'completed'
                    WHEN lesson_progress.state = 'in_progress'
                         AND EXCLUDED.state = 'not_started' THEN 'in_progress'
                    ELSE EXCLUDED.state
                END,
                progress_percent = GREATEST(
                    lesson_progress.progress_percent, EXCLUDED.progress_percent),
                last_position_seconds = EXCLUDED.last_position_seconds,
                updated_at = now();
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("level", levelId);
        command.Parameters.AddWithValue("lesson", lessonId);
        command.Parameters.AddWithValue("state", state);
        command.Parameters.AddWithValue("percent", progressPercent);
        command.Parameters.AddWithValue("position", lastPositionSeconds);
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "active_enrollment_required";
    }

    public async Task<LessonProgressRecord?> GetLessonProgressAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string levelId, string lessonId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(levelId) || string.IsNullOrWhiteSpace(lessonId))
            return null;
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.state, p.progress_percent, p.last_position_seconds, p.updated_at
            FROM lesson_progress p
            JOIN course_enrollments e ON e.id = p.enrollment_id
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status = 'active' AND p.level_id = @level AND p.lesson_id = @lesson;
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("level", levelId);
        command.Parameters.AddWithValue("lesson", lessonId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new LessonProgressRecord(
            reader.GetString(0), reader.GetDecimal(1), reader.GetInt32(2),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(3), DateTimeKind.Utc)));
    }

    public async Task<bool> HasActiveEnrollmentAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM course_enrollments e
                JOIN academy_memberships m
                  ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
                WHERE e.id = @enrollment AND e.user_id = @user
                  AND e.academy_id = @academy AND e.course_id = @course
                  AND e.status IN ('active','completed') AND m.status = 'active' AND m.role = 'student'
            );
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<bool> HasCertificateEnrollmentAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM course_enrollments e
                JOIN academy_memberships m
                  ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
                WHERE e.id = @enrollment AND e.user_id = @user
                  AND e.academy_id = @academy AND e.course_id = @course
                  AND e.status IN ('active','completed')
                  AND m.status = 'active' AND m.role = 'student'
            );
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<CourseLearnerProgressRecord>> ListCourseLearnerProgressAsync(
        Guid instructorId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseLearnerProgressRecord>();
        var results = new List<CourseLearnerProgressRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH course_enrollments_scope AS (
                SELECT id
                FROM course_enrollments
                WHERE academy_id = @academy
                  AND course_id = @course
                  AND status IN ('active', 'completed')
            ),
            learner_progress AS (
                SELECT p.enrollment_id,
                       COUNT(*) AS tracked_lessons,
                       COUNT(*) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                       COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                       MAX(p.updated_at) AS last_activity_at
                FROM lesson_progress p
                JOIN course_enrollments_scope scoped ON scoped.id = p.enrollment_id
                GROUP BY p.enrollment_id
            ),
            learner_assessments AS (
                SELECT a.enrollment_id,
                       COUNT(*) AS attempts,
                       ROUND(AVG(a.score), 2) AS average_score
                FROM assessment_attempts a
                JOIN course_enrollments_scope scoped ON scoped.id = a.enrollment_id
                WHERE a.submitted_at IS NOT NULL AND a.score IS NOT NULL
                GROUP BY a.enrollment_id
            )
            SELECT e.id, u.id, u.email, e.status, e.enrolled_at,
                   COALESCE(p.tracked_lessons, 0),
                   COALESCE(p.completed_lessons, 0),
                   COALESCE(p.average_progress, 0),
                   p.last_activity_at,
                   COALESCE(a.attempts, 0),
                   a.average_score,
                   EXISTS (
                       SELECT 1 FROM course_certificates cert
                       WHERE cert.enrollment_id = e.id AND cert.status = 'issued'
                   )
            FROM academy_course_instructors assigned
            JOIN academy_memberships instructor_membership
              ON instructor_membership.academy_id = assigned.academy_id
             AND instructor_membership.user_id = assigned.user_id
             AND instructor_membership.role = 'instructor'
             AND instructor_membership.status = 'active'
            JOIN academy_users instructor_user
              ON instructor_user.id = assigned.user_id AND instructor_user.is_active = true
            JOIN academies active_academy
              ON active_academy.id = assigned.academy_id AND active_academy.status = 'active'
            JOIN course_enrollments e
              ON e.academy_id = assigned.academy_id
             AND e.course_id = assigned.course_id
             AND e.status IN ('active', 'completed')
            JOIN academy_memberships student_membership
              ON student_membership.academy_id = e.academy_id
             AND student_membership.user_id = e.user_id
             AND student_membership.role = 'student'
             AND student_membership.status = 'active'
            JOIN academy_users u ON u.id = e.user_id AND u.is_active = true
            LEFT JOIN learner_progress p ON p.enrollment_id = e.id
            LEFT JOIN learner_assessments a ON a.enrollment_id = e.id
            WHERE assigned.user_id = @instructor
              AND assigned.academy_id = @academy
              AND assigned.course_id = @course
            ORDER BY COALESCE(p.last_activity_at, e.enrolled_at) DESC, lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("instructor", instructorId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CourseLearnerProgressRecord(
                reader.GetGuid(0),
                reader.GetGuid(1),
                reader.GetString(2),
                reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                reader.GetInt64(5),
                reader.GetInt64(6),
                reader.GetDecimal(7),
                reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                reader.GetInt64(9),
                reader.IsDBNull(10) ? null : reader.GetDecimal(10),
                reader.GetBoolean(11)));
        }
        return results;
    }

    public async Task<IReadOnlyList<CourseLearnerProgressRecord>> ListAcademyCourseLearnerProgressAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseLearnerProgressRecord>();
        var results = new List<CourseLearnerProgressRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH course_enrollments_scope AS (
                SELECT id FROM course_enrollments
                WHERE academy_id = @academy AND course_id = @course
                  AND status IN ('active', 'completed')
            ),
            learner_progress AS (
                SELECT p.enrollment_id,
                       COUNT(*) AS tracked_lessons,
                       COUNT(*) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                       COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                       MAX(p.updated_at) AS last_activity_at
                FROM lesson_progress p
                JOIN course_enrollments_scope scoped ON scoped.id = p.enrollment_id
                GROUP BY p.enrollment_id
            ),
            learner_assessments AS (
                SELECT a.enrollment_id, COUNT(*) AS attempts,
                       ROUND(AVG(a.score), 2) AS average_score
                FROM assessment_attempts a
                JOIN course_enrollments_scope scoped ON scoped.id = a.enrollment_id
                WHERE a.submitted_at IS NOT NULL AND a.score IS NOT NULL
                GROUP BY a.enrollment_id
            )
            SELECT e.id, u.id, u.email, e.status, e.enrolled_at,
                   COALESCE(p.tracked_lessons, 0), COALESCE(p.completed_lessons, 0),
                   COALESCE(p.average_progress, 0), p.last_activity_at,
                   COALESCE(a.attempts, 0), a.average_score,
                   EXISTS (SELECT 1 FROM course_certificates cert
                           WHERE cert.enrollment_id = e.id AND cert.status = 'issued')
            FROM course_enrollments e
            JOIN academies academy ON academy.id = e.academy_id AND academy.status = 'active'
            JOIN academy_memberships membership
              ON membership.academy_id = e.academy_id AND membership.user_id = e.user_id
             AND membership.role = 'student' AND membership.status = 'active'
            JOIN academy_users u ON u.id = e.user_id AND u.is_active = true
            LEFT JOIN learner_progress p ON p.enrollment_id = e.id
            LEFT JOIN learner_assessments a ON a.enrollment_id = e.id
            WHERE e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active', 'completed')
            ORDER BY COALESCE(p.last_activity_at, e.enrolled_at) DESC, lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CourseLearnerProgressRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                reader.GetInt64(5), reader.GetInt64(6), reader.GetDecimal(7),
                reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                reader.GetInt64(9), reader.IsDBNull(10) ? null : reader.GetDecimal(10),
                reader.GetBoolean(11)));
        }
        return results;
    }

    public async Task<IReadOnlyList<object>> ListEnrollmentsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT e.id, e.academy_id, e.course_id, e.status, e.enrolled_at,
                   COUNT(p.id) AS tracked_lessons,
                   COUNT(p.id) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                   COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                   MAX(p.updated_at) AS last_activity_at
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            LEFT JOIN lesson_progress p ON p.enrollment_id = e.id
            WHERE e.user_id = @user
            GROUP BY e.id
            ORDER BY e.enrolled_at DESC;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new
            {
                enrollmentId = reader.GetGuid(0),
                academyId = reader.GetString(1),
                courseId = reader.GetString(2),
                status = reader.GetString(3),
                enrolledAt = reader.GetDateTime(4),
                trackedLessons = reader.GetInt64(5),
                completedLessons = reader.GetInt64(6),
                averageProgressPercent = reader.GetDecimal(7),
                lastActivityAt = reader.IsDBNull(8) ? (DateTime?)null : reader.GetDateTime(8)
            });
        }
        return results;
    }

    public async Task<(CourseCertificateRecord? Certificate, string? Error)> IssueCertificateAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        IReadOnlyCollection<(string LevelId, string LessonId)> requiredLessons,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId))
            return (null, "invalid_certificate_identity");
        if (requiredLessons is null) return (null, "course_has_invalid_published_lessons");
        if (requiredLessons.Count == 0) return (null, "course_has_no_published_lessons");
        if (requiredLessons.Any(lesson =>
            string.IsNullOrWhiteSpace(lesson.LevelId) || string.IsNullOrWhiteSpace(lesson.LessonId)))
            return (null, "course_has_invalid_published_lessons");
        if (requiredLessons.Select(lesson => (lesson.LevelId, lesson.LessonId)).Distinct().Count() != requiredLessons.Count)
            return (null, "course_has_duplicate_published_lessons");
        if (_dataSource is null) return (null, "database_unavailable");
        var requiredLessonCount = requiredLessons.Count;
        var requiredLessonsJson = System.Text.Json.JsonSerializer.Serialize(
            requiredLessons.Select(lesson => new {
                levelId = lesson.LevelId,
                lessonId = lesson.LessonId
            }));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        var certificateId = Guid.NewGuid();
        var certificateNumber = $"ACA-{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}".ToUpperInvariant();

        await using (var issue = new NpgsqlCommand("""
            INSERT INTO course_certificates
                (id, enrollment_id, academy_id, course_id, user_id, certificate_number, lesson_count)
            SELECT @id, e.id, e.academy_id, e.course_id, e.user_id, @number, @lesson_count
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active','completed')
              AND (
                  SELECT COUNT(*)
                  FROM jsonb_to_recordset(@required_lessons::jsonb)
                    AS required(level_id text, lesson_id text)
                  JOIN lesson_progress p
                    ON p.enrollment_id = e.id
                   AND p.level_id = required.level_id
                   AND p.lesson_id = required.lesson_id
                   AND p.state = 'completed'
              ) = @lesson_count
            ON CONFLICT (enrollment_id) DO NOTHING;
            """, connection, transaction))
        {
            issue.Parameters.AddWithValue("id", certificateId);
            issue.Parameters.AddWithValue("enrollment", enrollmentId);
            issue.Parameters.AddWithValue("user", userId);
            issue.Parameters.AddWithValue("academy", academyId);
            issue.Parameters.AddWithValue("course", courseId);
            issue.Parameters.AddWithValue("number", certificateNumber);
            issue.Parameters.AddWithValue("lesson_count", requiredLessonCount);
            issue.Parameters.Add("required_lessons", NpgsqlDbType.Jsonb).Value = requiredLessonsJson;
            await issue.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var completeEnrollment = new NpgsqlCommand("""
            UPDATE course_enrollments e
            SET status = 'completed', completed_at = COALESCE(completed_at, now())
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active','completed')
              AND EXISTS (
                  SELECT 1 FROM academies a
                  WHERE a.id = e.academy_id AND a.status = 'active'
              )
              AND EXISTS (
                  SELECT 1 FROM academy_memberships m
                  WHERE m.academy_id = e.academy_id
                    AND m.user_id = e.user_id
                    AND m.status = 'active' AND m.role = 'student'
              )
              AND (
                  SELECT COUNT(*)
                  FROM jsonb_to_recordset(@required_lessons::jsonb)
                    AS required(level_id text, lesson_id text)
                  JOIN lesson_progress p
                    ON p.enrollment_id = e.id
                   AND p.level_id = required.level_id
                   AND p.lesson_id = required.lesson_id
                   AND p.state = 'completed'
              ) = @lesson_count;
            """, connection, transaction))
        {
            completeEnrollment.Parameters.AddWithValue("enrollment", enrollmentId);
            completeEnrollment.Parameters.AddWithValue("user", userId);
            completeEnrollment.Parameters.AddWithValue("academy", academyId);
            completeEnrollment.Parameters.AddWithValue("course", courseId);
            completeEnrollment.Parameters.AddWithValue("lesson_count", requiredLessonCount);
            completeEnrollment.Parameters.Add("required_lessons", NpgsqlDbType.Jsonb).Value = requiredLessonsJson;
            await completeEnrollment.ExecuteNonQueryAsync(cancellationToken);
        }

        await using var lookup = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE enrollment_id = @enrollment AND user_id = @user
              AND academy_id = @academy AND course_id = @course;
            """, connection, transaction);
        lookup.Parameters.AddWithValue("enrollment", enrollmentId);
        lookup.Parameters.AddWithValue("user", userId);
        lookup.Parameters.AddWithValue("academy", academyId);
        lookup.Parameters.AddWithValue("course", courseId);
        await using var reader = await lookup.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return (null, "course_not_completed");

        var record = new CourseCertificateRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
            reader.GetInt32(4), reader.GetString(5),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
            reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(
                reader.GetDateTime(7), DateTimeKind.Utc)));
        await reader.CloseAsync();
        await transaction.CommitAsync(cancellationToken);
        return (record, null);
    }

    public async Task<CourseCertificateRecord?> FindCertificateByNumberAsync(
        string certificateNumber, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(certificateNumber)) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE certificate_number = @number;
            """, connection);
        command.Parameters.AddWithValue("number", certificateNumber.Trim());
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var issuedAt = reader.GetDateTime(6);
        var revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
        return new CourseCertificateRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
            reader.GetInt32(4), reader.GetString(5),
            new DateTimeOffset(DateTime.SpecifyKind(issuedAt, DateTimeKind.Utc)),
            revokedAt is null ? null : new DateTimeOffset(DateTime.SpecifyKind(
                revokedAt.Value, DateTimeKind.Utc)));
    }

    public async Task<IReadOnlyList<CourseCertificateRecord>> ListCertificatesForUserAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseCertificateRecord>();
        var certificates = new List<CourseCertificateRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE user_id = @user
            ORDER BY issued_at DESC, certificate_number;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var issuedAt = reader.GetDateTime(6);
            var revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
            certificates.Add(new CourseCertificateRecord(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
                reader.GetInt32(4), reader.GetString(5),
                new DateTimeOffset(DateTime.SpecifyKind(issuedAt, DateTimeKind.Utc)),
                revokedAt is null ? null : new DateTimeOffset(DateTime.SpecifyKind(
                    revokedAt.Value, DateTimeKind.Utc))));
        }
        return certificates;
    }

    public async Task<Guid> RecordAssessmentAttemptAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string assessmentId, AssessmentGrade grade,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(assessmentId) || grade is null)
            throw new ArgumentException("Assessment submission identity and grade are required.");
        if (grade.AssessmentVersion <= 0 || grade.MaxScore <= 0
            || grade.Score < 0 || grade.Score > grade.MaxScore
            || grade.PassThresholdPercent is < 0 or > 100
            || string.IsNullOrWhiteSpace(grade.AnswersJson)
            || grade.AnswersJson.Length > 100_000)
            throw new ArgumentException("Assessment submission grade is invalid.");
        try
        {
            using var answers = System.Text.Json.JsonDocument.Parse(grade.AnswersJson);
            if (answers.RootElement.ValueKind != System.Text.Json.JsonValueKind.Object)
                throw new ArgumentException("Assessment answers must be a JSON object.");
        }
        catch (System.Text.Json.JsonException exception)
        {
            throw new ArgumentException("Assessment answers must be valid JSON.", exception);
        }
        if (_dataSource is null) throw new InvalidOperationException("Identity database is not configured.");
        var attemptId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO assessment_attempts
                (id, enrollment_id, assessment_id, assessment_version, answers, score, max_score, passed, submitted_at)
            SELECT @id, e.id, @assessment, @version, @answers, @score, @maximum, @passed, now()
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course AND e.status = 'active';
            """, connection);
        command.Parameters.AddWithValue("id", attemptId);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("assessment", assessmentId);
        command.Parameters.AddWithValue("version", grade.AssessmentVersion);
        command.Parameters.Add("answers", NpgsqlDbType.Jsonb).Value = grade.AnswersJson;
        command.Parameters.AddWithValue("score", grade.Score);
        command.Parameters.AddWithValue("maximum", grade.MaxScore);
        command.Parameters.AddWithValue("passed", grade.Passed);
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed != 1) throw new InvalidOperationException("Active enrollment is required to submit an assessment.");
        return attemptId;
    }

    public async Task<(Guid? OrderId, string? Status, bool Replayed, string? Error)> CreateManualCourseOrderAsync(
        Guid learnerId, string academyId, string courseId, string paymentMethod,
        string idempotencyKey, string currencyCode, long subtotalMinor, long discountMinor,
        string courseTitleJson, string courseSnapshotJson, string? evidenceReference,
        CancellationToken cancellationToken)
    {
        if (!ManualCourseOrderPersistencePolicy.IsValid(
            learnerId, academyId, courseId, paymentMethod, idempotencyKey, currencyCode,
            subtotalMinor, discountMinor, courseTitleJson, courseSnapshotJson, evidenceReference))
            return (null, null, false, "invalid_checkout_request");
        if (_dataSource is null) return (null, null, false, "database_unavailable");

        var orderId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var reviewId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Serialize checkout attempts for the same learner in this academy. This
        // makes the pending-order check and insert one atomic decision relative
        // to another checkout request or a concurrent manual settlement.
        await using (var eligibilityLock = new NpgsqlCommand("""
            SELECT m.id
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @learner
              AND m.status = 'active' AND m.role = 'student'
            FOR UPDATE OF m, u, a;
            """, connection, transaction))
        {
            eligibilityLock.Parameters.AddWithValue("academy", academyId);
            eligibilityLock.Parameters.AddWithValue("learner", learnerId);
            if (await eligibilityLock.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "active_student_membership_required");
            }
        }

        // A learner may have only one unresolved manual order for a course.
        // Exclude the same idempotency key so a retry can still reach the replay
        // branch below and return its original order.
        await using (var pending = new NpgsqlCommand("""
            SELECT 1
            FROM marketplace_course_orders o
            WHERE o.learner_user_id = @learner AND o.academy_id = @academy
              AND o.status = 'pending_manual_review'
              AND o.idempotency_key <> @key
              AND o.course_snapshot->>'courseId' = @course
            LIMIT 1;
            """, connection, transaction))
        {
            pending.Parameters.AddWithValue("learner", learnerId);
            pending.Parameters.AddWithValue("academy", academyId);
            pending.Parameters.AddWithValue("key", idempotencyKey);
            pending.Parameters.AddWithValue("course", courseId);
            if (await pending.ExecuteScalarAsync(cancellationToken) is not null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "checkout_order_pending");
            }
        }

        await using (var create = new NpgsqlCommand("""
            INSERT INTO marketplace_course_orders
                (id, learner_user_id, academy_id, idempotency_key, currency_code,
                 subtotal_minor, discount_minor, total_minor, status, payment_method, course_snapshot)
            SELECT @id, @learner, @academy, @key, @currency,
                   @subtotal, @discount, @total, 'pending_manual_review', @method, @snapshot::jsonb
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @learner
              AND m.status = 'active' AND m.role = 'student'
              AND NOT EXISTS (
                  SELECT 1 FROM course_enrollments e
                  WHERE e.academy_id = m.academy_id AND e.course_id = @course
                    AND e.user_id = m.user_id
              )
            ON CONFLICT (learner_user_id, idempotency_key) DO NOTHING
            RETURNING id;
            """, connection, transaction))
        {
            create.Parameters.AddWithValue("id", orderId);
            create.Parameters.AddWithValue("learner", learnerId);
            create.Parameters.AddWithValue("academy", academyId);
            create.Parameters.AddWithValue("key", idempotencyKey);
            create.Parameters.AddWithValue("currency", currencyCode);
            create.Parameters.AddWithValue("subtotal", subtotalMinor);
            create.Parameters.AddWithValue("discount", discountMinor);
            create.Parameters.AddWithValue("total", subtotalMinor - discountMinor);
            create.Parameters.AddWithValue("method", paymentMethod);
            create.Parameters.Add("snapshot", NpgsqlDbType.Jsonb).Value = courseSnapshotJson;
            var inserted = await create.ExecuteScalarAsync(cancellationToken);
            if (inserted is not Guid)
            {
                await using var existing = new NpgsqlCommand("""
                    SELECT o.id, o.status, o.learner_user_id, o.academy_id,
                           o.course_snapshot->>'courseId', o.payment_method,
                           o.course_snapshot->'pricing'->>'amountMinor',
                           o.course_snapshot->'pricing'->>'discountMinor',
                           o.course_snapshot->'pricing'->>'currencyCode', r.evidence_reference,
                           o.course_snapshot::text,
                           (SELECT i.course_title::text
                            FROM marketplace_course_order_items i
                            WHERE i.order_id = o.id
                            ORDER BY i.id
                            LIMIT 1)
                    FROM marketplace_course_orders o
                    JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
                    WHERE o.learner_user_id = @learner AND o.idempotency_key = @key;
                    """, connection, transaction);
                existing.Parameters.AddWithValue("learner", learnerId);
                existing.Parameters.AddWithValue("key", idempotencyKey);
                await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                {
                    await reader.CloseAsync();
                    await using var eligibility = new NpgsqlCommand("""
                        SELECT
                            EXISTS (
                                SELECT 1 FROM academy_memberships m
                                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                                JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                                WHERE m.academy_id = @academy AND m.user_id = @learner
                                  AND m.status = 'active' AND m.role = 'student'
                            ),
                            EXISTS (
                                SELECT 1 FROM course_enrollments e
                                WHERE e.academy_id = @academy AND e.course_id = @course
                                  AND e.user_id = @learner
                            );
                        """, connection, transaction);
                    eligibility.Parameters.AddWithValue("academy", academyId);
                    eligibility.Parameters.AddWithValue("learner", learnerId);
                    eligibility.Parameters.AddWithValue("course", courseId);
                    await using var eligibilityReader = await eligibility.ExecuteReaderAsync(cancellationToken);
                    await eligibilityReader.ReadAsync(cancellationToken);
                    var hasMembership = eligibilityReader.GetBoolean(0);
                    var alreadyEnrolled = eligibilityReader.GetBoolean(1);
                    await eligibilityReader.CloseAsync();
                    await transaction.RollbackAsync(cancellationToken);
                    return (null, null, false,
                        !hasMembership ? "active_student_membership_required"
                        : alreadyEnrolled ? "course_enrollment_exists"
                        : "checkout_order_not_created");
                }
                var existingId = reader.GetGuid(0);
                var status = reader.GetString(1);
                var sameRequest = reader.GetGuid(2) == learnerId
                    && reader.GetString(3) == academyId
                    && reader.GetString(4) == courseId
                    && reader.GetString(5) == paymentMethod
                    && reader.GetString(6) == subtotalMinor.ToString(System.Globalization.CultureInfo.InvariantCulture)
                    && reader.GetString(7) == discountMinor.ToString(System.Globalization.CultureInfo.InvariantCulture)
                    && reader.GetString(8) == currencyCode
                    && (reader.IsDBNull(9) ? null : reader.GetString(9)) == evidenceReference
                    && ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
                        reader.IsDBNull(10) ? null : reader.GetString(10),
                        reader.IsDBNull(11) ? null : reader.GetString(11),
                        courseSnapshotJson,
                        courseTitleJson);
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return sameRequest
                    ? (existingId, status, true, null)
                    : (null, null, false, "idempotency_key_conflict");
            }
        }

        await using (var item = new NpgsqlCommand("""
            INSERT INTO marketplace_course_order_items
                (id, order_id, course_id, course_title, unit_amount_minor,
                 discount_amount_minor, line_total_minor)
            VALUES (@id, @order, @course, @title::jsonb, @subtotal, @discount, @total);
            """, connection, transaction))
        {
            item.Parameters.AddWithValue("id", itemId);
            item.Parameters.AddWithValue("order", orderId);
            item.Parameters.AddWithValue("course", courseId);
            item.Parameters.Add("title", NpgsqlDbType.Jsonb).Value = courseTitleJson;
            item.Parameters.AddWithValue("subtotal", subtotalMinor);
            item.Parameters.AddWithValue("discount", discountMinor);
            item.Parameters.AddWithValue("total", subtotalMinor - discountMinor);
            await item.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var review = new NpgsqlCommand("""
            INSERT INTO marketplace_course_manual_reviews
                (id, order_id, submitted_by, method, status, evidence_reference)
            VALUES (@id, @order, @learner, @method, 'pending', @evidence);
            """, connection, transaction))
        {
            review.Parameters.AddWithValue("id", reviewId);
            review.Parameters.AddWithValue("order", orderId);
            review.Parameters.AddWithValue("learner", learnerId);
            review.Parameters.AddWithValue("method", paymentMethod);
            review.Parameters.AddWithValue("evidence",
                (object?)evidenceReference ?? DBNull.Value);
            await review.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var paymentEvent = new NpgsqlCommand("""
            INSERT INTO marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES (@id, @order, @actor, 'manual_review_requested', 'system', @details::jsonb);
            """, connection, transaction))
        {
            paymentEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            paymentEvent.Parameters.AddWithValue("order", orderId);
            paymentEvent.Parameters.AddWithValue("actor", learnerId);
            paymentEvent.Parameters.AddWithValue("details",
                System.Text.Json.JsonSerializer.Serialize(new { paymentMethod, courseId }));
            await paymentEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, 'course.checkout.manual_requested',
                    'course_order', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("resource", orderId.ToString());
            audit.Parameters.AddWithValue("metadata",
                System.Text.Json.JsonSerializer.Serialize(new { courseId, paymentMethod }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (orderId, "pending_manual_review", false, null);
    }

    public async Task<string?> ReviewManualCourseOrderAsync(
        Guid orderId, string academyId, Guid reviewerId, string decision, string? reviewerNote,
        CancellationToken cancellationToken)
    {
        if (orderId == Guid.Empty || reviewerId == Guid.Empty || string.IsNullOrWhiteSpace(academyId)
            || !ManualCourseOrderReviewPolicy.IsValid(decision, reviewerNote))
            return "invalid_manual_review";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        string courseId;
        Guid reviewId;
        int orderItemCount;
        string? orderItemCourseId;
        await using (var read = new NpgsqlCommand("""
            SELECT o.course_snapshot->>'courseId', r.id,
                   (SELECT count(*)::int FROM marketplace_course_order_items i WHERE i.order_id = o.id),
                   (SELECT min(i.course_id) FROM marketplace_course_order_items i WHERE i.order_id = o.id)
            FROM marketplace_course_orders o
            JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            JOIN academy_users reviewer
              ON reviewer.id = @reviewer AND reviewer.is_active = true
             AND reviewer.id <> o.learner_user_id
            JOIN academy_memberships learner_membership
              ON learner_membership.academy_id = o.academy_id
             AND learner_membership.user_id = o.learner_user_id
             AND learner_membership.role = 'student'
             AND learner_membership.status = 'active'
            JOIN academy_users learner ON learner.id = learner_membership.user_id
                                      AND learner.is_active = true
            JOIN academies a ON a.id = o.academy_id AND a.status = 'active'
            WHERE o.id = @order AND o.academy_id = @academy
              AND r.status = 'pending' AND o.status = 'pending_manual_review'
              AND (
                  reviewer.global_role = 'super_admin'
                  OR EXISTS (
                      SELECT 1 FROM academy_memberships reviewer_membership
                      WHERE reviewer_membership.academy_id = o.academy_id
                        AND reviewer_membership.user_id = reviewer.id
                        AND reviewer_membership.role = 'academy_admin'
                        AND reviewer_membership.status = 'active'
                  )
              )
            FOR UPDATE OF o, r, reviewer, learner_membership, learner, a;
            """, connection, transaction))
        {
            read.Parameters.AddWithValue("reviewer", reviewerId);
            read.Parameters.AddWithValue("order", orderId);
            read.Parameters.AddWithValue("academy", academyId);
            await using var reader = await read.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(cancellationToken);
                return "order_not_reviewable_or_reviewer_forbidden";
            }
            courseId = reader.IsDBNull(0) ? string.Empty : reader.GetString(0);
            reviewId = reader.GetGuid(1);
            orderItemCount = reader.GetInt32(2);
            orderItemCourseId = reader.IsDBNull(3) ? null : reader.GetString(3);
        }

        // The active checkout API creates exactly one item per order. Refuse to
        // settle malformed or future multi-item orders until cart-wide enrollment
        // and approval are implemented atomically.
        if (!CourseOrderReviewGuard.IsSingleMatchingCourse(orderItemCount, courseId, orderItemCourseId))
        {
            await transaction.RollbackAsync(cancellationToken);
            return "order_items_invalid";
        }

        var approved = decision == "approve";
        await using (var updateReview = new NpgsqlCommand("""
            UPDATE marketplace_course_manual_reviews
            SET status = @status, reviewed_by = @reviewer, reviewed_at = now(), reviewer_note = @note
            WHERE id = @review AND status = 'pending';
            """, connection, transaction))
        {
            updateReview.Parameters.AddWithValue("status", approved ? "approved" : "rejected");
            updateReview.Parameters.AddWithValue("reviewer", reviewerId);
            updateReview.Parameters.AddWithValue("note", (object?)reviewerNote ?? DBNull.Value);
            updateReview.Parameters.AddWithValue("review", reviewId);
            if (await updateReview.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "manual_review_conflict";
            }
        }

        Guid? enrollmentId = null;
        if (approved)
        {
            await using (var markPaid = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status = 'paid', paid_at = now(), updated_at = now()
                WHERE id = @order AND status = 'pending_manual_review';
                """, connection, transaction))
            {
                markPaid.Parameters.AddWithValue("order", orderId);
                if (await markPaid.ExecuteNonQueryAsync(cancellationToken) != 1)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "manual_review_conflict";
                }
            }

            await using (var enroll = new NpgsqlCommand("""
                INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
                SELECT @id, o.academy_id, @course, o.learner_user_id, 'active'
                FROM marketplace_course_orders o
                JOIN academy_memberships m
                  ON m.academy_id = o.academy_id AND m.user_id = o.learner_user_id
                 AND m.status = 'active' AND m.role = 'student'
                JOIN academy_users u ON u.id = o.learner_user_id AND u.is_active = true
                JOIN academies a ON a.id = o.academy_id AND a.status = 'active'
                WHERE o.id = @order AND o.status = 'paid'
                ON CONFLICT (academy_id, course_id, user_id)
                DO UPDATE SET status = course_enrollments.status
                WHERE course_enrollments.status IN ('active', 'completed')
                RETURNING id;
                """, connection, transaction))
            {
                enroll.Parameters.AddWithValue("id", Guid.NewGuid());
                enroll.Parameters.AddWithValue("course", courseId);
                enroll.Parameters.AddWithValue("order", orderId);
                var result = await enroll.ExecuteScalarAsync(cancellationToken);
                if (result is not Guid id)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "enrollment_state_conflict";
                }
                enrollmentId = id;
            }

            await using (var link = new NpgsqlCommand("""
                INSERT INTO course_enrollment_payment_links (enrollment_id, order_item_id)
                SELECT @enrollment, i.id
                FROM marketplace_course_order_items i
                WHERE i.order_id = @order AND i.course_id = @course
                ON CONFLICT (enrollment_id) DO NOTHING;
                """, connection, transaction))
            {
                link.Parameters.AddWithValue("enrollment", enrollmentId.Value);
                link.Parameters.AddWithValue("order", orderId);
                link.Parameters.AddWithValue("course", courseId);
                if (await link.ExecuteNonQueryAsync(cancellationToken) != 1)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "enrollment_payment_link_conflict";
                }
            }
        }
        else
        {
            await using var markFailed = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status = 'failed', updated_at = now()
                WHERE id = @order AND status = 'pending_manual_review';
                """, connection, transaction);
            markFailed.Parameters.AddWithValue("order", orderId);
            if (await markFailed.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "manual_review_conflict";
            }
        }

        await using (var paymentEvent = new NpgsqlCommand("""
            INSERT INTO marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES (@id, @order, @actor, @type, 'academy_admin', @details::jsonb);
            """, connection, transaction))
        {
            paymentEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            paymentEvent.Parameters.AddWithValue("order", orderId);
            paymentEvent.Parameters.AddWithValue("actor", reviewerId);
            paymentEvent.Parameters.AddWithValue("type", approved ? "manual_review_approved" : "manual_review_rejected");
            paymentEvent.Parameters.AddWithValue("details", System.Text.Json.JsonSerializer.Serialize(new
            {
                decision,
                reviewerNote,
                enrollmentId
            }));
            await paymentEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, @action, 'course_order', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("action", approved ? "course.payment.manual_approved" : "course.payment.manual_rejected");
            audit.Parameters.AddWithValue("resource", orderId.ToString());
            audit.Parameters.AddWithValue("metadata", System.Text.Json.JsonSerializer.Serialize(new { decision, enrollmentId }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<object?> GetCourseOrderAsync(
        Guid learnerId, Guid orderId, CancellationToken cancellationToken)
    {
        if (_dataSource is null || learnerId == Guid.Empty || orderId == Guid.Empty) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.academy_id, o.status, o.payment_method, o.currency_code,
                   o.subtotal_minor, o.discount_minor, o.total_minor, o.course_snapshot::text,
                   o.created_at, o.paid_at,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status
            FROM marketplace_course_orders o
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.id = @order AND o.learner_user_id = @learner;
            """, connection);
        command.Parameters.AddWithValue("order", orderId);
        command.Parameters.AddWithValue("learner", learnerId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        using var snapshotDocument = System.Text.Json.JsonDocument.Parse(reader.GetString(8));
        var courseSnapshot = snapshotDocument.RootElement.Clone();
        var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(11));
        return new
        {
            orderId = reader.GetGuid(0),
            academyId = reader.GetString(1),
            status = reader.GetString(2),
            paymentMethod = reader.GetString(3),
            currencyCode = reader.GetString(4).Trim(),
            subtotalMinor = reader.GetInt64(5),
            discountMinor = reader.GetInt64(6),
            totalMinor = reader.GetInt64(7),
            courseSnapshot,
            createdAt = reader.GetDateTime(9),
            paidAt = reader.IsDBNull(10) ? (DateTime?)null : reader.GetDateTime(10),
            items = orderItems.Items,
            courseId = orderItems.FirstCourseId,
            courseTitle = orderItems.FirstCourseTitle,
            manualReviewStatus = reader.IsDBNull(12) ? null : reader.GetString(12)
        };
    }

    public async Task<IReadOnlyList<object>> ListLearnerCourseOrdersAsync(
        Guid learnerId, int limit, int offset, CancellationToken cancellationToken)
    {
        if (_dataSource is null || learnerId == Guid.Empty) return [];
        if (limit is < 1 or > 101) throw new ArgumentOutOfRangeException(nameof(limit));
        if (offset is < 0 or > 1_000_000) throw new ArgumentOutOfRangeException(nameof(offset));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.academy_id, o.status, o.payment_method, o.currency_code,
                   o.subtotal_minor, o.discount_minor, o.total_minor, o.course_snapshot::text,
                   o.created_at, o.paid_at,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status
            FROM marketplace_course_orders o
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.learner_user_id = @learner
            ORDER BY o.created_at DESC, o.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection);
        command.Parameters.AddWithValue("learner", learnerId);
        command.Parameters.AddWithValue("limit", limit);
        command.Parameters.AddWithValue("offset", offset);

        var orders = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var snapshotDocument = System.Text.Json.JsonDocument.Parse(reader.GetString(8));
            var courseSnapshot = snapshotDocument.RootElement.Clone();
            var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(11));
            orders.Add(new
            {
                orderId = reader.GetGuid(0),
                academyId = reader.GetString(1),
                status = reader.GetString(2),
                paymentMethod = reader.GetString(3),
                currencyCode = reader.GetString(4).Trim(),
                subtotalMinor = reader.GetInt64(5),
                discountMinor = reader.GetInt64(6),
                totalMinor = reader.GetInt64(7),
                courseSnapshot,
                createdAt = reader.GetDateTime(9),
                paidAt = reader.IsDBNull(10) ? (DateTime?)null : reader.GetDateTime(10),
                items = orderItems.Items,
                courseId = orderItems.FirstCourseId,
                courseTitle = orderItems.FirstCourseTitle,
                manualReviewStatus = reader.IsDBNull(12) ? null : reader.GetString(12)
            });
        }
        return orders;
    }

    public async Task<IReadOnlyList<object>> ListAcademyCourseOrdersAsync(
        Guid reviewerId, string academyId, string? status, int limit, int offset,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || reviewerId == Guid.Empty || string.IsNullOrWhiteSpace(academyId))
            return [];
        if (limit is < 1 or > 101) throw new ArgumentOutOfRangeException(nameof(limit));
        if (offset is < 0 or > 1_000_000) throw new ArgumentOutOfRangeException(nameof(offset));
        var allowedStatuses = new HashSet<string>(StringComparer.Ordinal)
        {
            "pending_payment", "pending_manual_review", "paid", "failed",
            "cancelled", "partially_refunded", "refunded"
        };
        if (status is not null && !allowedStatuses.Contains(status))
            throw new ArgumentException("Unsupported order status.", nameof(status));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.learner_user_id, u.email, o.status, o.payment_method,
                   o.currency_code, o.subtotal_minor, o.discount_minor, o.total_minor,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status, r.evidence_reference, o.created_at, r.created_at
            FROM marketplace_course_orders o
            JOIN academy_users u ON u.id = o.learner_user_id
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.academy_id = @academy
              AND o.learner_user_id <> @reviewer
              AND (@status IS NULL OR o.status = @status)
              AND (
                  EXISTS (
                      SELECT 1
                      FROM academy_memberships m
                      JOIN academy_users reviewer ON reviewer.id = m.user_id AND reviewer.is_active = true
                      JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                      WHERE m.academy_id = o.academy_id AND m.user_id = @reviewer
                        AND m.role = 'academy_admin' AND m.status = 'active'
                  )
                  OR EXISTS (
                      SELECT 1 FROM academy_users global_reviewer
                      WHERE global_reviewer.id = @reviewer
                        AND global_reviewer.is_active = true
                        AND global_reviewer.global_role = 'super_admin'
                  )
              )
            ORDER BY o.created_at DESC, o.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("reviewer", reviewerId);
        command.Parameters.Add("status", NpgsqlDbType.Text).Value = (object?)status ?? DBNull.Value;
        command.Parameters.AddWithValue("limit", limit);
        command.Parameters.AddWithValue("offset", offset);

        var orders = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(9));
            orders.Add(new
            {
                orderId = reader.GetGuid(0),
                learnerId = reader.GetGuid(1),
                learnerEmail = reader.GetString(2),
                status = reader.GetString(3),
                paymentMethod = reader.GetString(4),
                currencyCode = reader.GetString(5).Trim(),
                subtotalMinor = reader.GetInt64(6),
                discountMinor = reader.GetInt64(7),
                totalMinor = reader.GetInt64(8),
                items = orderItems.Items,
                courseId = orderItems.FirstCourseId,
                courseTitle = orderItems.FirstCourseTitle,
                manualReviewStatus = reader.IsDBNull(10) ? null : reader.GetString(10),
                evidenceReference = reader.IsDBNull(11) ? null : reader.GetString(11),
                createdAt = reader.GetDateTime(12),
                reviewSubmittedAt = reader.IsDBNull(13) ? (DateTime?)null : reader.GetDateTime(13)
            });
        }
        return orders;
    }

    public async Task RecordAuditEventAsync(
        Guid? actorUserId, string? academyId, string action,
        string resourceType, string resourceId, JsonObject? metadata,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, @action, @resource_type, @resource_id, @metadata);
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("actor", (object?)actorUserId ?? DBNull.Value);
        command.Parameters.AddWithValue("academy", (object?)academyId ?? DBNull.Value);
        command.Parameters.AddWithValue("action", action);
        command.Parameters.AddWithValue("resource_type", resourceType);
        command.Parameters.AddWithValue("resource_id", resourceId);
        command.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value = metadata?.ToJsonString() ?? "{}";
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<(Guid? Id, string? Token, string? Error)> CreateAcademyInvitationAsync(
        string academyId, string email, string role, Guid invitedBy, TimeSpan lifetime,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, null, "database_unavailable");
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, "invalid_email");
        if (role is not ("student" or "instructor" or "academy_admin")) return (null, null, "invalid_membership_role");
        if (!AcademyInvitationToken.IsLifetimeAllowed(lifetime)) return (null, null, "invalid_invitation_lifetime");
        var token = AcademyInvitationToken.Create();
        var id = Guid.NewGuid();
        var normalized = NormalizeEmail(email);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_invitations
                (id, academy_id, email, normalized_email, role, token_hash, invited_by_user_id, expires_at)
            SELECT @id, a.id, @email, @normalized, @role, @hash, @inviter, now() + @lifetime
            FROM academies a
            WHERE a.id = @academy AND a.status = 'active'
              AND EXISTS (SELECT 1 FROM academy_users u WHERE u.id = @inviter AND u.is_active = true)
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("email", email.Trim());
        command.Parameters.AddWithValue("normalized", normalized);
        command.Parameters.AddWithValue("role", role);
        command.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        command.Parameters.AddWithValue("inviter", invitedBy);
        command.Parameters.AddWithValue("lifetime", lifetime);
        try
        {
            var inserted = await command.ExecuteScalarAsync(cancellationToken);
            return inserted is Guid created
                ? (created, token, null)
                : (null, null, "academy_not_found");
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, null, "pending_invitation_exists");
        }
    }

    public async Task<(string? Token, string? Email, string? Role, string? Error)> ResendAcademyInvitationAsync(
        string academyId, Guid invitationId, TimeSpan lifetime, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, null, null, "database_unavailable");
        if (!AcademyInvitationToken.IsLifetimeAllowed(lifetime))
            return (null, null, null, "invalid_invitation_lifetime");
        var token = AcademyInvitationToken.Create();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_invitations
            SET token_hash = @hash,
                expires_at = now() + @lifetime,
                status = 'pending',
                revoked_at = NULL
            WHERE id = @id AND academy_id = @academy
              AND status IN ('pending','expired')
            RETURNING email, role;
            """, connection);
        command.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        command.Parameters.AddWithValue("lifetime", lifetime);
        command.Parameters.AddWithValue("id", invitationId);
        command.Parameters.AddWithValue("academy", academyId);
        try
        {
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return (null, null, null, "invitation_not_resendable");
            return (token, reader.GetString(0), reader.GetString(1), null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, null, null, "pending_invitation_exists");
        }
    }

    public async Task<IReadOnlyList<object>> ListAcademyInvitationsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, email, role, status, expires_at, created_at, accepted_at, revoked_at
            FROM academy_invitations
            WHERE academy_id = @academy
            ORDER BY created_at DESC, id DESC;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        var result = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            result.Add(new
            {
                id = reader.GetGuid(0),
                email = reader.GetString(1),
                role = reader.GetString(2),
                status = reader.GetString(3),
                expiresAt = reader.GetDateTime(4),
                createdAt = reader.GetDateTime(5),
                acceptedAt = reader.IsDBNull(6) ? (DateTime?)null : reader.GetDateTime(6),
                revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7)
            });
        }
        return result;
    }

    public async Task<string?> RevokeAcademyInvitationAsync(
        string academyId, Guid invitationId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_invitations
            SET status = 'revoked', revoked_at = now()
            WHERE id = @id AND academy_id = @academy AND status = 'pending'
              AND expires_at > now();
            """, connection);
        command.Parameters.AddWithValue("id", invitationId);
        command.Parameters.AddWithValue("academy", academyId);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1 ? null : "invitation_not_pending";
    }

    public async Task<(string? AcademyId, string? Error)> AcceptAcademyInvitationAsync(
        Guid userId, string token, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (!AcademyInvitationToken.IsWellFormed(token)) return (null, "invalid_invitation_token");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var lookup = new NpgsqlCommand("""
            SELECT i.id, i.academy_id, i.role, i.status, i.expires_at,
                   i.normalized_email, u.normalized_email, u.email_confirmed, u.is_active
            FROM academy_invitations i
            JOIN academy_users u ON u.id = @user
            WHERE i.token_hash = @hash
            FOR UPDATE OF i;
            """, connection, transaction);
        lookup.Parameters.AddWithValue("user", userId);
        lookup.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        Guid invitationId;
        string academyId;
        string role;
        string status;
        DateTime expiresAt;
        string invitedEmail;
        string accountEmail;
        bool confirmed;
        bool active;
        await using (var reader = await lookup.ExecuteReaderAsync(cancellationToken))
        {
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "invitation_or_account_not_found");
            }
            invitationId = reader.GetGuid(0);
            academyId = reader.GetString(1);
            role = reader.GetString(2);
            status = reader.GetString(3);
            expiresAt = reader.GetDateTime(4);
            invitedEmail = reader.GetString(5);
            accountEmail = reader.GetString(6);
            confirmed = reader.GetBoolean(7);
            active = reader.GetBoolean(8);
        }
        if (!active || !confirmed || !string.Equals(invitedEmail, accountEmail, StringComparison.Ordinal))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "verified_matching_account_required");
        }
        if (status != "pending" || expiresAt <= DateTime.UtcNow)
        {
            if (status == "pending")
            {
                await using var expire = new NpgsqlCommand("""
                    UPDATE academy_invitations SET status = 'expired'
                    WHERE id = @id AND status = 'pending';
                    """, connection, transaction);
                expire.Parameters.AddWithValue("id", invitationId);
                await expire.ExecuteNonQueryAsync(cancellationToken);
                await transaction.CommitAsync(cancellationToken);
                return (null, "invitation_expired");
            }
            await transaction.RollbackAsync(cancellationToken);
            return (null, "invitation_not_usable");
        }
        await using (var membership = new NpgsqlCommand("""
            INSERT INTO academy_memberships (academy_id, user_id, role, status)
            VALUES (@academy, @user, @role, 'active')
            ON CONFLICT (academy_id, user_id) DO NOTHING;
            """, connection, transaction))
        {
            membership.Parameters.AddWithValue("academy", academyId);
            membership.Parameters.AddWithValue("user", userId);
            membership.Parameters.AddWithValue("role", role);
            if (await membership.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "membership_already_exists");
            }
        }
        await using (var consume = new NpgsqlCommand("""
            UPDATE academy_invitations SET status = 'accepted', accepted_at = now()
            WHERE id = @id AND status = 'pending';
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", invitationId);
            if (await consume.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "invitation_not_usable");
            }
        }
        await transaction.CommitAsync(cancellationToken);
        return (academyId, null);
    }

    private async Task EnsureBootstrapAdminAsync(
        string? email,
        string? password,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(email) || string.IsNullOrWhiteSpace(password))
            return;

        if (password.Length < 12 || password.Length > 256)
            throw new InvalidOperationException("Bootstrap administrator password must be 12-256 characters.");
        var normalized = NormalizeEmail(email);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var exists = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academy_users WHERE normalized_email = @email);", connection);
        exists.Parameters.AddWithValue("email", normalized);
        if ((bool)(await exists.ExecuteScalarAsync(cancellationToken) ?? false)) return;

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "super_admin", true, DateTimeOffset.UtcNow);
        var hash = _passwordHasher.HashPassword(user, password);
        await using var insert = new NpgsqlCommand("""
            INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role, email_confirmed)
            VALUES (@id, @email, @normalized, @hash, 'super_admin', true)
            ON CONFLICT (normalized_email) DO NOTHING;
            """, connection);
        insert.Parameters.AddWithValue("id", user.Id);
        insert.Parameters.AddWithValue("email", user.Email);
        insert.Parameters.AddWithValue("normalized", normalized);
        insert.Parameters.AddWithValue("hash", hash);
        await insert.ExecuteNonQueryAsync(cancellationToken);
    }

    private static string NormalizeEmail(string email) => email.Trim().ToUpperInvariant();

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}

public sealed record MediaAssetRecord(
    Guid Id, string AcademyId, string CourseId, string? LevelId, string? UnitId, string? LessonId,
    string Kind, string ContentType, string StorageKey, long SizeBytes, string Sha256, string Status);

public sealed record LessonProgressRecord(
    string State, decimal ProgressPercent, int LastPositionSeconds, DateTimeOffset UpdatedAt);

public sealed record CourseInstructorAssignmentRecord(string Email, DateTimeOffset AssignedAt);

public sealed record CourseCertificateRecord(
    Guid Id, string CertificateNumber, string AcademyId, string CourseId,
    int LessonCount, string Status, DateTimeOffset IssuedAt, DateTimeOffset? RevokedAt);

),
                expires_at timestamptz NOT NULL,
                created_at timestamptz NOT NULL DEFAULT now(),
                used_at timestamptz NULL,
                revoked_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_auth_password_reset_tokens_user
                ON auth_password_reset_tokens(user_id, created_at DESC);
            CREATE TABLE IF NOT EXISTS academies (
                id text PRIMARY KEY,
                display_name jsonb NOT NULL,
                stage text NOT NULL DEFAULT 'professional'
                    CHECK (stage IN ('basic','secondary','university','professional')),
                registration_mode text NOT NULL DEFAULT 'approval'
                    CHECK (registration_mode IN ('open','approval','invite_only')),
                status text NOT NULL DEFAULT 'draft'
                    CHECK (status IN ('draft','active','suspended','archived')),
                created_at timestamptz NOT NULL DEFAULT now()
            );
            ALTER TABLE academies ADD COLUMN IF NOT EXISTS stage text NOT NULL DEFAULT 'professional';
            ALTER TABLE academies ADD COLUMN IF NOT EXISTS registration_mode text NOT NULL DEFAULT 'approval';
            CREATE TABLE IF NOT EXISTS academy_memberships (
                academy_id text NOT NULL REFERENCES academies(id) ON DELETE CASCADE,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                role text NOT NULL CHECK (role IN ('student','instructor','academy_admin')),
                status text NOT NULL DEFAULT 'active'
                    CHECK (status IN ('pending','active','suspended','revoked')),
                joined_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (academy_id, user_id)
            );
            CREATE INDEX IF NOT EXISTS ix_academy_memberships_user
                ON academy_memberships(user_id, status);
            CREATE TABLE IF NOT EXISTS academy_course_instructors (
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                assigned_by uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
                assigned_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (academy_id, course_id, user_id),
                FOREIGN KEY (academy_id, user_id)
                    REFERENCES academy_memberships(academy_id, user_id) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS ix_academy_course_instructors_user
                ON academy_course_instructors(user_id, academy_id);
            CREATE TABLE IF NOT EXISTS academy_media_assets (
                id uuid PRIMARY KEY,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                level_id text NULL,
                unit_id text NULL,
                lesson_id text NULL,
                kind text NOT NULL CHECK (kind IN ('video','pdf')),
                original_file_name text NOT NULL,
                content_type text NOT NULL,
                storage_key text NOT NULL UNIQUE,
                size_bytes bigint NOT NULL CHECK (size_bytes > 0),
                sha256 text NOT NULL,
                status text NOT NULL DEFAULT 'ready' CHECK (status IN ('pending','ready','blocked','deleted')),
                uploaded_by uuid NOT NULL REFERENCES academy_users(id),
                created_at timestamptz NOT NULL DEFAULT now()
            );
            ALTER TABLE academy_media_assets ADD COLUMN IF NOT EXISTS unit_id text NULL;
            ALTER TABLE academy_media_assets ALTER COLUMN level_id DROP NOT NULL;
            CREATE INDEX IF NOT EXISTS ix_academy_media_assets_target
                ON academy_media_assets(academy_id, course_id, level_id, lesson_id, status);
            CREATE TABLE IF NOT EXISTS course_enrollments (
                id uuid PRIMARY KEY,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                status text NOT NULL DEFAULT 'active'
                    CHECK (status IN ('pending','active','completed','cancelled','expired')),
                enrolled_at timestamptz NOT NULL DEFAULT now(),
                completed_at timestamptz NULL,
                UNIQUE (academy_id, course_id, user_id),
                FOREIGN KEY (academy_id, user_id)
                    REFERENCES academy_memberships(academy_id, user_id) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS ix_course_enrollments_user
                ON course_enrollments(user_id, status);
            CREATE TABLE IF NOT EXISTS lesson_progress (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL REFERENCES course_enrollments(id) ON DELETE CASCADE,
                level_id text NOT NULL,
                lesson_id text NOT NULL,
                state text NOT NULL DEFAULT 'not_started'
                    CHECK (state IN ('not_started','in_progress','completed')),
                progress_percent numeric(5,2) NOT NULL DEFAULT 0
                    CHECK (progress_percent >= 0 AND progress_percent <= 100),
                last_position_seconds integer NOT NULL DEFAULT 0,
                updated_at timestamptz NOT NULL DEFAULT now(),
                UNIQUE (enrollment_id, level_id, lesson_id)
            );
            CREATE INDEX IF NOT EXISTS ix_lesson_progress_enrollment_updated
                ON lesson_progress(enrollment_id, updated_at DESC);
            CREATE TABLE IF NOT EXISTS course_certificates (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL UNIQUE REFERENCES course_enrollments(id) ON DELETE CASCADE,
                academy_id text NOT NULL,
                course_id text NOT NULL,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                certificate_number text NOT NULL UNIQUE,
                lesson_count integer NOT NULL CHECK (lesson_count > 0),
                status text NOT NULL DEFAULT 'issued' CHECK (status IN ('issued','revoked')),
                issued_at timestamptz NOT NULL DEFAULT now(),
                revoked_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_course_certificates_user
                ON course_certificates(user_id, issued_at DESC);
            CREATE TABLE IF NOT EXISTS assessment_attempts (
                id uuid PRIMARY KEY,
                enrollment_id uuid NOT NULL REFERENCES course_enrollments(id) ON DELETE CASCADE,
                assessment_id text NOT NULL,
                assessment_version integer NOT NULL,
                answers jsonb NOT NULL,
                score numeric(7,2) NULL,
                max_score numeric(7,2) NULL,
                passed boolean NULL,
                started_at timestamptz NOT NULL DEFAULT now(),
                submitted_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_assessment_attempts_enrollment
                ON assessment_attempts(enrollment_id, assessment_id, started_at DESC);
            CREATE INDEX IF NOT EXISTS ix_assessment_attempts_enrollment_submitted
                ON assessment_attempts(enrollment_id, submitted_at)
                WHERE submitted_at IS NOT NULL;
            CREATE TABLE IF NOT EXISTS academy_audit_events (
                id uuid PRIMARY KEY,
                actor_user_id uuid NULL REFERENCES academy_users(id) ON DELETE SET NULL,
                academy_id text NULL,
                action text NOT NULL,
                resource_type text NOT NULL,
                resource_id text NOT NULL,
                metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
                created_at timestamptz NOT NULL DEFAULT now()
            );
            CREATE INDEX IF NOT EXISTS ix_academy_audit_events_scope
                ON academy_audit_events(academy_id, created_at DESC);
            """;

        await using (var connection = await _dataSource.OpenConnectionAsync(cancellationToken))
        {
            await using (var command = new NpgsqlCommand(schema, connection))
                await command.ExecuteNonQueryAsync(cancellationToken);

            var migrationsDirectory = Path.Combine(AppContext.BaseDirectory, "Migrations");
            await SqlMigrationRunner.ApplyAsync(
                connection, migrationsDirectory, _logger, cancellationToken);
        }

        await EnsureBootstrapAdminAsync(
            configuration["BootstrapAdmin:Email"],
            configuration["BootstrapAdmin:Password"],
            cancellationToken);
    }

    public async Task<(AcademyUser? User, string? Error)> RegisterAsync(
        string email,
        string password,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow);
        var hash = _passwordHasher.HashPassword(user, password);
        const string sql = """
            INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role)
            VALUES (@id, @email, @normalized, @hash, 'student')
            RETURNING created_at;
            """;
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand(sql, connection);
            command.Parameters.AddWithValue("id", user.Id);
            command.Parameters.AddWithValue("email", user.Email);
            command.Parameters.AddWithValue("normalized", normalized);
            command.Parameters.AddWithValue("hash", hash);
            var created = (DateTime)(await command.ExecuteScalarAsync(cancellationToken)
                ?? DateTime.UtcNow);
            return (user with { CreatedAt = new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)) }, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "email_already_registered");
        }
    }

    public async Task<(AcademyUser? User, string? Error)> ValidateCredentialsAsync(
        string email,
        string password,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)
            || string.IsNullOrEmpty(password) || password.Length > 256)
            return (null, "invalid_credentials");
        if (_dataSource is null) return (null, "database_unavailable");
        const string sql = """
            SELECT id, email, password_hash, global_role, email_confirmed, is_active,
                   failed_login_count, lockout_until, created_at, display_name
            FROM academy_users
            WHERE normalized_email = @email
            LIMIT 1
            FOR UPDATE;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        // Serialize authentication attempts for one account. Without a row lock,
        // simultaneous valid/invalid attempts could bypass a newly-triggered lockout.
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            _passwordHasher.VerifyHashedPassword(_timingCheckUser, _timingCheckPasswordHash, password);
            return (null, "invalid_credentials");
        }

        var id = reader.GetGuid(0);
        var storedEmail = reader.GetString(1);
        var hash = reader.GetString(2);
        var role = reader.GetString(3);
        var confirmed = reader.GetBoolean(4);
        var active = reader.GetBoolean(5);
        var lockout = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
        var createdAt = reader.GetDateTime(8);
        var displayName = reader.GetString(9);
        await reader.CloseAsync();

        var user = new AcademyUser(
            id, storedEmail, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)), displayName);
        var verification = _passwordHasher.VerifyHashedPassword(user, hash, password);
        // Do not disclose whether an account is disabled or currently locked.
        if (!active || (lockout.HasValue && lockout.Value > DateTime.UtcNow))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "invalid_credentials");
        }
        if (verification == PasswordVerificationResult.Failed)
        {
            await using var failed = new NpgsqlCommand("""
                UPDATE academy_users
                SET failed_login_count = failed_login_count + 1,
                    lockout_until = CASE
                        WHEN failed_login_count + 1 >= 8 THEN now() + interval '15 minutes'
                        ELSE NULL
                    END
                WHERE id = @id;
                """, connection, transaction);
            failed.Parameters.AddWithValue("id", id);
            await failed.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, "invalid_credentials");
        }

        await using (var success = new NpgsqlCommand("""
            UPDATE academy_users
            SET failed_login_count = 0, lockout_until = NULL, last_login_at = now()
            WHERE id = @id;
            """, connection, transaction))
        {
            success.Parameters.AddWithValue("id", id);
            await success.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);

        return (user, null);
    }

    public async Task<(string? RawToken, string? Email, string? Error)> CreatePasswordResetTokenAsync(
        string email, CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, null);
        if (_dataSource is null) return (null, null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        string storedEmail;
        await using (var find = new NpgsqlCommand("""
            SELECT id, email
            FROM public.academy_users
            WHERE normalized_email = @email AND is_active = true
            FOR UPDATE;
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("email", NormalizeEmail(email));
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return (null, null, null);
            }
            userId = reader.GetGuid(0);
            storedEmail = reader.GetString(1);
        }

        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        var credential = AuthRefreshToken.Create();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.auth_password_reset_tokens
                (id, user_id, token_hash, expires_at)
            VALUES (@id, @user, @hash, @expires);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user", userId);
            insert.Parameters.AddWithValue("hash", credential.Sha256Hash);
            insert.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddMinutes(30));
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (credential.RawToken, storedEmail, null);
    }

    public async Task RevokePasswordResetTokenAsync(
        string rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE token_hash = @hash AND used_at IS NULL;
            """, connection);
        command.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<string?> ResetPasswordAsync(
        string rawToken, string newPassword, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return "invalid_reset_token";
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length < 12 || newPassword.Length > 256)
            return "password_policy";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var find = new NpgsqlCommand("""
            SELECT t.id, u.id, u.email, u.global_role, u.email_confirmed,
                   u.created_at, u.display_name
            FROM public.auth_password_reset_tokens t
            JOIN public.academy_users u ON u.id = t.user_id
            WHERE t.token_hash = @hash
              AND t.used_at IS NULL
              AND t.revoked_at IS NULL
              AND t.expires_at > now()
              AND u.is_active = true
            FOR UPDATE OF t, u;
            """, connection, transaction);
        find.Parameters.AddWithValue("hash", AuthRefreshToken.Hash(rawToken));
        await using var reader = await find.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            return "invalid_reset_token";
        }

        var tokenId = reader.GetGuid(0);
        var userId = reader.GetGuid(1);
        var email = reader.GetString(2);
        var role = reader.GetString(3);
        var confirmed = reader.GetBoolean(4);
        var created = reader.GetDateTime(5);
        var displayName = reader.GetString(6);
        await reader.CloseAsync();

        var user = new AcademyUser(
            userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)), displayName);
        var replacement = _passwordHasher.HashPassword(user, newPassword);

        await using (var update = new NpgsqlCommand("""
            UPDATE public.academy_users
            SET password_hash = @hash, failed_login_count = 0, lockout_until = NULL
            WHERE id = @user AND is_active = true;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("hash", replacement);
            update.Parameters.AddWithValue("user", userId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "account_not_found";
            }
        }

        await using (var consume = new NpgsqlCommand("""
            UPDATE public.auth_password_reset_tokens
            SET used_at = now()
            WHERE id = @id AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", tokenId);
            if (await consume.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "invalid_reset_token";
            }
        }

        // Resetting a password revokes every active session for the account.
        await using (var revoke = new NpgsqlCommand("""
            UPDATE public.auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @user AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("user", userId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<string?> ChangePasswordAsync(
        Guid userId, string currentPassword, string newPassword, CancellationToken cancellationToken)
    {
        if (string.IsNullOrEmpty(currentPassword)) return "current_password_required";
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length < 12 || newPassword.Length > 256)
            return "password_policy";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT email, password_hash, global_role, email_confirmed, created_at
            FROM academy_users WHERE id = @id AND is_active = true
            FOR UPDATE;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return "account_not_found";
        var email = reader.GetString(0);
        var hash = reader.GetString(1);
        var role = reader.GetString(2);
        var confirmed = reader.GetBoolean(3);
        var created = reader.GetDateTime(4);
        await reader.CloseAsync();

        var user = new AcademyUser(
            userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
        if (_passwordHasher.VerifyHashedPassword(user, hash, currentPassword) == PasswordVerificationResult.Failed)
            return "current_password_incorrect";

        var replacement = _passwordHasher.HashPassword(user, newPassword);
        // Re-check the account state and old hash in the write itself. This prevents
        // a concurrent password change or account deactivation from being overwritten
        // after the password was verified above.
        await using var update = new NpgsqlCommand("""
            UPDATE academy_users
            SET password_hash = @hash, failed_login_count = 0, lockout_until = NULL
            WHERE id = @id AND is_active = true AND password_hash = @current_hash;
            """, connection, transaction);
        update.Parameters.AddWithValue("hash", replacement);
        update.Parameters.AddWithValue("id", userId);
        update.Parameters.AddWithValue("current_hash", hash);
        var updated = await update.ExecuteNonQueryAsync(cancellationToken);
        if (updated != 1)
        {
            await transaction.RollbackAsync(cancellationToken);
            return "current_password_incorrect";
        }

        // A password change invalidates every refresh-token family for this account.
        await using var revoke = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE user_id = @id AND revoked_at IS NULL;
            """, connection, transaction);
        revoke.Parameters.AddWithValue("id", userId);
        await revoke.ExecuteNonQueryAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<AcademyUser?> FindByIdAsync(Guid id, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, email, global_role, email_confirmed, created_at, display_name
            FROM academy_users
            WHERE id = @id AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var created = reader.GetDateTime(4);
        return new AcademyUser(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetBoolean(3),
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)), reader.GetString(5));
    }

    public async Task<(AcademyUser? User, string? MembershipStatus, string? Error)> RegisterForAcademyAsync(
        string email, string password, string academyId, string displayName, CancellationToken cancellationToken)
    {
        var normalizedDisplayName = displayName?.Trim() ?? string.Empty;
        if (normalizedDisplayName.Length is < 1 or > 100 || normalizedDisplayName.Any(char.IsControl))
            return (null, null, "invalid_display_name");
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, null, "invalid_academy");
        if (_dataSource is null) return (null, null, "database_unavailable");
        var normalized = NormalizeEmail(email);

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            string registrationMode;
            await using (var academy = new NpgsqlCommand("""
                SELECT registration_mode FROM academies
                WHERE id = @id AND status = 'active';
                """, connection, transaction))
            {
                academy.Parameters.AddWithValue("id", academyId);
                var mode = await academy.ExecuteScalarAsync(cancellationToken);
                if (mode is not string value) return (null, null, "academy_not_found");
                registrationMode = value;
            }
            if (registrationMode == "invite_only") return (null, null, "registration_invite_only");
            var membershipStatus = registrationMode == "open" ? "active" : "pending";
            AcademyUser user;
            string? existingPasswordHash = null;

            // One identity is shared across all academies. Re-registration with the
            // same verified credentials adds a membership instead of creating a duplicate account.
            await using (var existing = new NpgsqlCommand("""
                SELECT id, email, password_hash, global_role, email_confirmed, created_at, display_name
                FROM academy_users
                WHERE normalized_email = @normalized AND is_active = true
                FOR UPDATE;
                """, connection, transaction))
            {
                existing.Parameters.AddWithValue("normalized", normalized);
                await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
                if (await reader.ReadAsync(cancellationToken))
                {
                    var created = reader.GetDateTime(5);
                    user = new AcademyUser(
                        reader.GetGuid(0),
                        reader.GetString(1),
                        reader.GetString(3),
                        reader.GetBoolean(4),
                        new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)),
                        reader.GetString(6));
                    existingPasswordHash = reader.GetString(2);
                }
                else
                {
                    user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow, normalizedDisplayName);
                }
            }

            if (existingPasswordHash is not null)
            {
                if (_passwordHasher.VerifyHashedPassword(user, existingPasswordHash, password)
                    == PasswordVerificationResult.Failed)
                    return (null, null, "invalid_credentials");

                // Existing accounts upgraded from the pre-display-name schema receive
                // the submitted name once, but an established name is never overwritten.
                if (string.IsNullOrWhiteSpace(user.DisplayName))
                {
                    await using var updateDisplayName = new NpgsqlCommand("""
                        UPDATE academy_users
                        SET display_name = @display_name
                        WHERE id = @id AND display_name = '';
                        """, connection, transaction);
                    updateDisplayName.Parameters.AddWithValue("display_name", normalizedDisplayName);
                    updateDisplayName.Parameters.AddWithValue("id", user.Id);
                    if (await updateDisplayName.ExecuteNonQueryAsync(cancellationToken) == 1)
                        user = user with { DisplayName = normalizedDisplayName };
                }
            }
            else
            {
                var hash = _passwordHasher.HashPassword(user, password);
                await using var insertUser = new NpgsqlCommand("""
                    INSERT INTO academy_users (id, email, display_name, normalized_email, password_hash, global_role)
                    VALUES (@id, @email, @display_name, @normalized, @hash, 'student');
                    """, connection, transaction);
                insertUser.Parameters.AddWithValue("id", user.Id);
                insertUser.Parameters.AddWithValue("email", user.Email);
                insertUser.Parameters.AddWithValue("display_name", normalizedDisplayName);
                insertUser.Parameters.AddWithValue("normalized", normalized);
                insertUser.Parameters.AddWithValue("hash", hash);
                await insertUser.ExecuteNonQueryAsync(cancellationToken);
            }

            await using (var membership = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                VALUES (@academy, @user, 'student', @status)
                ON CONFLICT (academy_id, user_id) DO NOTHING;
                """, connection, transaction))
            {
                membership.Parameters.AddWithValue("academy", academyId);
                membership.Parameters.AddWithValue("user", user.Id);
                membership.Parameters.AddWithValue("status", membershipStatus);
                var inserted = await membership.ExecuteNonQueryAsync(cancellationToken);
                if (inserted == 0) return (null, null, "membership_already_exists");
            }
            await transaction.CommitAsync(cancellationToken);
            return (user, membershipStatus, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "email_already_registered");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<(AcademyUser? User, string? Error)> CreateUserForAcademyAsync(
        string email, string password, string academyId, string role, string status,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, "invalid_academy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);
        if (role is not ("student" or "instructor" or "academy_admin"))
            return (null, "invalid_membership_role");
        if (status is not ("pending" or "active"))
            return (null, "invalid_membership_status");

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow);
        var passwordHash = _passwordHasher.HashPassword(user, password);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            await using (var academy = new NpgsqlCommand(
                "SELECT EXISTS (SELECT 1 FROM academies WHERE id = @id AND status = 'active');", connection, transaction))
            {
                academy.Parameters.AddWithValue("id", academyId);
                if (!(bool)(await academy.ExecuteScalarAsync(cancellationToken) ?? false))
                    return (null, "academy_not_found");
            }

            await using (var insertUser = new NpgsqlCommand("""
                INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role)
                VALUES (@id, @email, @normalized, @hash, 'student');
                """, connection, transaction))
            {
                insertUser.Parameters.AddWithValue("id", user.Id);
                insertUser.Parameters.AddWithValue("email", user.Email);
                insertUser.Parameters.AddWithValue("normalized", normalized);
                insertUser.Parameters.AddWithValue("hash", passwordHash);
                await insertUser.ExecuteNonQueryAsync(cancellationToken);
            }

            await using (var membership = new NpgsqlCommand("""
                INSERT INTO academy_memberships (academy_id, user_id, role, status)
                VALUES (@academy, @user, @role, @status);
                """, connection, transaction))
            {
                membership.Parameters.AddWithValue("academy", academyId);
                membership.Parameters.AddWithValue("user", user.Id);
                membership.Parameters.AddWithValue("role", role);
                membership.Parameters.AddWithValue("status", status);
                await membership.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
            return (user, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "email_already_registered");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<IReadOnlyList<JsonObject>> ListActiveAcademiesAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<JsonObject>();

        var academies = new List<JsonObject>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, display_name::text, stage
            FROM academies
            WHERE status = 'active'
            ORDER BY id;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            JsonNode? displayName;
            try
            {
                displayName = JsonNode.Parse(reader.GetString(1));
            }
            catch (JsonException)
            {
                displayName = new JsonObject();
            }

            academies.Add(new JsonObject
            {
                ["id"] = reader.GetString(0),
                ["displayName"] = displayName?.DeepClone(),
                ["stage"] = reader.GetString(2)
            });
        }

        return academies;
    }

    public async Task<string?> CreateAcademyAsync(
        string academyId, JsonObject displayName, string stage, string registrationMode,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!System.Text.RegularExpressions.Regex.IsMatch(academyId, "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$"))
            return "invalid_academy_id";
        if (stage is not ("basic" or "secondary" or "university" or "professional"))
            return "invalid_academic_stage";
        if (registrationMode is not ("open" or "approval" or "invite_only"))
            return "invalid_registration_mode";
        if (!displayName.Any(pair => pair.Value is JsonValue value && value.TryGetValue<string>(out var text) && !string.IsNullOrWhiteSpace(text)))
            return "academy_title_required";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academies (id, display_name, stage, registration_mode, status)
            VALUES (@id, @display_name, @stage, @registration_mode, 'active')
            ON CONFLICT (id) DO NOTHING;
            """, connection);
        command.Parameters.AddWithValue("id", academyId);
        command.Parameters.AddWithValue("stage", stage);
        command.Parameters.AddWithValue("registration_mode", registrationMode);
        command.Parameters.Add("display_name", NpgsqlDbType.Jsonb).Value = displayName.ToJsonString();
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "academy_already_exists";
    }

    public async Task<string?> AddMembershipAsync(
        string academyId, string email, string role, string status,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(academyId) || !MembershipEmailPolicy.IsValid(email))
            return "invalid_membership_identity";
        if (role is not ("student" or "instructor" or "academy_admin")) return "invalid_membership_role";
        if (status is not ("pending" or "active" or "suspended")) return "invalid_membership_status";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Serialize membership changes per academy. This prevents two concurrent
        // administrators from both removing what appears to be the last active admin.
        await using (var academyLock = new NpgsqlCommand("""
            SELECT status FROM academies WHERE id = @academy_id FOR UPDATE;
            """, connection, transaction))
        {
            academyLock.Parameters.AddWithValue("academy_id", academyId);
            var academyStatus = await academyLock.ExecuteScalarAsync(cancellationToken) as string;
            if (academyStatus != "active") return "academy_or_user_not_found";
        }

        string? currentRole = null;
        string? currentStatus = null;
        await using (var current = new NpgsqlCommand("""
            SELECT m.role, m.status
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy_id
              AND u.normalized_email = @email
              AND u.is_active = true
            FOR UPDATE OF m;
            """, connection, transaction))
        {
            current.Parameters.AddWithValue("academy_id", academyId);
            current.Parameters.AddWithValue("email", NormalizeEmail(email));
            await using var reader = await current.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                currentRole = reader.GetString(0);
                currentStatus = reader.GetString(1);
            }
        }

        if (currentRole is not null)
        {
            await using var count = new NpgsqlCommand("""
                SELECT count(*)
                FROM academy_memberships m
                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                WHERE m.academy_id = @academy_id
                  AND m.role = 'academy_admin' AND m.status = 'active';
                """, connection, transaction);
            count.Parameters.AddWithValue("academy_id", academyId);
            var activeAdmins = Convert.ToInt32(await count.ExecuteScalarAsync(cancellationToken));
            var policyError = MembershipChangePolicy.Validate(
                currentRole, currentStatus!, role, status, activeAdmins);
            if (policyError is not null) return policyError;
        }

        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_memberships (academy_id, user_id, role, status)
            SELECT @academy_id, u.id, @role, @status
            FROM academy_users u
            WHERE u.normalized_email = @email AND u.is_active = true
            ON CONFLICT (academy_id, user_id)
            DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
            """, connection, transaction);
        command.Parameters.AddWithValue("academy_id", academyId);
        command.Parameters.AddWithValue("role", role);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed != 1) return "academy_or_user_not_found";

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<IReadOnlyList<object>> ListMembershipsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.id, u.email, m.role, m.status, m.joined_at
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id
            WHERE m.academy_id = @academy_id
            ORDER BY m.joined_at, u.email;
            """, connection);
        command.Parameters.AddWithValue("academy_id", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new
            {
                userId = reader.GetGuid(0),
                email = reader.GetString(1),
                role = reader.GetString(2),
                status = reader.GetString(3),
                joinedAt = reader.GetDateTime(4)
            });
        return results;
    }

    public async Task<Guid?> CreateMediaAssetAsync(
        Guid id, string academyId, string courseId, string? levelId, string? unitId, string? lessonId,
        string kind, string originalFileName, string contentType, string storageKey,
        long sizeBytes, string sha256, Guid uploadedBy, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_media_assets
                (id, academy_id, course_id, level_id, unit_id, lesson_id, kind, original_file_name,
                 content_type, storage_key, size_bytes, sha256, status, uploaded_by)
            SELECT @id, @academy, @course, @level, @unit, @lesson, @kind, @name,
                   @content_type, @storage_key, @size, @sha, 'ready', @user
            WHERE EXISTS (
                SELECT 1 FROM academy_memberships
                WHERE academy_id = @academy AND user_id = @user
                  AND status = 'active' AND role = 'academy_admin'
            ) OR EXISTS (
                SELECT 1 FROM academy_course_instructors i
                JOIN academy_memberships m
                  ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                WHERE i.academy_id = @academy AND i.course_id = @course
                  AND i.user_id = @user AND m.status = 'active' AND m.role = 'instructor'
            ) OR EXISTS (
                SELECT 1 FROM academy_users WHERE id = @user AND global_role = 'super_admin'
            )
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.Add("level", NpgsqlDbType.Text).Value = (object?)levelId ?? DBNull.Value;
        command.Parameters.Add("unit", NpgsqlDbType.Text).Value = (object?)unitId ?? DBNull.Value;
        command.Parameters.Add("lesson", NpgsqlDbType.Text).Value = (object?)lessonId ?? DBNull.Value;
        command.Parameters.AddWithValue("kind", kind);
        command.Parameters.AddWithValue("name", Path.GetFileName(originalFileName));
        command.Parameters.AddWithValue("content_type", contentType);
        command.Parameters.AddWithValue("storage_key", storageKey);
        command.Parameters.AddWithValue("size", sizeBytes);
        command.Parameters.AddWithValue("sha", sha256);
        command.Parameters.AddWithValue("user", uploadedBy);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is Guid assetId ? assetId : null;
    }

    public async Task<MediaAssetRecord?> GetMediaAssetAsync(Guid assetId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, academy_id, course_id, level_id, unit_id, lesson_id, kind, content_type,
                   storage_key, size_bytes, sha256, status
            FROM academy_media_assets WHERE id = @id;
            """, connection);
        command.Parameters.AddWithValue("id", assetId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new MediaAssetRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
            reader.IsDBNull(3) ? null : reader.GetString(3),
            reader.IsDBNull(4) ? null : reader.GetString(4),
            reader.IsDBNull(5) ? null : reader.GetString(5),
            reader.GetString(6), reader.GetString(7), reader.GetString(8),
            reader.GetInt64(9), reader.GetString(10), reader.GetString(11));
    }

    public async Task<bool> CanAccessMediaAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT
              EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND is_active = true)
              AND EXISTS (SELECT 1 FROM academies WHERE id = @academy AND status = 'active')
              AND (
                EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND global_role = 'super_admin')
                OR EXISTS (
                  SELECT 1 FROM academy_memberships
                  WHERE user_id = @user AND academy_id = @academy
                    AND status = 'active' AND role = 'academy_admin'
                )
                OR EXISTS (
                  SELECT 1 FROM academy_course_instructors i
                  JOIN academy_memberships m
                    ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                  WHERE i.user_id = @user AND i.academy_id = @academy
                    AND i.course_id = @course AND m.status = 'active' AND m.role = 'instructor'
                )
                OR EXISTS (
                  SELECT 1 FROM course_enrollments e
                  JOIN academy_memberships m
                    ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                  WHERE e.user_id = @user AND e.academy_id = @academy
                    AND e.course_id = @course AND e.status = 'active'
                    AND m.status = 'active' AND m.role = 'student'
                )
              );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task DeleteMediaAssetAsync(Guid assetId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "DELETE FROM academy_media_assets WHERE id = @id;", connection);
        command.Parameters.AddWithValue("id", assetId);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<bool> IsInstructorAssignedAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM academy_course_instructors i
                JOIN academy_users u ON u.id = i.user_id AND u.is_active = true
                JOIN academy_memberships m
                  ON m.academy_id = i.academy_id AND m.user_id = i.user_id
                JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
                WHERE i.user_id = @user AND i.academy_id = @academy
                  AND i.course_id = @course AND m.status = 'active' AND m.role = 'instructor'
            );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<string?> AssignCourseInstructorAsync(
        string academyId, string courseId, string email, Guid assignedBy,
        CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return "invalid_instructor_email";
        if (string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || assignedBy == Guid.Empty)
            return "invalid_assignment_identity";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_course_instructors (academy_id, course_id, user_id, assigned_by)
            SELECT @academy, @course, u.id, @assigned_by
            FROM academy_users u
            JOIN academy_memberships m
              ON m.user_id = u.id AND m.academy_id = @academy
             AND m.role = 'instructor' AND m.status = 'active'
            JOIN academies a ON a.id = @academy AND a.status = 'active'
            WHERE u.normalized_email = @email AND u.is_active = true
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET assigned_by = EXCLUDED.assigned_by, assigned_at = now();
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("assigned_by", assignedBy);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "active_instructor_membership_required";
    }

    public async Task<string?> UnassignCourseInstructorAsync(
        string academyId, string courseId, string email, CancellationToken cancellationToken)
    {
        if (!MembershipEmailPolicy.IsValid(email)) return "invalid_instructor_email";
        if (string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId))
            return "invalid_assignment_identity";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            DELETE FROM academy_course_instructors i
            USING academy_users u, academies a
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND u.id = i.user_id AND u.normalized_email = @email
              AND a.id = i.academy_id AND a.status = 'active';
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed > 0 ? null : "course_instructor_assignment_not_found";
    }

    public async Task<IReadOnlyList<CourseInstructorAssignmentRecord>> ListCourseInstructorsAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseInstructorAssignmentRecord>();
        var assignments = new List<CourseInstructorAssignmentRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.email, i.assigned_at
            FROM academy_course_instructors i
            JOIN academy_users u ON u.id = i.user_id
            JOIN academy_memberships m
              ON m.academy_id = i.academy_id AND m.user_id = i.user_id
            JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND m.status = 'active' AND m.role = 'instructor'
              AND u.is_active = true
            ORDER BY lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            assignments.Add(new CourseInstructorAssignmentRecord(
                reader.GetString(0), new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(1), DateTimeKind.Utc))));
        return assignments;
    }

    public async Task<IReadOnlyList<string>> GetAssignedCourseIdsAsync(
        Guid userId, string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<string>();
        var ids = new List<string>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT i.course_id
            FROM academy_course_instructors i
            JOIN academy_users u ON u.id = i.user_id AND u.is_active = true
            JOIN academy_memberships m
              ON m.academy_id = i.academy_id AND m.user_id = i.user_id
            JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
            WHERE i.user_id = @user AND i.academy_id = @academy
              AND m.status = 'active' AND m.role = 'instructor'
            ORDER BY i.assigned_at;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken)) ids.Add(reader.GetString(0));
        return ids;
    }

    public async Task<bool> IsAcademyActiveAsync(string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academies WHERE id = @academy AND status = 'active');",
            connection);
        command.Parameters.AddWithValue("academy", academyId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }


    public async Task<string?> CreateRefreshSessionAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        var credential = AuthRefreshToken.Create();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO auth_refresh_sessions
                (id, user_id, family_id, token_hash, expires_at)
            SELECT @id, id, @family, @hash, @expires
            FROM academy_users
            WHERE id = @user AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("family", Guid.NewGuid());
        command.Parameters.AddWithValue("hash", credential.Sha256Hash);
        command.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddDays(30));
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1
            ? credential.RawToken : null;
    }

    public async Task<(AcademyUser? User, string? RefreshToken, string? Error)> RotateRefreshSessionAsync(
        string rawToken, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return (null, null, "invalid_refresh_token");
        if (_dataSource is null) return (null, null, "database_unavailable");

        var hash = AuthRefreshToken.Hash(rawToken);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var find = new NpgsqlCommand("""
            SELECT s.id, s.user_id, s.family_id, s.expires_at, s.used_at,
                   s.revoked_at, u.email, u.global_role, u.email_confirmed,
                   u.created_at, u.is_active, u.display_name
            FROM auth_refresh_sessions s
            JOIN academy_users u ON u.id = s.user_id
            WHERE s.token_hash = @hash
            -- Lock the account row as well as the session so account deactivation
            -- cannot race the active-account check and refresh-token rotation.
            FOR UPDATE OF s, u;
            """, connection, transaction);
        find.Parameters.AddWithValue("hash", hash);
        await using var reader = await find.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
        {
            await reader.CloseAsync();
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        var sessionId = reader.GetGuid(0);
        var userId = reader.GetGuid(1);
        var familyId = reader.GetGuid(2);
        var expiresAt = reader.GetDateTime(3);
        var alreadyUsed = !reader.IsDBNull(4);
        var revoked = !reader.IsDBNull(5);
        var email = reader.GetString(6);
        var role = reader.GetString(7);
        var confirmed = reader.GetBoolean(8);
        var createdAt = reader.GetDateTime(9);
        var active = reader.GetBoolean(10);
        var displayName = reader.GetString(11);
        await reader.CloseAsync();

        if (alreadyUsed)
        {
            await using var replay = new NpgsqlCommand("""
                UPDATE auth_refresh_sessions
                SET revoked_at = COALESCE(revoked_at, now())
                WHERE family_id = @family;
                """, connection, transaction);
            replay.Parameters.AddWithValue("family", familyId);
            await replay.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, null, "refresh_token_reuse_detected");
        }

        if (revoked)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        if (!active || expiresAt <= DateTime.UtcNow)
        {
            await using var revoke = new NpgsqlCommand("""
                UPDATE auth_refresh_sessions
                SET revoked_at = COALESCE(revoked_at, now())
                WHERE family_id = @family;
                """, connection, transaction);
            revoke.Parameters.AddWithValue("family", familyId);
            await revoke.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, null, "invalid_refresh_token");
        }

        var replacement = AuthRefreshToken.Create();
        await using (var rotate = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET used_at = now(), replaced_by_hash = @replacement
            WHERE id = @id AND used_at IS NULL AND revoked_at IS NULL;
            """, connection, transaction))
        {
            rotate.Parameters.AddWithValue("id", sessionId);
            rotate.Parameters.AddWithValue("replacement", replacement.Sha256Hash);
            if (await rotate.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, "invalid_refresh_token");
            }
        }

        await using (var insert = new NpgsqlCommand("""
            INSERT INTO auth_refresh_sessions
                (id, user_id, family_id, token_hash, expires_at)
            VALUES (@id, @user, @family, @hash, @expires);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user", userId);
            insert.Parameters.AddWithValue("family", familyId);
            insert.Parameters.AddWithValue("hash", replacement.Sha256Hash);
            insert.Parameters.AddWithValue("expires", DateTimeOffset.UtcNow.AddDays(30));
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        var user = new AcademyUser(userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)), displayName);
        return (user, replacement.RawToken, null);
    }

    public async Task RevokeRefreshSessionAsync(
        string? rawToken, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(rawToken) || rawToken.Length > 256)
            return;
        var hash = AuthRefreshToken.Hash(rawToken);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE auth_refresh_sessions
            SET revoked_at = COALESCE(revoked_at, now())
            WHERE family_id = (
                SELECT family_id FROM auth_refresh_sessions WHERE token_hash = @hash
            );
            """, connection);
        command.Parameters.AddWithValue("hash", hash);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<bool> IsActiveUserAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academy_users WHERE id = @user AND is_active = true);",
            connection);
        command.Parameters.AddWithValue("user", userId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<string?> GetActiveUserRoleAsync(Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(
            "SELECT global_role FROM academy_users WHERE id = @user AND is_active = true;",
            connection);
        command.Parameters.AddWithValue("user", userId);
        return await command.ExecuteScalarAsync(cancellationToken) as string;
    }

    public async Task<bool> HasAcademyRoleAsync(
        Guid userId, string academyId, string[] allowedRoles,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || allowedRoles.Length == 0) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM academy_memberships m
                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                WHERE m.user_id = @user AND m.academy_id = @academy
                  AND m.status = 'active' AND m.role = ANY(@roles)
            );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("roles", allowedRoles);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<object>> GetUserMembershipsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT academy_id, role, status, joined_at
            FROM academy_memberships
            WHERE user_id = @user
            ORDER BY joined_at;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new
            {
                academyId = reader.GetString(0),
                role = reader.GetString(1),
                status = reader.GetString(2),
                joinedAt = reader.GetDateTime(3)
            });
        return results;
    }

    public async Task<(Guid? EnrollmentId, string? Error)> CreateEnrollmentAsync(
        Guid userId, string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || string.IsNullOrWhiteSpace(academyId)
            || string.IsNullOrWhiteSpace(courseId))
            return (null, "invalid_enrollment_identity");
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
            SELECT @id, @academy, @course, m.user_id, 'active'
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @user
              AND m.status = 'active' AND m.role = 'student'
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET status = CASE
                WHEN course_enrollments.status = 'completed' THEN 'completed'
                ELSE 'active'
            END
            WHERE course_enrollments.status IN ('active', 'completed')
            RETURNING id;
            """, connection);
        var enrollmentId = Guid.NewGuid();
        command.Parameters.AddWithValue("id", enrollmentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("user", userId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is Guid id) return (id, null);

        await using var existing = new NpgsqlCommand("""
            SELECT status
            FROM course_enrollments
            WHERE academy_id = @academy AND course_id = @course AND user_id = @user;
            """, connection);
        existing.Parameters.AddWithValue("academy", academyId);
        existing.Parameters.AddWithValue("course", courseId);
        existing.Parameters.AddWithValue("user", userId);
        var existingStatus = await existing.ExecuteScalarAsync(cancellationToken) as string;
        return existingStatus is not null && !EnrollmentReactivationPolicy.CanReuse(existingStatus)
            ? (null, "enrollment_state_conflict")
            : (null, "active_student_membership_required");
    }

    public async Task<string?> SaveLessonProgressAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string levelId, string lessonId, string state, decimal progressPercent, int lastPositionSeconds,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(levelId) || string.IsNullOrWhiteSpace(lessonId))
            return "invalid_progress_identity";
        if (state is not ("not_started" or "in_progress" or "completed"))
            return "invalid_progress_state";
        if (progressPercent is < 0 or > 100 || lastPositionSeconds < 0
            || (state == "completed" && progressPercent != 100)
            || (state == "in_progress" && progressPercent >= 100)
            || (state == "not_started" && (progressPercent != 0 || lastPositionSeconds != 0)))
            return "invalid_progress_value";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO lesson_progress
                (id, enrollment_id, level_id, lesson_id, state, progress_percent, last_position_seconds)
            SELECT @id, e.id, @level, @lesson, @state, @percent, @position
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course AND e.status = 'active'
            ON CONFLICT (enrollment_id, level_id, lesson_id)
            DO UPDATE SET
                state = CASE
                    WHEN lesson_progress.state = 'completed' THEN 'completed'
                    WHEN lesson_progress.state = 'in_progress'
                         AND EXCLUDED.state = 'not_started' THEN 'in_progress'
                    ELSE EXCLUDED.state
                END,
                progress_percent = GREATEST(
                    lesson_progress.progress_percent, EXCLUDED.progress_percent),
                last_position_seconds = EXCLUDED.last_position_seconds,
                updated_at = now();
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("level", levelId);
        command.Parameters.AddWithValue("lesson", lessonId);
        command.Parameters.AddWithValue("state", state);
        command.Parameters.AddWithValue("percent", progressPercent);
        command.Parameters.AddWithValue("position", lastPositionSeconds);
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        return changed == 1 ? null : "active_enrollment_required";
    }

    public async Task<LessonProgressRecord?> GetLessonProgressAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string levelId, string lessonId, CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(levelId) || string.IsNullOrWhiteSpace(lessonId))
            return null;
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.state, p.progress_percent, p.last_position_seconds, p.updated_at
            FROM lesson_progress p
            JOIN course_enrollments e ON e.id = p.enrollment_id
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status = 'active' AND p.level_id = @level AND p.lesson_id = @lesson;
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("level", levelId);
        command.Parameters.AddWithValue("lesson", lessonId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new LessonProgressRecord(
            reader.GetString(0), reader.GetDecimal(1), reader.GetInt32(2),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(3), DateTimeKind.Utc)));
    }

    public async Task<bool> HasActiveEnrollmentAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM course_enrollments e
                JOIN academy_memberships m
                  ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
                WHERE e.id = @enrollment AND e.user_id = @user
                  AND e.academy_id = @academy AND e.course_id = @course
                  AND e.status IN ('active','completed') AND m.status = 'active' AND m.role = 'student'
            );
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<bool> HasCertificateEnrollmentAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM course_enrollments e
                JOIN academy_memberships m
                  ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
                WHERE e.id = @enrollment AND e.user_id = @user
                  AND e.academy_id = @academy AND e.course_id = @course
                  AND e.status IN ('active','completed')
                  AND m.status = 'active' AND m.role = 'student'
            );
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public async Task<IReadOnlyList<CourseLearnerProgressRecord>> ListCourseLearnerProgressAsync(
        Guid instructorId, string academyId, string courseId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseLearnerProgressRecord>();
        var results = new List<CourseLearnerProgressRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH course_enrollments_scope AS (
                SELECT id
                FROM course_enrollments
                WHERE academy_id = @academy
                  AND course_id = @course
                  AND status IN ('active', 'completed')
            ),
            learner_progress AS (
                SELECT p.enrollment_id,
                       COUNT(*) AS tracked_lessons,
                       COUNT(*) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                       COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                       MAX(p.updated_at) AS last_activity_at
                FROM lesson_progress p
                JOIN course_enrollments_scope scoped ON scoped.id = p.enrollment_id
                GROUP BY p.enrollment_id
            ),
            learner_assessments AS (
                SELECT a.enrollment_id,
                       COUNT(*) AS attempts,
                       ROUND(AVG(a.score), 2) AS average_score
                FROM assessment_attempts a
                JOIN course_enrollments_scope scoped ON scoped.id = a.enrollment_id
                WHERE a.submitted_at IS NOT NULL AND a.score IS NOT NULL
                GROUP BY a.enrollment_id
            )
            SELECT e.id, u.id, u.email, e.status, e.enrolled_at,
                   COALESCE(p.tracked_lessons, 0),
                   COALESCE(p.completed_lessons, 0),
                   COALESCE(p.average_progress, 0),
                   p.last_activity_at,
                   COALESCE(a.attempts, 0),
                   a.average_score,
                   EXISTS (
                       SELECT 1 FROM course_certificates cert
                       WHERE cert.enrollment_id = e.id AND cert.status = 'issued'
                   )
            FROM academy_course_instructors assigned
            JOIN academy_memberships instructor_membership
              ON instructor_membership.academy_id = assigned.academy_id
             AND instructor_membership.user_id = assigned.user_id
             AND instructor_membership.role = 'instructor'
             AND instructor_membership.status = 'active'
            JOIN academy_users instructor_user
              ON instructor_user.id = assigned.user_id AND instructor_user.is_active = true
            JOIN academies active_academy
              ON active_academy.id = assigned.academy_id AND active_academy.status = 'active'
            JOIN course_enrollments e
              ON e.academy_id = assigned.academy_id
             AND e.course_id = assigned.course_id
             AND e.status IN ('active', 'completed')
            JOIN academy_memberships student_membership
              ON student_membership.academy_id = e.academy_id
             AND student_membership.user_id = e.user_id
             AND student_membership.role = 'student'
             AND student_membership.status = 'active'
            JOIN academy_users u ON u.id = e.user_id AND u.is_active = true
            LEFT JOIN learner_progress p ON p.enrollment_id = e.id
            LEFT JOIN learner_assessments a ON a.enrollment_id = e.id
            WHERE assigned.user_id = @instructor
              AND assigned.academy_id = @academy
              AND assigned.course_id = @course
            ORDER BY COALESCE(p.last_activity_at, e.enrolled_at) DESC, lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("instructor", instructorId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CourseLearnerProgressRecord(
                reader.GetGuid(0),
                reader.GetGuid(1),
                reader.GetString(2),
                reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                reader.GetInt64(5),
                reader.GetInt64(6),
                reader.GetDecimal(7),
                reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                reader.GetInt64(9),
                reader.IsDBNull(10) ? null : reader.GetDecimal(10),
                reader.GetBoolean(11)));
        }
        return results;
    }

    public async Task<IReadOnlyList<CourseLearnerProgressRecord>> ListAcademyCourseLearnerProgressAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseLearnerProgressRecord>();
        var results = new List<CourseLearnerProgressRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            WITH course_enrollments_scope AS (
                SELECT id FROM course_enrollments
                WHERE academy_id = @academy AND course_id = @course
                  AND status IN ('active', 'completed')
            ),
            learner_progress AS (
                SELECT p.enrollment_id,
                       COUNT(*) AS tracked_lessons,
                       COUNT(*) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                       COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                       MAX(p.updated_at) AS last_activity_at
                FROM lesson_progress p
                JOIN course_enrollments_scope scoped ON scoped.id = p.enrollment_id
                GROUP BY p.enrollment_id
            ),
            learner_assessments AS (
                SELECT a.enrollment_id, COUNT(*) AS attempts,
                       ROUND(AVG(a.score), 2) AS average_score
                FROM assessment_attempts a
                JOIN course_enrollments_scope scoped ON scoped.id = a.enrollment_id
                WHERE a.submitted_at IS NOT NULL AND a.score IS NOT NULL
                GROUP BY a.enrollment_id
            )
            SELECT e.id, u.id, u.email, e.status, e.enrolled_at,
                   COALESCE(p.tracked_lessons, 0), COALESCE(p.completed_lessons, 0),
                   COALESCE(p.average_progress, 0), p.last_activity_at,
                   COALESCE(a.attempts, 0), a.average_score,
                   EXISTS (SELECT 1 FROM course_certificates cert
                           WHERE cert.enrollment_id = e.id AND cert.status = 'issued')
            FROM course_enrollments e
            JOIN academies academy ON academy.id = e.academy_id AND academy.status = 'active'
            JOIN academy_memberships membership
              ON membership.academy_id = e.academy_id AND membership.user_id = e.user_id
             AND membership.role = 'student' AND membership.status = 'active'
            JOIN academy_users u ON u.id = e.user_id AND u.is_active = true
            LEFT JOIN learner_progress p ON p.enrollment_id = e.id
            LEFT JOIN learner_assessments a ON a.enrollment_id = e.id
            WHERE e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active', 'completed')
            ORDER BY COALESCE(p.last_activity_at, e.enrolled_at) DESC, lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CourseLearnerProgressRecord(
                reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                reader.GetString(3),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                reader.GetInt64(5), reader.GetInt64(6), reader.GetDecimal(7),
                reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
                reader.GetInt64(9), reader.IsDBNull(10) ? null : reader.GetDecimal(10),
                reader.GetBoolean(11)));
        }
        return results;
    }

    public async Task<IReadOnlyList<object>> ListEnrollmentsAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<object>();
        var results = new List<object>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT e.id, e.academy_id, e.course_id, e.status, e.enrolled_at,
                   COUNT(p.id) AS tracked_lessons,
                   COUNT(p.id) FILTER (WHERE p.state = 'completed') AS completed_lessons,
                   COALESCE(ROUND(AVG(p.progress_percent), 2), 0) AS average_progress,
                   MAX(p.updated_at) AS last_activity_at
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            LEFT JOIN lesson_progress p ON p.enrollment_id = e.id
            WHERE e.user_id = @user
            GROUP BY e.id
            ORDER BY e.enrolled_at DESC;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new
            {
                enrollmentId = reader.GetGuid(0),
                academyId = reader.GetString(1),
                courseId = reader.GetString(2),
                status = reader.GetString(3),
                enrolledAt = reader.GetDateTime(4),
                trackedLessons = reader.GetInt64(5),
                completedLessons = reader.GetInt64(6),
                averageProgressPercent = reader.GetDecimal(7),
                lastActivityAt = reader.IsDBNull(8) ? (DateTime?)null : reader.GetDateTime(8)
            });
        }
        return results;
    }

    public async Task<(CourseCertificateRecord? Certificate, string? Error)> IssueCertificateAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        IReadOnlyCollection<(string LevelId, string LessonId)> requiredLessons,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId))
            return (null, "invalid_certificate_identity");
        if (requiredLessons is null) return (null, "course_has_invalid_published_lessons");
        if (requiredLessons.Count == 0) return (null, "course_has_no_published_lessons");
        if (requiredLessons.Any(lesson =>
            string.IsNullOrWhiteSpace(lesson.LevelId) || string.IsNullOrWhiteSpace(lesson.LessonId)))
            return (null, "course_has_invalid_published_lessons");
        if (requiredLessons.Select(lesson => (lesson.LevelId, lesson.LessonId)).Distinct().Count() != requiredLessons.Count)
            return (null, "course_has_duplicate_published_lessons");
        if (_dataSource is null) return (null, "database_unavailable");
        var requiredLessonCount = requiredLessons.Count;
        var requiredLessonsJson = System.Text.Json.JsonSerializer.Serialize(
            requiredLessons.Select(lesson => new {
                levelId = lesson.LevelId,
                lessonId = lesson.LessonId
            }));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        var certificateId = Guid.NewGuid();
        var certificateNumber = $"ACA-{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}".ToUpperInvariant();

        await using (var issue = new NpgsqlCommand("""
            INSERT INTO course_certificates
                (id, enrollment_id, academy_id, course_id, user_id, certificate_number, lesson_count)
            SELECT @id, e.id, e.academy_id, e.course_id, e.user_id, @number, @lesson_count
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active','completed')
              AND (
                  SELECT COUNT(*)
                  FROM jsonb_to_recordset(@required_lessons::jsonb)
                    AS required(level_id text, lesson_id text)
                  JOIN lesson_progress p
                    ON p.enrollment_id = e.id
                   AND p.level_id = required.level_id
                   AND p.lesson_id = required.lesson_id
                   AND p.state = 'completed'
              ) = @lesson_count
            ON CONFLICT (enrollment_id) DO NOTHING;
            """, connection, transaction))
        {
            issue.Parameters.AddWithValue("id", certificateId);
            issue.Parameters.AddWithValue("enrollment", enrollmentId);
            issue.Parameters.AddWithValue("user", userId);
            issue.Parameters.AddWithValue("academy", academyId);
            issue.Parameters.AddWithValue("course", courseId);
            issue.Parameters.AddWithValue("number", certificateNumber);
            issue.Parameters.AddWithValue("lesson_count", requiredLessonCount);
            issue.Parameters.Add("required_lessons", NpgsqlDbType.Jsonb).Value = requiredLessonsJson;
            await issue.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var completeEnrollment = new NpgsqlCommand("""
            UPDATE course_enrollments e
            SET status = 'completed', completed_at = COALESCE(completed_at, now())
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course
              AND e.status IN ('active','completed')
              AND EXISTS (
                  SELECT 1 FROM academies a
                  WHERE a.id = e.academy_id AND a.status = 'active'
              )
              AND EXISTS (
                  SELECT 1 FROM academy_memberships m
                  WHERE m.academy_id = e.academy_id
                    AND m.user_id = e.user_id
                    AND m.status = 'active' AND m.role = 'student'
              )
              AND (
                  SELECT COUNT(*)
                  FROM jsonb_to_recordset(@required_lessons::jsonb)
                    AS required(level_id text, lesson_id text)
                  JOIN lesson_progress p
                    ON p.enrollment_id = e.id
                   AND p.level_id = required.level_id
                   AND p.lesson_id = required.lesson_id
                   AND p.state = 'completed'
              ) = @lesson_count;
            """, connection, transaction))
        {
            completeEnrollment.Parameters.AddWithValue("enrollment", enrollmentId);
            completeEnrollment.Parameters.AddWithValue("user", userId);
            completeEnrollment.Parameters.AddWithValue("academy", academyId);
            completeEnrollment.Parameters.AddWithValue("course", courseId);
            completeEnrollment.Parameters.AddWithValue("lesson_count", requiredLessonCount);
            completeEnrollment.Parameters.Add("required_lessons", NpgsqlDbType.Jsonb).Value = requiredLessonsJson;
            await completeEnrollment.ExecuteNonQueryAsync(cancellationToken);
        }

        await using var lookup = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE enrollment_id = @enrollment AND user_id = @user
              AND academy_id = @academy AND course_id = @course;
            """, connection, transaction);
        lookup.Parameters.AddWithValue("enrollment", enrollmentId);
        lookup.Parameters.AddWithValue("user", userId);
        lookup.Parameters.AddWithValue("academy", academyId);
        lookup.Parameters.AddWithValue("course", courseId);
        await using var reader = await lookup.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return (null, "course_not_completed");

        var record = new CourseCertificateRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
            reader.GetInt32(4), reader.GetString(5),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)),
            reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(
                reader.GetDateTime(7), DateTimeKind.Utc)));
        await reader.CloseAsync();
        await transaction.CommitAsync(cancellationToken);
        return (record, null);
    }

    public async Task<CourseCertificateRecord?> FindCertificateByNumberAsync(
        string certificateNumber, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(certificateNumber)) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE certificate_number = @number;
            """, connection);
        command.Parameters.AddWithValue("number", certificateNumber.Trim());
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var issuedAt = reader.GetDateTime(6);
        var revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
        return new CourseCertificateRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
            reader.GetInt32(4), reader.GetString(5),
            new DateTimeOffset(DateTime.SpecifyKind(issuedAt, DateTimeKind.Utc)),
            revokedAt is null ? null : new DateTimeOffset(DateTime.SpecifyKind(
                revokedAt.Value, DateTimeKind.Utc)));
    }

    public async Task<IReadOnlyList<CourseCertificateRecord>> ListCertificatesForUserAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseCertificateRecord>();
        var certificates = new List<CourseCertificateRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, certificate_number, academy_id, course_id, lesson_count,
                   status, issued_at, revoked_at
            FROM course_certificates
            WHERE user_id = @user
            ORDER BY issued_at DESC, certificate_number;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var issuedAt = reader.GetDateTime(6);
            var revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
            certificates.Add(new CourseCertificateRecord(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetString(3),
                reader.GetInt32(4), reader.GetString(5),
                new DateTimeOffset(DateTime.SpecifyKind(issuedAt, DateTimeKind.Utc)),
                revokedAt is null ? null : new DateTimeOffset(DateTime.SpecifyKind(
                    revokedAt.Value, DateTimeKind.Utc))));
        }
        return certificates;
    }

    public async Task<Guid> RecordAssessmentAttemptAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string assessmentId, AssessmentGrade grade,
        CancellationToken cancellationToken)
    {
        if (userId == Guid.Empty || enrollmentId == Guid.Empty
            || string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(courseId)
            || string.IsNullOrWhiteSpace(assessmentId) || grade is null)
            throw new ArgumentException("Assessment submission identity and grade are required.");
        if (grade.AssessmentVersion <= 0 || grade.MaxScore <= 0
            || grade.Score < 0 || grade.Score > grade.MaxScore
            || grade.PassThresholdPercent is < 0 or > 100
            || string.IsNullOrWhiteSpace(grade.AnswersJson)
            || grade.AnswersJson.Length > 100_000)
            throw new ArgumentException("Assessment submission grade is invalid.");
        try
        {
            using var answers = System.Text.Json.JsonDocument.Parse(grade.AnswersJson);
            if (answers.RootElement.ValueKind != System.Text.Json.JsonValueKind.Object)
                throw new ArgumentException("Assessment answers must be a JSON object.");
        }
        catch (System.Text.Json.JsonException exception)
        {
            throw new ArgumentException("Assessment answers must be valid JSON.", exception);
        }
        if (_dataSource is null) throw new InvalidOperationException("Identity database is not configured.");
        var attemptId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO assessment_attempts
                (id, enrollment_id, assessment_id, assessment_version, answers, score, max_score, passed, submitted_at)
            SELECT @id, e.id, @assessment, @version, @answers, @score, @maximum, @passed, now()
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            JOIN academies a ON a.id = e.academy_id AND a.status = 'active'
            WHERE e.id = @enrollment AND e.user_id = @user
              AND e.academy_id = @academy AND e.course_id = @course AND e.status = 'active';
            """, connection);
        command.Parameters.AddWithValue("id", attemptId);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("assessment", assessmentId);
        command.Parameters.AddWithValue("version", grade.AssessmentVersion);
        command.Parameters.Add("answers", NpgsqlDbType.Jsonb).Value = grade.AnswersJson;
        command.Parameters.AddWithValue("score", grade.Score);
        command.Parameters.AddWithValue("maximum", grade.MaxScore);
        command.Parameters.AddWithValue("passed", grade.Passed);
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed != 1) throw new InvalidOperationException("Active enrollment is required to submit an assessment.");
        return attemptId;
    }

    public async Task<(Guid? OrderId, string? Status, bool Replayed, string? Error)> CreateManualCourseOrderAsync(
        Guid learnerId, string academyId, string courseId, string paymentMethod,
        string idempotencyKey, string currencyCode, long subtotalMinor, long discountMinor,
        string courseTitleJson, string courseSnapshotJson, string? evidenceReference,
        CancellationToken cancellationToken)
    {
        if (!ManualCourseOrderPersistencePolicy.IsValid(
            learnerId, academyId, courseId, paymentMethod, idempotencyKey, currencyCode,
            subtotalMinor, discountMinor, courseTitleJson, courseSnapshotJson, evidenceReference))
            return (null, null, false, "invalid_checkout_request");
        if (_dataSource is null) return (null, null, false, "database_unavailable");

        var orderId = Guid.NewGuid();
        var itemId = Guid.NewGuid();
        var reviewId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Serialize checkout attempts for the same learner in this academy. This
        // makes the pending-order check and insert one atomic decision relative
        // to another checkout request or a concurrent manual settlement.
        await using (var eligibilityLock = new NpgsqlCommand("""
            SELECT m.id
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @learner
              AND m.status = 'active' AND m.role = 'student'
            FOR UPDATE OF m, u, a;
            """, connection, transaction))
        {
            eligibilityLock.Parameters.AddWithValue("academy", academyId);
            eligibilityLock.Parameters.AddWithValue("learner", learnerId);
            if (await eligibilityLock.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "active_student_membership_required");
            }
        }

        // A learner may have only one unresolved manual order for a course.
        // Exclude the same idempotency key so a retry can still reach the replay
        // branch below and return its original order.
        await using (var pending = new NpgsqlCommand("""
            SELECT 1
            FROM marketplace_course_orders o
            WHERE o.learner_user_id = @learner AND o.academy_id = @academy
              AND o.status = 'pending_manual_review'
              AND o.idempotency_key <> @key
              AND o.course_snapshot->>'courseId' = @course
            LIMIT 1;
            """, connection, transaction))
        {
            pending.Parameters.AddWithValue("learner", learnerId);
            pending.Parameters.AddWithValue("academy", academyId);
            pending.Parameters.AddWithValue("key", idempotencyKey);
            pending.Parameters.AddWithValue("course", courseId);
            if (await pending.ExecuteScalarAsync(cancellationToken) is not null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "checkout_order_pending");
            }
        }

        await using (var create = new NpgsqlCommand("""
            INSERT INTO marketplace_course_orders
                (id, learner_user_id, academy_id, idempotency_key, currency_code,
                 subtotal_minor, discount_minor, total_minor, status, payment_method, course_snapshot)
            SELECT @id, @learner, @academy, @key, @currency,
                   @subtotal, @discount, @total, 'pending_manual_review', @method, @snapshot::jsonb
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @learner
              AND m.status = 'active' AND m.role = 'student'
              AND NOT EXISTS (
                  SELECT 1 FROM course_enrollments e
                  WHERE e.academy_id = m.academy_id AND e.course_id = @course
                    AND e.user_id = m.user_id
              )
            ON CONFLICT (learner_user_id, idempotency_key) DO NOTHING
            RETURNING id;
            """, connection, transaction))
        {
            create.Parameters.AddWithValue("id", orderId);
            create.Parameters.AddWithValue("learner", learnerId);
            create.Parameters.AddWithValue("academy", academyId);
            create.Parameters.AddWithValue("key", idempotencyKey);
            create.Parameters.AddWithValue("currency", currencyCode);
            create.Parameters.AddWithValue("subtotal", subtotalMinor);
            create.Parameters.AddWithValue("discount", discountMinor);
            create.Parameters.AddWithValue("total", subtotalMinor - discountMinor);
            create.Parameters.AddWithValue("method", paymentMethod);
            create.Parameters.Add("snapshot", NpgsqlDbType.Jsonb).Value = courseSnapshotJson;
            var inserted = await create.ExecuteScalarAsync(cancellationToken);
            if (inserted is not Guid)
            {
                await using var existing = new NpgsqlCommand("""
                    SELECT o.id, o.status, o.learner_user_id, o.academy_id,
                           o.course_snapshot->>'courseId', o.payment_method,
                           o.course_snapshot->'pricing'->>'amountMinor',
                           o.course_snapshot->'pricing'->>'discountMinor',
                           o.course_snapshot->'pricing'->>'currencyCode', r.evidence_reference,
                           o.course_snapshot::text,
                           (SELECT i.course_title::text
                            FROM marketplace_course_order_items i
                            WHERE i.order_id = o.id
                            ORDER BY i.id
                            LIMIT 1)
                    FROM marketplace_course_orders o
                    JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
                    WHERE o.learner_user_id = @learner AND o.idempotency_key = @key;
                    """, connection, transaction);
                existing.Parameters.AddWithValue("learner", learnerId);
                existing.Parameters.AddWithValue("key", idempotencyKey);
                await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
                if (!await reader.ReadAsync(cancellationToken))
                {
                    await reader.CloseAsync();
                    await using var eligibility = new NpgsqlCommand("""
                        SELECT
                            EXISTS (
                                SELECT 1 FROM academy_memberships m
                                JOIN academy_users u ON u.id = m.user_id AND u.is_active = true
                                JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                                WHERE m.academy_id = @academy AND m.user_id = @learner
                                  AND m.status = 'active' AND m.role = 'student'
                            ),
                            EXISTS (
                                SELECT 1 FROM course_enrollments e
                                WHERE e.academy_id = @academy AND e.course_id = @course
                                  AND e.user_id = @learner
                            );
                        """, connection, transaction);
                    eligibility.Parameters.AddWithValue("academy", academyId);
                    eligibility.Parameters.AddWithValue("learner", learnerId);
                    eligibility.Parameters.AddWithValue("course", courseId);
                    await using var eligibilityReader = await eligibility.ExecuteReaderAsync(cancellationToken);
                    await eligibilityReader.ReadAsync(cancellationToken);
                    var hasMembership = eligibilityReader.GetBoolean(0);
                    var alreadyEnrolled = eligibilityReader.GetBoolean(1);
                    await eligibilityReader.CloseAsync();
                    await transaction.RollbackAsync(cancellationToken);
                    return (null, null, false,
                        !hasMembership ? "active_student_membership_required"
                        : alreadyEnrolled ? "course_enrollment_exists"
                        : "checkout_order_not_created");
                }
                var existingId = reader.GetGuid(0);
                var status = reader.GetString(1);
                var sameRequest = reader.GetGuid(2) == learnerId
                    && reader.GetString(3) == academyId
                    && reader.GetString(4) == courseId
                    && reader.GetString(5) == paymentMethod
                    && reader.GetString(6) == subtotalMinor.ToString(System.Globalization.CultureInfo.InvariantCulture)
                    && reader.GetString(7) == discountMinor.ToString(System.Globalization.CultureInfo.InvariantCulture)
                    && reader.GetString(8) == currencyCode
                    && (reader.IsDBNull(9) ? null : reader.GetString(9)) == evidenceReference
                    && ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
                        reader.IsDBNull(10) ? null : reader.GetString(10),
                        reader.IsDBNull(11) ? null : reader.GetString(11),
                        courseSnapshotJson,
                        courseTitleJson);
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return sameRequest
                    ? (existingId, status, true, null)
                    : (null, null, false, "idempotency_key_conflict");
            }
        }

        await using (var item = new NpgsqlCommand("""
            INSERT INTO marketplace_course_order_items
                (id, order_id, course_id, course_title, unit_amount_minor,
                 discount_amount_minor, line_total_minor)
            VALUES (@id, @order, @course, @title::jsonb, @subtotal, @discount, @total);
            """, connection, transaction))
        {
            item.Parameters.AddWithValue("id", itemId);
            item.Parameters.AddWithValue("order", orderId);
            item.Parameters.AddWithValue("course", courseId);
            item.Parameters.Add("title", NpgsqlDbType.Jsonb).Value = courseTitleJson;
            item.Parameters.AddWithValue("subtotal", subtotalMinor);
            item.Parameters.AddWithValue("discount", discountMinor);
            item.Parameters.AddWithValue("total", subtotalMinor - discountMinor);
            await item.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var review = new NpgsqlCommand("""
            INSERT INTO marketplace_course_manual_reviews
                (id, order_id, submitted_by, method, status, evidence_reference)
            VALUES (@id, @order, @learner, @method, 'pending', @evidence);
            """, connection, transaction))
        {
            review.Parameters.AddWithValue("id", reviewId);
            review.Parameters.AddWithValue("order", orderId);
            review.Parameters.AddWithValue("learner", learnerId);
            review.Parameters.AddWithValue("method", paymentMethod);
            review.Parameters.AddWithValue("evidence",
                (object?)evidenceReference ?? DBNull.Value);
            await review.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var paymentEvent = new NpgsqlCommand("""
            INSERT INTO marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES (@id, @order, @actor, 'manual_review_requested', 'system', @details::jsonb);
            """, connection, transaction))
        {
            paymentEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            paymentEvent.Parameters.AddWithValue("order", orderId);
            paymentEvent.Parameters.AddWithValue("actor", learnerId);
            paymentEvent.Parameters.AddWithValue("details",
                System.Text.Json.JsonSerializer.Serialize(new { paymentMethod, courseId }));
            await paymentEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, 'course.checkout.manual_requested',
                    'course_order', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("resource", orderId.ToString());
            audit.Parameters.AddWithValue("metadata",
                System.Text.Json.JsonSerializer.Serialize(new { courseId, paymentMethod }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (orderId, "pending_manual_review", false, null);
    }

    public async Task<string?> ReviewManualCourseOrderAsync(
        Guid orderId, string academyId, Guid reviewerId, string decision, string? reviewerNote,
        CancellationToken cancellationToken)
    {
        if (orderId == Guid.Empty || reviewerId == Guid.Empty || string.IsNullOrWhiteSpace(academyId)
            || !ManualCourseOrderReviewPolicy.IsValid(decision, reviewerNote))
            return "invalid_manual_review";
        if (_dataSource is null) return "database_unavailable";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        string courseId;
        Guid reviewId;
        int orderItemCount;
        string? orderItemCourseId;
        await using (var read = new NpgsqlCommand("""
            SELECT o.course_snapshot->>'courseId', r.id,
                   (SELECT count(*)::int FROM marketplace_course_order_items i WHERE i.order_id = o.id),
                   (SELECT min(i.course_id) FROM marketplace_course_order_items i WHERE i.order_id = o.id)
            FROM marketplace_course_orders o
            JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            JOIN academy_users reviewer
              ON reviewer.id = @reviewer AND reviewer.is_active = true
             AND reviewer.id <> o.learner_user_id
            JOIN academy_memberships learner_membership
              ON learner_membership.academy_id = o.academy_id
             AND learner_membership.user_id = o.learner_user_id
             AND learner_membership.role = 'student'
             AND learner_membership.status = 'active'
            JOIN academy_users learner ON learner.id = learner_membership.user_id
                                      AND learner.is_active = true
            JOIN academies a ON a.id = o.academy_id AND a.status = 'active'
            WHERE o.id = @order AND o.academy_id = @academy
              AND r.status = 'pending' AND o.status = 'pending_manual_review'
              AND (
                  reviewer.global_role = 'super_admin'
                  OR EXISTS (
                      SELECT 1 FROM academy_memberships reviewer_membership
                      WHERE reviewer_membership.academy_id = o.academy_id
                        AND reviewer_membership.user_id = reviewer.id
                        AND reviewer_membership.role = 'academy_admin'
                        AND reviewer_membership.status = 'active'
                  )
              )
            FOR UPDATE OF o, r, reviewer, learner_membership, learner, a;
            """, connection, transaction))
        {
            read.Parameters.AddWithValue("reviewer", reviewerId);
            read.Parameters.AddWithValue("order", orderId);
            read.Parameters.AddWithValue("academy", academyId);
            await using var reader = await read.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(cancellationToken);
                return "order_not_reviewable_or_reviewer_forbidden";
            }
            courseId = reader.IsDBNull(0) ? string.Empty : reader.GetString(0);
            reviewId = reader.GetGuid(1);
            orderItemCount = reader.GetInt32(2);
            orderItemCourseId = reader.IsDBNull(3) ? null : reader.GetString(3);
        }

        // The active checkout API creates exactly one item per order. Refuse to
        // settle malformed or future multi-item orders until cart-wide enrollment
        // and approval are implemented atomically.
        if (!CourseOrderReviewGuard.IsSingleMatchingCourse(orderItemCount, courseId, orderItemCourseId))
        {
            await transaction.RollbackAsync(cancellationToken);
            return "order_items_invalid";
        }

        var approved = decision == "approve";
        await using (var updateReview = new NpgsqlCommand("""
            UPDATE marketplace_course_manual_reviews
            SET status = @status, reviewed_by = @reviewer, reviewed_at = now(), reviewer_note = @note
            WHERE id = @review AND status = 'pending';
            """, connection, transaction))
        {
            updateReview.Parameters.AddWithValue("status", approved ? "approved" : "rejected");
            updateReview.Parameters.AddWithValue("reviewer", reviewerId);
            updateReview.Parameters.AddWithValue("note", (object?)reviewerNote ?? DBNull.Value);
            updateReview.Parameters.AddWithValue("review", reviewId);
            if (await updateReview.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "manual_review_conflict";
            }
        }

        Guid? enrollmentId = null;
        if (approved)
        {
            await using (var markPaid = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status = 'paid', paid_at = now(), updated_at = now()
                WHERE id = @order AND status = 'pending_manual_review';
                """, connection, transaction))
            {
                markPaid.Parameters.AddWithValue("order", orderId);
                if (await markPaid.ExecuteNonQueryAsync(cancellationToken) != 1)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "manual_review_conflict";
                }
            }

            await using (var enroll = new NpgsqlCommand("""
                INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
                SELECT @id, o.academy_id, @course, o.learner_user_id, 'active'
                FROM marketplace_course_orders o
                JOIN academy_memberships m
                  ON m.academy_id = o.academy_id AND m.user_id = o.learner_user_id
                 AND m.status = 'active' AND m.role = 'student'
                JOIN academy_users u ON u.id = o.learner_user_id AND u.is_active = true
                JOIN academies a ON a.id = o.academy_id AND a.status = 'active'
                WHERE o.id = @order AND o.status = 'paid'
                ON CONFLICT (academy_id, course_id, user_id)
                DO UPDATE SET status = course_enrollments.status
                WHERE course_enrollments.status IN ('active', 'completed')
                RETURNING id;
                """, connection, transaction))
            {
                enroll.Parameters.AddWithValue("id", Guid.NewGuid());
                enroll.Parameters.AddWithValue("course", courseId);
                enroll.Parameters.AddWithValue("order", orderId);
                var result = await enroll.ExecuteScalarAsync(cancellationToken);
                if (result is not Guid id)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "enrollment_state_conflict";
                }
                enrollmentId = id;
            }

            await using (var link = new NpgsqlCommand("""
                INSERT INTO course_enrollment_payment_links (enrollment_id, order_item_id)
                SELECT @enrollment, i.id
                FROM marketplace_course_order_items i
                WHERE i.order_id = @order AND i.course_id = @course
                ON CONFLICT (enrollment_id) DO NOTHING;
                """, connection, transaction))
            {
                link.Parameters.AddWithValue("enrollment", enrollmentId.Value);
                link.Parameters.AddWithValue("order", orderId);
                link.Parameters.AddWithValue("course", courseId);
                if (await link.ExecuteNonQueryAsync(cancellationToken) != 1)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return "enrollment_payment_link_conflict";
                }
            }
        }
        else
        {
            await using var markFailed = new NpgsqlCommand("""
                UPDATE marketplace_course_orders
                SET status = 'failed', updated_at = now()
                WHERE id = @order AND status = 'pending_manual_review';
                """, connection, transaction);
            markFailed.Parameters.AddWithValue("order", orderId);
            if (await markFailed.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return "manual_review_conflict";
            }
        }

        await using (var paymentEvent = new NpgsqlCommand("""
            INSERT INTO marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES (@id, @order, @actor, @type, 'academy_admin', @details::jsonb);
            """, connection, transaction))
        {
            paymentEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            paymentEvent.Parameters.AddWithValue("order", orderId);
            paymentEvent.Parameters.AddWithValue("actor", reviewerId);
            paymentEvent.Parameters.AddWithValue("type", approved ? "manual_review_approved" : "manual_review_rejected");
            paymentEvent.Parameters.AddWithValue("details", System.Text.Json.JsonSerializer.Serialize(new
            {
                decision,
                reviewerNote,
                enrollmentId
            }));
            await paymentEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, @action, 'course_order', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("action", approved ? "course.payment.manual_approved" : "course.payment.manual_rejected");
            audit.Parameters.AddWithValue("resource", orderId.ToString());
            audit.Parameters.AddWithValue("metadata", System.Text.Json.JsonSerializer.Serialize(new { decision, enrollmentId }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<object?> GetCourseOrderAsync(
        Guid learnerId, Guid orderId, CancellationToken cancellationToken)
    {
        if (_dataSource is null || learnerId == Guid.Empty || orderId == Guid.Empty) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.academy_id, o.status, o.payment_method, o.currency_code,
                   o.subtotal_minor, o.discount_minor, o.total_minor, o.course_snapshot::text,
                   o.created_at, o.paid_at,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status
            FROM marketplace_course_orders o
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.id = @order AND o.learner_user_id = @learner;
            """, connection);
        command.Parameters.AddWithValue("order", orderId);
        command.Parameters.AddWithValue("learner", learnerId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        using var snapshotDocument = System.Text.Json.JsonDocument.Parse(reader.GetString(8));
        var courseSnapshot = snapshotDocument.RootElement.Clone();
        var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(11));
        return new
        {
            orderId = reader.GetGuid(0),
            academyId = reader.GetString(1),
            status = reader.GetString(2),
            paymentMethod = reader.GetString(3),
            currencyCode = reader.GetString(4).Trim(),
            subtotalMinor = reader.GetInt64(5),
            discountMinor = reader.GetInt64(6),
            totalMinor = reader.GetInt64(7),
            courseSnapshot,
            createdAt = reader.GetDateTime(9),
            paidAt = reader.IsDBNull(10) ? (DateTime?)null : reader.GetDateTime(10),
            items = orderItems.Items,
            courseId = orderItems.FirstCourseId,
            courseTitle = orderItems.FirstCourseTitle,
            manualReviewStatus = reader.IsDBNull(12) ? null : reader.GetString(12)
        };
    }

    public async Task<IReadOnlyList<object>> ListLearnerCourseOrdersAsync(
        Guid learnerId, int limit, int offset, CancellationToken cancellationToken)
    {
        if (_dataSource is null || learnerId == Guid.Empty) return [];
        if (limit is < 1 or > 101) throw new ArgumentOutOfRangeException(nameof(limit));
        if (offset is < 0 or > 1_000_000) throw new ArgumentOutOfRangeException(nameof(offset));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.academy_id, o.status, o.payment_method, o.currency_code,
                   o.subtotal_minor, o.discount_minor, o.total_minor, o.course_snapshot::text,
                   o.created_at, o.paid_at,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status
            FROM marketplace_course_orders o
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.learner_user_id = @learner
            ORDER BY o.created_at DESC, o.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection);
        command.Parameters.AddWithValue("learner", learnerId);
        command.Parameters.AddWithValue("limit", limit);
        command.Parameters.AddWithValue("offset", offset);

        var orders = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            using var snapshotDocument = System.Text.Json.JsonDocument.Parse(reader.GetString(8));
            var courseSnapshot = snapshotDocument.RootElement.Clone();
            var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(11));
            orders.Add(new
            {
                orderId = reader.GetGuid(0),
                academyId = reader.GetString(1),
                status = reader.GetString(2),
                paymentMethod = reader.GetString(3),
                currencyCode = reader.GetString(4).Trim(),
                subtotalMinor = reader.GetInt64(5),
                discountMinor = reader.GetInt64(6),
                totalMinor = reader.GetInt64(7),
                courseSnapshot,
                createdAt = reader.GetDateTime(9),
                paidAt = reader.IsDBNull(10) ? (DateTime?)null : reader.GetDateTime(10),
                items = orderItems.Items,
                courseId = orderItems.FirstCourseId,
                courseTitle = orderItems.FirstCourseTitle,
                manualReviewStatus = reader.IsDBNull(12) ? null : reader.GetString(12)
            });
        }
        return orders;
    }

    public async Task<IReadOnlyList<object>> ListAcademyCourseOrdersAsync(
        Guid reviewerId, string academyId, string? status, int limit, int offset,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || reviewerId == Guid.Empty || string.IsNullOrWhiteSpace(academyId))
            return [];
        if (limit is < 1 or > 101) throw new ArgumentOutOfRangeException(nameof(limit));
        if (offset is < 0 or > 1_000_000) throw new ArgumentOutOfRangeException(nameof(offset));
        var allowedStatuses = new HashSet<string>(StringComparer.Ordinal)
        {
            "pending_payment", "pending_manual_review", "paid", "failed",
            "cancelled", "partially_refunded", "refunded"
        };
        if (status is not null && !allowedStatuses.Contains(status))
            throw new ArgumentException("Unsupported order status.", nameof(status));

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT o.id, o.learner_user_id, u.email, o.status, o.payment_method,
                   o.currency_code, o.subtotal_minor, o.discount_minor, o.total_minor,
                   (
                       SELECT jsonb_agg(
                           jsonb_build_object(
                               'courseId', item.course_id,
                               'courseTitle', item.course_title
                           ) ORDER BY item.course_id
                       )::text
                       FROM marketplace_course_order_items item
                       WHERE item.order_id = o.id
                   ),
                   r.status, r.evidence_reference, o.created_at, r.created_at
            FROM marketplace_course_orders o
            JOIN academy_users u ON u.id = o.learner_user_id
            LEFT JOIN marketplace_course_manual_reviews r ON r.order_id = o.id
            WHERE o.academy_id = @academy
              AND o.learner_user_id <> @reviewer
              AND (@status IS NULL OR o.status = @status)
              AND (
                  EXISTS (
                      SELECT 1
                      FROM academy_memberships m
                      JOIN academy_users reviewer ON reviewer.id = m.user_id AND reviewer.is_active = true
                      JOIN academies a ON a.id = m.academy_id AND a.status = 'active'
                      WHERE m.academy_id = o.academy_id AND m.user_id = @reviewer
                        AND m.role = 'academy_admin' AND m.status = 'active'
                  )
                  OR EXISTS (
                      SELECT 1 FROM academy_users global_reviewer
                      WHERE global_reviewer.id = @reviewer
                        AND global_reviewer.is_active = true
                        AND global_reviewer.global_role = 'super_admin'
                  )
              )
            ORDER BY o.created_at DESC, o.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("reviewer", reviewerId);
        command.Parameters.Add("status", NpgsqlDbType.Text).Value = (object?)status ?? DBNull.Value;
        command.Parameters.AddWithValue("limit", limit);
        command.Parameters.AddWithValue("offset", offset);

        var orders = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var orderItems = CourseOrderItemsProjection.Parse(reader.GetString(9));
            orders.Add(new
            {
                orderId = reader.GetGuid(0),
                learnerId = reader.GetGuid(1),
                learnerEmail = reader.GetString(2),
                status = reader.GetString(3),
                paymentMethod = reader.GetString(4),
                currencyCode = reader.GetString(5).Trim(),
                subtotalMinor = reader.GetInt64(6),
                discountMinor = reader.GetInt64(7),
                totalMinor = reader.GetInt64(8),
                items = orderItems.Items,
                courseId = orderItems.FirstCourseId,
                courseTitle = orderItems.FirstCourseTitle,
                manualReviewStatus = reader.IsDBNull(10) ? null : reader.GetString(10),
                evidenceReference = reader.IsDBNull(11) ? null : reader.GetString(11),
                createdAt = reader.GetDateTime(12),
                reviewSubmittedAt = reader.IsDBNull(13) ? (DateTime?)null : reader.GetDateTime(13)
            });
        }
        return orders;
    }

    public async Task RecordAuditEventAsync(
        Guid? actorUserId, string? academyId, string action,
        string resourceType, string resourceId, JsonObject? metadata,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, @action, @resource_type, @resource_id, @metadata);
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("actor", (object?)actorUserId ?? DBNull.Value);
        command.Parameters.AddWithValue("academy", (object?)academyId ?? DBNull.Value);
        command.Parameters.AddWithValue("action", action);
        command.Parameters.AddWithValue("resource_type", resourceType);
        command.Parameters.AddWithValue("resource_id", resourceId);
        command.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value = metadata?.ToJsonString() ?? "{}";
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task<(Guid? Id, string? Token, string? Error)> CreateAcademyInvitationAsync(
        string academyId, string email, string role, Guid invitedBy, TimeSpan lifetime,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, null, "database_unavailable");
        if (!MembershipEmailPolicy.IsValid(email)) return (null, null, "invalid_email");
        if (role is not ("student" or "instructor" or "academy_admin")) return (null, null, "invalid_membership_role");
        if (!AcademyInvitationToken.IsLifetimeAllowed(lifetime)) return (null, null, "invalid_invitation_lifetime");
        var token = AcademyInvitationToken.Create();
        var id = Guid.NewGuid();
        var normalized = NormalizeEmail(email);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_invitations
                (id, academy_id, email, normalized_email, role, token_hash, invited_by_user_id, expires_at)
            SELECT @id, a.id, @email, @normalized, @role, @hash, @inviter, now() + @lifetime
            FROM academies a
            WHERE a.id = @academy AND a.status = 'active'
              AND EXISTS (SELECT 1 FROM academy_users u WHERE u.id = @inviter AND u.is_active = true)
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("email", email.Trim());
        command.Parameters.AddWithValue("normalized", normalized);
        command.Parameters.AddWithValue("role", role);
        command.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        command.Parameters.AddWithValue("inviter", invitedBy);
        command.Parameters.AddWithValue("lifetime", lifetime);
        try
        {
            var inserted = await command.ExecuteScalarAsync(cancellationToken);
            return inserted is Guid created
                ? (created, token, null)
                : (null, null, "academy_not_found");
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, null, "pending_invitation_exists");
        }
    }

    public async Task<(string? Token, string? Email, string? Role, string? Error)> ResendAcademyInvitationAsync(
        string academyId, Guid invitationId, TimeSpan lifetime, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, null, null, "database_unavailable");
        if (!AcademyInvitationToken.IsLifetimeAllowed(lifetime))
            return (null, null, null, "invalid_invitation_lifetime");
        var token = AcademyInvitationToken.Create();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_invitations
            SET token_hash = @hash,
                expires_at = now() + @lifetime,
                status = 'pending',
                revoked_at = NULL
            WHERE id = @id AND academy_id = @academy
              AND status IN ('pending','expired')
            RETURNING email, role;
            """, connection);
        command.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        command.Parameters.AddWithValue("lifetime", lifetime);
        command.Parameters.AddWithValue("id", invitationId);
        command.Parameters.AddWithValue("academy", academyId);
        try
        {
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return (null, null, null, "invitation_not_resendable");
            return (token, reader.GetString(0), reader.GetString(1), null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, null, null, "pending_invitation_exists");
        }
    }

    public async Task<IReadOnlyList<object>> ListAcademyInvitationsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, email, role, status, expires_at, created_at, accepted_at, revoked_at
            FROM academy_invitations
            WHERE academy_id = @academy
            ORDER BY created_at DESC, id DESC;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        var result = new List<object>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            result.Add(new
            {
                id = reader.GetGuid(0),
                email = reader.GetString(1),
                role = reader.GetString(2),
                status = reader.GetString(3),
                expiresAt = reader.GetDateTime(4),
                createdAt = reader.GetDateTime(5),
                acceptedAt = reader.IsDBNull(6) ? (DateTime?)null : reader.GetDateTime(6),
                revokedAt = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7)
            });
        }
        return result;
    }

    public async Task<string?> RevokeAcademyInvitationAsync(
        string academyId, Guid invitationId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_invitations
            SET status = 'revoked', revoked_at = now()
            WHERE id = @id AND academy_id = @academy AND status = 'pending'
              AND expires_at > now();
            """, connection);
        command.Parameters.AddWithValue("id", invitationId);
        command.Parameters.AddWithValue("academy", academyId);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1 ? null : "invitation_not_pending";
    }

    public async Task<(string? AcademyId, string? Error)> AcceptAcademyInvitationAsync(
        Guid userId, string token, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (!AcademyInvitationToken.IsWellFormed(token)) return (null, "invalid_invitation_token");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var lookup = new NpgsqlCommand("""
            SELECT i.id, i.academy_id, i.role, i.status, i.expires_at,
                   i.normalized_email, u.normalized_email, u.email_confirmed, u.is_active
            FROM academy_invitations i
            JOIN academy_users u ON u.id = @user
            WHERE i.token_hash = @hash
            FOR UPDATE OF i;
            """, connection, transaction);
        lookup.Parameters.AddWithValue("user", userId);
        lookup.Parameters.AddWithValue("hash", AcademyInvitationToken.Hash(token));
        Guid invitationId;
        string academyId;
        string role;
        string status;
        DateTime expiresAt;
        string invitedEmail;
        string accountEmail;
        bool confirmed;
        bool active;
        await using (var reader = await lookup.ExecuteReaderAsync(cancellationToken))
        {
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "invitation_or_account_not_found");
            }
            invitationId = reader.GetGuid(0);
            academyId = reader.GetString(1);
            role = reader.GetString(2);
            status = reader.GetString(3);
            expiresAt = reader.GetDateTime(4);
            invitedEmail = reader.GetString(5);
            accountEmail = reader.GetString(6);
            confirmed = reader.GetBoolean(7);
            active = reader.GetBoolean(8);
        }
        if (!active || !confirmed || !string.Equals(invitedEmail, accountEmail, StringComparison.Ordinal))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "verified_matching_account_required");
        }
        if (status != "pending" || expiresAt <= DateTime.UtcNow)
        {
            if (status == "pending")
            {
                await using var expire = new NpgsqlCommand("""
                    UPDATE academy_invitations SET status = 'expired'
                    WHERE id = @id AND status = 'pending';
                    """, connection, transaction);
                expire.Parameters.AddWithValue("id", invitationId);
                await expire.ExecuteNonQueryAsync(cancellationToken);
                await transaction.CommitAsync(cancellationToken);
                return (null, "invitation_expired");
            }
            await transaction.RollbackAsync(cancellationToken);
            return (null, "invitation_not_usable");
        }
        await using (var membership = new NpgsqlCommand("""
            INSERT INTO academy_memberships (academy_id, user_id, role, status)
            VALUES (@academy, @user, @role, 'active')
            ON CONFLICT (academy_id, user_id) DO NOTHING;
            """, connection, transaction))
        {
            membership.Parameters.AddWithValue("academy", academyId);
            membership.Parameters.AddWithValue("user", userId);
            membership.Parameters.AddWithValue("role", role);
            if (await membership.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "membership_already_exists");
            }
        }
        await using (var consume = new NpgsqlCommand("""
            UPDATE academy_invitations SET status = 'accepted', accepted_at = now()
            WHERE id = @id AND status = 'pending';
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", invitationId);
            if (await consume.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "invitation_not_usable");
            }
        }
        await transaction.CommitAsync(cancellationToken);
        return (academyId, null);
    }

    private async Task EnsureBootstrapAdminAsync(
        string? email,
        string? password,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(email) || string.IsNullOrWhiteSpace(password))
            return;

        if (password.Length < 12 || password.Length > 256)
            throw new InvalidOperationException("Bootstrap administrator password must be 12-256 characters.");
        var normalized = NormalizeEmail(email);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var exists = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM academy_users WHERE normalized_email = @email);", connection);
        exists.Parameters.AddWithValue("email", normalized);
        if ((bool)(await exists.ExecuteScalarAsync(cancellationToken) ?? false)) return;

        var user = new AcademyUser(Guid.NewGuid(), email.Trim(), "super_admin", true, DateTimeOffset.UtcNow);
        var hash = _passwordHasher.HashPassword(user, password);
        await using var insert = new NpgsqlCommand("""
            INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role, email_confirmed)
            VALUES (@id, @email, @normalized, @hash, 'super_admin', true)
            ON CONFLICT (normalized_email) DO NOTHING;
            """, connection);
        insert.Parameters.AddWithValue("id", user.Id);
        insert.Parameters.AddWithValue("email", user.Email);
        insert.Parameters.AddWithValue("normalized", normalized);
        insert.Parameters.AddWithValue("hash", hash);
        await insert.ExecuteNonQueryAsync(cancellationToken);
    }

    private static string NormalizeEmail(string email) => email.Trim().ToUpperInvariant();

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}

public sealed record MediaAssetRecord(
    Guid Id, string AcademyId, string CourseId, string? LevelId, string? UnitId, string? LessonId,
    string Kind, string ContentType, string StorageKey, long SizeBytes, string Sha256, string Status);

public sealed record LessonProgressRecord(
    string State, decimal ProgressPercent, int LastPositionSeconds, DateTimeOffset UpdatedAt);

public sealed record CourseInstructorAssignmentRecord(string Email, DateTimeOffset AssignedAt);

public sealed record CourseCertificateRecord(
    Guid Id, string CertificateNumber, string AcademyId, string CourseId,
    int LessonCount, string Status, DateTimeOffset IssuedAt, DateTimeOffset? RevokedAt);

