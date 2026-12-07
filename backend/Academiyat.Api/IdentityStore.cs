using Microsoft.AspNetCore.Identity;
using Npgsql;
using NpgsqlTypes;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public sealed record AcademyUser(
    Guid Id,
    string Email,
    string Role,
    bool EmailConfirmed,
    DateTimeOffset CreatedAt);

public sealed record InstructorAssessmentAttemptRecord(
    Guid AttemptId, string AssessmentId, int AssessmentVersion,
    decimal? Score, decimal? MaxScore, bool? Passed, DateTimeOffset SubmittedAt);

public sealed record AssessmentAttemptRecord(
    Guid AttemptId, int AssessmentVersion, decimal? Score, decimal? MaxScore, bool? Passed,
    DateTimeOffset StartedAt, DateTimeOffset? SubmittedAt);

public sealed record AuditEventRecord(
    Guid Id, Guid? ActorUserId, string? ActorEmail, string? AcademyId,
    string Action, string ResourceType, string ResourceId, string MetadataJson,
    DateTimeOffset CreatedAt);

public sealed record AuditEventPage(IReadOnlyList<AuditEventRecord> Items, long TotalCount);
public sealed record AcademyMembershipDirectoryItem(
    Guid UserId, string Email, string Role, string Status, DateTime JoinedAt);
public sealed record AcademyMembershipPage(
    IReadOnlyList<AcademyMembershipDirectoryItem> Items, long TotalCount, int Page, int PageSize);
public sealed record AcademyMembershipExportResult(
    IReadOnlyList<AcademyMembershipDirectoryItem> Items, bool Truncated);

public sealed record RefreshSessionRecord(Guid Id, Guid? AccessTokenId, DateTimeOffset CreatedAt, DateTimeOffset ExpiresAt);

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
    private readonly ILogger<IdentityStore> _logger;

    public IdentityStore(IConfiguration configuration, ILogger<IdentityStore> logger)
    {
        _logger = logger;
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
            CREATE TABLE IF NOT EXISTS academy_account_action_tokens (
                id uuid PRIMARY KEY,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                purpose text NOT NULL CHECK (purpose IN ('email_verification','password_reset')),
                token_hash text NOT NULL UNIQUE,
                created_at timestamptz NOT NULL DEFAULT now(),
                expires_at timestamptz NOT NULL,
                consumed_at timestamptz NULL
            );
            CREATE INDEX IF NOT EXISTS ix_account_action_tokens_active
                ON academy_account_action_tokens(user_id, purpose, expires_at)
                WHERE consumed_at IS NULL;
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
                kind text NOT NULL CHECK (kind IN ('video','pdf','image')),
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
            CREATE TABLE IF NOT EXISTS academy_refresh_tokens (
                id uuid PRIMARY KEY,
                user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
                token_hash text NOT NULL UNIQUE,
                family_id uuid NOT NULL,
                access_token_id uuid NULL,
                created_at timestamptz NOT NULL DEFAULT now(),
                expires_at timestamptz NOT NULL,
                revoked_at timestamptz NULL
            );
            ALTER TABLE academy_refresh_tokens
                ADD COLUMN IF NOT EXISTS family_id uuid NULL;
            UPDATE academy_refresh_tokens SET family_id = id WHERE family_id IS NULL;
            ALTER TABLE academy_refresh_tokens ALTER COLUMN family_id SET NOT NULL;
            ALTER TABLE academy_refresh_tokens
                ADD COLUMN IF NOT EXISTS access_token_id uuid NULL;
            CREATE UNIQUE INDEX IF NOT EXISTS ix_academy_refresh_tokens_access_token
                ON academy_refresh_tokens(access_token_id)
                WHERE access_token_id IS NOT NULL;
            CREATE INDEX IF NOT EXISTS ix_academy_refresh_tokens_family_active
                ON academy_refresh_tokens(family_id)
                WHERE revoked_at IS NULL;
            CREATE INDEX IF NOT EXISTS ix_academy_refresh_tokens_user_active
                ON academy_refresh_tokens(user_id, expires_at)
                WHERE revoked_at IS NULL;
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
            CREATE INDEX IF NOT EXISTS ix_academy_audit_events_created
                ON academy_audit_events(created_at DESC, id DESC);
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
        if (string.IsNullOrWhiteSpace(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);
        if (normalized.Length is < 5 or > 254 || !normalized.Contains('@'))
            return (null, "invalid_email");
        if (password.Length < 12 || password.Length > 256)
            return (null, "password_policy");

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
        if (string.IsNullOrWhiteSpace(email) || string.IsNullOrEmpty(password))
            return (null, "invalid_credentials");
        if (_dataSource is null) return (null, "database_unavailable");
        const string sql = """
            SELECT id, email, password_hash, global_role, email_confirmed, is_active,
                   failed_login_count, lockout_until, created_at
            FROM academy_users
            WHERE normalized_email = @email
            LIMIT 1;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return (null, "invalid_credentials");

        var id = reader.GetGuid(0);
        var storedEmail = reader.GetString(1);
        var hash = reader.GetString(2);
        var role = reader.GetString(3);
        var confirmed = reader.GetBoolean(4);
        var active = reader.GetBoolean(5);
        var lockout = reader.IsDBNull(7) ? (DateTime?)null : reader.GetDateTime(7);
        var createdAt = reader.GetDateTime(8);
        await reader.CloseAsync();

        if (!active) return (null, "account_disabled");
        if (lockout.HasValue && lockout.Value > DateTime.UtcNow) return (null, "account_temporarily_locked");

        var user = new AcademyUser(
            id, storedEmail, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)));
        var verification = _passwordHasher.VerifyHashedPassword(user, hash, password);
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
                """, connection);
            failed.Parameters.AddWithValue("id", id);
            await failed.ExecuteNonQueryAsync(cancellationToken);
            return (null, "invalid_credentials");
        }

        await using (var success = new NpgsqlCommand("""
            UPDATE academy_users
            SET failed_login_count = 0, lockout_until = NULL, last_login_at = now()
            WHERE id = @id;
            """, connection))
        {
            success.Parameters.AddWithValue("id", id);
            await success.ExecuteNonQueryAsync(cancellationToken);
        }

        return (user, null);
    }

    public async Task<(string? Email, string? Token)> CreateAccountActionTokenAsync(
        string email, string purpose, CancellationToken cancellationToken)
    {
        if (_dataSource is null || purpose is not ("email_verification" or "password_reset"))
            return (null, null);
        var rawBytes = RandomNumberGenerator.GetBytes(32);
        var token = Convert.ToBase64String(rawBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var tokenHash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid? userId = null;
        string? storedEmail = null;
        await using (var find = new NpgsqlCommand("""
            SELECT id, email FROM academy_users
            WHERE normalized_email = @email AND is_active = true
              AND (@purpose <> 'email_verification' OR email_confirmed = false);
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("email", NormalizeEmail(email));
            find.Parameters.AddWithValue("purpose", purpose);
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                userId = reader.GetGuid(0);
                storedEmail = reader.GetString(1);
            }
        }
        if (userId is null)
        {
            await transaction.CommitAsync(cancellationToken);
            return (null, null);
        }

        await using (var invalidate = new NpgsqlCommand("""
            UPDATE academy_account_action_tokens SET consumed_at = now()
            WHERE user_id = @user_id AND purpose = @purpose AND consumed_at IS NULL;
            """, connection, transaction))
        {
            invalidate.Parameters.AddWithValue("user_id", userId.Value);
            invalidate.Parameters.AddWithValue("purpose", purpose);
            await invalidate.ExecuteNonQueryAsync(cancellationToken);
        }
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO academy_account_action_tokens
                (id, user_id, purpose, token_hash, expires_at)
            VALUES (@id, @user_id, @purpose, @hash,
                now() + CASE WHEN @purpose = 'email_verification'
                    THEN interval '24 hours' ELSE interval '30 minutes' END);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user_id", userId.Value);
            insert.Parameters.AddWithValue("purpose", purpose);
            insert.Parameters.AddWithValue("hash", tokenHash);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
        return (storedEmail, token);
    }

    public async Task<bool> ConfirmEmailAsync(string? token, CancellationToken cancellationToken)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(token) || token.Length > 128)
            return false;
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        await using (var consume = new NpgsqlCommand("""
            UPDATE academy_account_action_tokens
            SET consumed_at = now()
            WHERE token_hash = @hash AND purpose = 'email_verification'
              AND consumed_at IS NULL AND expires_at > now()
            RETURNING user_id;
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("hash", hash);
            var result = await consume.ExecuteScalarAsync(cancellationToken);
            if (result is not Guid id) return false;
            userId = id;
        }
        await using (var update = new NpgsqlCommand("""
            UPDATE academy_users SET email_confirmed = true
            WHERE id = @id AND is_active = true;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("id", userId);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1) return false;
        }
        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @user_id, 'account.email_confirmed', 'user', @resource_id, '{}'::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("user_id", userId);
            audit.Parameters.AddWithValue("resource_id", userId.ToString());
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
        return true;
    }

    public async Task<string?> ResetPasswordWithTokenAsync(
        string? token, string newPassword, CancellationToken cancellationToken)
    {
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length < 12 || newPassword.Length > 256)
            return "password_policy";
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(token) || token.Length > 128) return "invalid_or_expired_token";
        var tokenHash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        string email;
        string role;
        bool confirmed;
        DateTime created;
        await using (var lookup = new NpgsqlCommand("""
            SELECT t.user_id, u.email, u.global_role, u.email_confirmed, u.created_at
            FROM academy_account_action_tokens t
            JOIN academy_users u ON u.id = t.user_id
            WHERE t.token_hash = @hash AND t.purpose = 'password_reset'
              AND t.consumed_at IS NULL AND t.expires_at > now() AND u.is_active = true
            FOR UPDATE OF t, u;
            """, connection, transaction))
        {
            lookup.Parameters.AddWithValue("hash", tokenHash);
            await using var reader = await lookup.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return "invalid_or_expired_token";
            userId = reader.GetGuid(0);
            email = reader.GetString(1);
            role = reader.GetString(2);
            confirmed = reader.GetBoolean(3);
            created = reader.GetDateTime(4);
        }
        var user = new AcademyUser(userId, email, role, confirmed,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
        var passwordHash = _passwordHasher.HashPassword(user, newPassword);
        await using (var update = new NpgsqlCommand("""
            UPDATE academy_users SET password_hash = @hash,
                failed_login_count = 0, lockout_until = NULL
            WHERE id = @id;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("hash", passwordHash);
            update.Parameters.AddWithValue("id", userId);
            await update.ExecuteNonQueryAsync(cancellationToken);
        }
        await using (var consume = new NpgsqlCommand("""
            UPDATE academy_account_action_tokens SET consumed_at = now()
            WHERE user_id = @id AND purpose = 'password_reset' AND consumed_at IS NULL;
            """, connection, transaction))
        {
            consume.Parameters.AddWithValue("id", userId);
            await consume.ExecuteNonQueryAsync(cancellationToken);
        }
        await using (var revokeSessions = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens SET revoked_at = now()
            WHERE user_id = @id AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revokeSessions.Parameters.AddWithValue("id", userId);
            await revokeSessions.ExecuteNonQueryAsync(cancellationToken);
        }
        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @user_id, 'account.password_reset_completed', 'user', @resource_id, '{}'::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("user_id", userId);
            audit.Parameters.AddWithValue("resource_id", userId.ToString());
            await audit.ExecuteNonQueryAsync(cancellationToken);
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
        await using var command = new NpgsqlCommand("""
            SELECT email, password_hash, global_role, email_confirmed, created_at
            FROM academy_users WHERE id = @id AND is_active = true;
            """, connection);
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
        await using var update = new NpgsqlCommand("""
            UPDATE academy_users
            SET password_hash = @hash, failed_login_count = 0, lockout_until = NULL
            WHERE id = @id;
            """, connection);
        update.Parameters.AddWithValue("hash", replacement);
        update.Parameters.AddWithValue("id", userId);
        await update.ExecuteNonQueryAsync(cancellationToken);
        return null;
    }

    public async Task<AcademyUser?> FindByIdAsync(Guid id, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT id, email, global_role, email_confirmed, created_at
            FROM academy_users
            WHERE id = @id AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", id);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var created = reader.GetDateTime(4);
        return new AcademyUser(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetBoolean(3),
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
    }

    public async Task<(AcademyUser? User, string? MembershipStatus, string? Error)> RegisterForAcademyAsync(
        string email, string password, string academyId, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(email)) return (null, null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, null, "invalid_academy");
        if (_dataSource is null) return (null, null, "database_unavailable");
        var normalized = NormalizeEmail(email);
        if (normalized.Length is < 5 or > 254 || !normalized.Contains('@'))
            return (null, null, "invalid_email");
        if (password.Length < 12 || password.Length > 256)
            return (null, null, "password_policy");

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
                SELECT id, email, password_hash, global_role, email_confirmed, created_at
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
                        new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
                    existingPasswordHash = reader.GetString(2);
                }
                else
                {
                    user = new AcademyUser(Guid.NewGuid(), email.Trim(), "student", false, DateTimeOffset.UtcNow);
                }
            }

            if (existingPasswordHash is not null)
            {
                if (_passwordHasher.VerifyHashedPassword(user, existingPasswordHash, password)
                    == PasswordVerificationResult.Failed)
                    return (null, null, "invalid_credentials");
            }
            else
            {
                var hash = _passwordHasher.HashPassword(user, password);
                await using var insertUser = new NpgsqlCommand("""
                    INSERT INTO academy_users (id, email, normalized_email, password_hash, global_role)
                    VALUES (@id, @email, @normalized, @hash, 'student');
                    """, connection, transaction);
                insertUser.Parameters.AddWithValue("id", user.Id);
                insertUser.Parameters.AddWithValue("email", user.Email);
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
        if (string.IsNullOrWhiteSpace(email)) return (null, "invalid_email");
        if (string.IsNullOrEmpty(password) || password.Length < 12 || password.Length > 256)
            return (null, "password_policy");
        if (string.IsNullOrWhiteSpace(academyId)) return (null, "invalid_academy");
        if (_dataSource is null) return (null, "database_unavailable");
        var normalized = NormalizeEmail(email);
        if (normalized.Length is < 5 or > 254 || !normalized.Contains('@'))
            return (null, "invalid_email");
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
        CancellationToken cancellationToken, Guid? actorUserId = null)
    {
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(academyId) || string.IsNullOrWhiteSpace(email))
            return "invalid_membership_identity";
        if (role is not ("student" or "instructor" or "academy_admin")) return "invalid_membership_role";
        if (status is not ("pending" or "active" or "suspended" or "revoked")) return "invalid_membership_status";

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
            JOIN academy_users u ON u.id = m.user_id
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
              AND (
                    NOT EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = u.id AND ea.academy_id = @academy)
                    OR EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = u.id AND ea.academy_id = @academy AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now()))
              )
            ON CONFLICT (academy_id, user_id)
            DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status
            WHERE academy_memberships.role IS DISTINCT FROM EXCLUDED.role
               OR academy_memberships.status IS DISTINCT FROM EXCLUDED.status;
            """, connection, transaction);
        command.Parameters.AddWithValue("academy_id", academyId);
        command.Parameters.AddWithValue("role", role);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed == 0)
        {
            await using var existing = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1
                    FROM academy_memberships m
                    JOIN academy_users u ON u.id = m.user_id
                    WHERE m.academy_id = @academy_id
                      AND u.normalized_email = @email
                      AND u.is_active = true
                );
                """, connection, transaction);
            existing.Parameters.AddWithValue("academy_id", academyId);
            existing.Parameters.AddWithValue("email", NormalizeEmail(email));
            var membershipExists = (bool)(await existing.ExecuteScalarAsync(cancellationToken) ?? false);
            if (!membershipExists) return "academy_or_user_not_found";
            await transaction.CommitAsync(cancellationToken);
            return "already_current";
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, 'academy.member_assigned', 'membership', @resource_id, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", (object?)actorUserId ?? DBNull.Value);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("resource_id", NormalizeEmail(email));
            audit.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                new JsonObject { ["role"] = role, ["status"] = status }.ToJsonString();
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public static string? ValidateMembershipDirectoryQuery(
        string? search, string? role, string? status, int page, int pageSize)
    {
        if (page < 1 || page > 1_000_000 || pageSize is < 1 or > 100)
            return "invalid_pagination";
        if (search is { Length: > 200 } || role is { Length: > 64 } || status is { Length: > 32 })
            return "invalid_filter";
        if (!string.IsNullOrWhiteSpace(role)
            && role.Trim().ToLowerInvariant() is not ("student" or "instructor" or "academy_admin"))
            return "invalid_role";
        if (!string.IsNullOrWhiteSpace(status)
            && status.Trim().ToLowerInvariant() is not ("pending" or "active" or "suspended" or "revoked"))
            return "invalid_status";
        return null;
    }

    public async Task<(AcademyMembershipPage? Page, string? Error)> ListMembershipsAsync(
        string academyId, string? search, string? role, string? status,
        int page, int pageSize, CancellationToken cancellationToken)
    {
        var validationError = ValidateMembershipDirectoryQuery(search, role, status, page, pageSize);
        if (validationError is not null) return (null, validationError);
        if (_dataSource is null) return (null, "database_unavailable");

        var normalizedSearch = string.IsNullOrWhiteSpace(search)
            ? null
            : "%" + search.Trim().Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_") + "%";
        var normalizedRole = string.IsNullOrWhiteSpace(role) ? null : role.Trim().ToLowerInvariant();
        var normalizedStatus = string.IsNullOrWhiteSpace(status) ? null : status.Trim().ToLowerInvariant();
        var offset = (long)(page - 1) * pageSize;
        const string predicate = """
            WHERE m.academy_id = @academy_id
              AND (@search IS NULL OR u.email ILIKE @search ESCAPE E'\\')
              AND (@role IS NULL OR m.role = @role)
              AND (@status IS NULL OR m.status = @status)
            """;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        long totalCount;
        await using (var count = new NpgsqlCommand(
            $"SELECT COUNT(*) FROM academy_memberships m JOIN academy_users u ON u.id = m.user_id {predicate};",
            connection))
        {
            AddDirectoryParameters(count, academyId, normalizedSearch, normalizedRole, normalizedStatus);
            totalCount = Convert.ToInt64(await count.ExecuteScalarAsync(cancellationToken));
        }

        var results = new List<AcademyMembershipDirectoryItem>();
        await using (var command = new NpgsqlCommand($"""
            SELECT u.id, u.email, m.role, m.status, m.joined_at
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id
            {predicate}
            ORDER BY m.joined_at DESC, u.email, u.id
            LIMIT @limit OFFSET @offset;
            """, connection))
        {
            AddDirectoryParameters(command, academyId, normalizedSearch, normalizedRole, normalizedStatus);
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.Add(new NpgsqlParameter("offset", NpgsqlDbType.Bigint) { Value = offset });
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
                results.Add(new AcademyMembershipDirectoryItem(
                    reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                    reader.GetString(3), reader.GetDateTime(4)));
        }
        return (new AcademyMembershipPage(results, totalCount, page, pageSize), null);
    }

    public async Task<(AcademyMembershipExportResult? Result, string? Error)> ExportMembershipsAsync(
        string academyId, string? search, string? role, string? status,
        CancellationToken cancellationToken)
    {
        var validationError = ValidateMembershipDirectoryQuery(search, role, status, 1, 25);
        if (validationError is not null) return (null, validationError);
        if (_dataSource is null) return (null, "database_unavailable");

        var normalizedSearch = string.IsNullOrWhiteSpace(search)
            ? null
            : "%" + search.Trim().Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_") + "%";
        var normalizedRole = string.IsNullOrWhiteSpace(role) ? null : role.Trim().ToLowerInvariant();
        var normalizedStatus = string.IsNullOrWhiteSpace(status) ? null : status.Trim().ToLowerInvariant();
        const string predicate = """
            WHERE m.academy_id = @academy_id
              AND (@search IS NULL OR u.email ILIKE @search ESCAPE E'\\')
              AND (@role IS NULL OR m.role = @role)
              AND (@status IS NULL OR m.status = @status)
            """;

        var results = new List<AcademyMembershipDirectoryItem>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand($"""
            SELECT u.id, u.email, m.role, m.status, m.joined_at
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id
            {predicate}
            ORDER BY m.joined_at DESC, u.email, u.id
            LIMIT 10001;
            """, connection);
        AddDirectoryParameters(command, academyId, normalizedSearch, normalizedRole, normalizedStatus);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            results.Add(new AcademyMembershipDirectoryItem(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetDateTime(4)));

        var truncated = results.Count > 10_000;
        if (truncated) results.RemoveAt(results.Count - 1);
        return (new AcademyMembershipExportResult(results, truncated), null);
    }

    private static void AddDirectoryParameters(
        NpgsqlCommand command, string academyId, string? search, string? role, string? status)
    {
        command.Parameters.AddWithValue("academy_id", academyId);
        command.Parameters.Add(new NpgsqlParameter("search", NpgsqlDbType.Text)
            { Value = (object?)search ?? DBNull.Value });
        command.Parameters.Add(new NpgsqlParameter("role", NpgsqlDbType.Text)
            { Value = (object?)role ?? DBNull.Value });
        command.Parameters.Add(new NpgsqlParameter("status", NpgsqlDbType.Text)
            { Value = (object?)status ?? DBNull.Value });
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
                AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND i.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND i.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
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
                AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND i.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND i.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
              )
              OR EXISTS (
                SELECT 1 FROM course_enrollments e
                JOIN academy_memberships m
                  ON m.academy_id = e.academy_id AND m.user_id = e.user_id
                WHERE e.user_id = @user AND e.academy_id = @academy
                  AND e.course_id = @course AND e.status = 'active'
                  AND m.status = 'active' AND m.role = 'student'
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
                WHERE i.user_id = @user AND i.academy_id = @academy
                  AND i.course_id = @course AND m.status = 'active' AND m.role = 'instructor'
AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND i.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND i.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
            );
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public static bool IsAllowedInstructorResponsibility(string responsibility) =>
        responsibility is "lead_instructor" or "co_instructor" or "teaching_assistant";

    public static bool IsEducatorRoleCompatibleWithResponsibility(string educatorRole, string responsibility) =>
        educatorRole == "teaching_assistant"
            ? responsibility == "teaching_assistant"
            : (educatorRole is "teacher" or "trainer" or "lecturer")
                && (responsibility is "lead_instructor" or "co_instructor");

    public async Task<string?> AssignCourseInstructorAsync(
        string academyId, string courseId, string email, Guid assignedBy,
        CancellationToken cancellationToken, string responsibility = "lead_instructor")
    {
        if (!IsAllowedInstructorResponsibility(responsibility))
            return "invalid_instructor_responsibility";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_course_instructors (academy_id, course_id, user_id, assigned_by, responsibility)
            SELECT @academy, @course, u.id, @assigned_by, @responsibility
            FROM academy_users u
            JOIN academy_memberships m
              ON m.user_id = u.id AND m.academy_id = @academy
             AND m.role = 'instructor' AND m.status = 'active'
            JOIN academies a ON a.id = @academy AND a.status = 'active'
            WHERE u.normalized_email = @email AND u.is_active = true
              AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = u.id AND ea.academy_id = @academy
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = u.id AND ea.academy_id = @academy
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND @responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND @responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
              )
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET responsibility = EXCLUDED.responsibility,
                          assigned_by = EXCLUDED.assigned_by,
                          assigned_at = now()
            WHERE academy_course_instructors.responsibility IS DISTINCT FROM EXCLUDED.responsibility;
            """, connection, transaction);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("assigned_by", assignedBy);
        command.Parameters.AddWithValue("email", NormalizeEmail(email));
        command.Parameters.AddWithValue("responsibility", responsibility);
        var changed = await command.ExecuteNonQueryAsync(cancellationToken);
        if (changed == 1)
        {
            await using var audit = new NpgsqlCommand("""
                INSERT INTO academy_audit_events
                    (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@id, @actor, @academy, 'course.instructor_assigned',
                     'course', @course, @metadata);
                """, connection, transaction);
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", assignedBy);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("course", courseId);
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                new System.Text.Json.Nodes.JsonObject
                {
                    ["email"] = email,
                    ["responsibility"] = responsibility
                }.ToJsonString();
            await audit.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return null;
        }

        // A repeated assignment is a successful no-op. Keep the original
        // assigned_at/assigned_by values and avoid emitting a duplicate audit event.
        await using var existingCommand = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM academy_course_instructors i
                JOIN academy_users u ON u.id = i.user_id AND u.is_active = true
                JOIN academy_memberships m
                  ON m.user_id = i.user_id AND m.academy_id = i.academy_id
                 AND m.role = 'instructor' AND m.status = 'active'
                JOIN academies a ON a.id = i.academy_id AND a.status = 'active'
                WHERE i.academy_id = @academy AND i.course_id = @course
                  AND u.normalized_email = @email
                  AND i.responsibility = @responsibility
                  AND (
                        NOT EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id)
                        OR EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND @responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer') AND @responsibility IN ('lead_instructor','co_instructor'))
                          ))
                  )
            );
            """, connection, transaction);
        existingCommand.Parameters.AddWithValue("academy", academyId);
        existingCommand.Parameters.AddWithValue("course", courseId);
        existingCommand.Parameters.AddWithValue("email", NormalizeEmail(email));
        existingCommand.Parameters.AddWithValue("responsibility", responsibility);
        var alreadyAssigned = (bool)(await existingCommand.ExecuteScalarAsync(cancellationToken) ?? false);
        if (alreadyAssigned) return "already_assigned";

        await using var mismatchCommand = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM academy_users u
                JOIN academy_memberships m
                  ON m.user_id = u.id AND m.academy_id = @academy
                 AND m.role = 'instructor' AND m.status = 'active'
                WHERE u.normalized_email = @email AND u.is_active = true
                  AND EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = u.id AND ea.academy_id = @academy
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                  )
                  AND NOT EXISTS (
                        SELECT 1 FROM educator_affiliations compatible
                        WHERE compatible.user_id = u.id AND compatible.academy_id = @academy
                          AND compatible.status = 'active'
                          AND (compatible.starts_at IS NULL OR compatible.starts_at <= now())
                          AND (compatible.ends_at IS NULL OR compatible.ends_at > now())
                          AND (
                                (compatible.role = 'teaching_assistant' AND @responsibility = 'teaching_assistant')
                                OR (compatible.role IN ('teacher','trainer','lecturer')
                                    AND @responsibility IN ('lead_instructor','co_instructor'))
                          )
                  )
            );
            """, connection, transaction);
        mismatchCommand.Parameters.AddWithValue("academy", academyId);
        mismatchCommand.Parameters.AddWithValue("email", NormalizeEmail(email));
        mismatchCommand.Parameters.AddWithValue("responsibility", responsibility);
        var responsibilityMismatch = (bool)(await mismatchCommand.ExecuteScalarAsync(cancellationToken) ?? false);
        return responsibilityMismatch ? "educator_responsibility_mismatch" : "active_instructor_membership_required";
    }

    public async Task<string?> UnassignCourseInstructorAsync(
        string academyId, string courseId, string email, Guid unassignedBy,
        CancellationToken cancellationToken)
    {
        if (unassignedBy == Guid.Empty) return "invalid_actor";
        if (_dataSource is null) return "database_unavailable";
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        string responsibility;
        await using (var command = new NpgsqlCommand("""
            DELETE FROM academy_course_instructors i
            USING academy_users u
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND u.id = i.user_id AND u.normalized_email = @email
            RETURNING i.responsibility;
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("academy", academyId);
            command.Parameters.AddWithValue("course", courseId);
            command.Parameters.AddWithValue("email", NormalizeEmail(email));
            var result = await command.ExecuteScalarAsync(cancellationToken);
            if (result is not string previousResponsibility)
                return "course_instructor_assignment_not_found";
            responsibility = previousResponsibility;
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, @academy, 'course.instructor_unassigned',
                 'course', @course, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", unassignedBy);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("course", courseId);
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                new System.Text.Json.Nodes.JsonObject
                {
                    ["email"] = email,
                    ["previousResponsibility"] = responsibility
                }.ToJsonString();
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return null;
    }

    public async Task<IReadOnlyList<CourseInstructorAssignmentRecord>> ListCourseInstructorsAsync(
        string academyId, string courseId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<CourseInstructorAssignmentRecord>();
        var assignments = new List<CourseInstructorAssignmentRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.email, i.assigned_at, i.responsibility
            FROM academy_course_instructors i
            JOIN academy_users u ON u.id = i.user_id
            JOIN academy_memberships m
              ON m.academy_id = i.academy_id AND m.user_id = i.user_id
            WHERE i.academy_id = @academy AND i.course_id = @course
              AND m.status = 'active' AND m.role = 'instructor'
              AND u.is_active = true
              AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND i.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND i.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
            ORDER BY lower(u.email);
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            assignments.Add(new CourseInstructorAssignmentRecord(
                reader.GetString(0), new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(1), DateTimeKind.Utc)),
                reader.GetString(2)));
        return assignments;
    }

    public async Task<IReadOnlyList<AcademyInstructorAssignmentOverview>> ListAcademyInstructorAssignmentsAsync(
        string academyId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return Array.Empty<AcademyInstructorAssignmentOverview>();
        var instructors = new List<AcademyInstructorAssignmentOverview>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT u.id, u.email, m.status, m.joined_at,
                   COALESCE(array_agg(i.course_id ORDER BY i.course_id)
                       FILTER (WHERE i.course_id IS NOT NULL), ARRAY[]::text[]) AS assigned_course_ids
            FROM academy_memberships m
            JOIN academy_users u ON u.id = m.user_id
            LEFT JOIN academy_course_instructors i
              ON i.academy_id = m.academy_id AND i.user_id = m.user_id
            WHERE m.academy_id = @academy
              AND m.role = 'instructor'
              AND u.is_active = true
            GROUP BY u.id, u.email, m.status, m.joined_at
            ORDER BY CASE m.status WHEN 'active' THEN 0 WHEN 'pending' THEN 1
                                   WHEN 'suspended' THEN 2 ELSE 3 END,
                     lower(u.email), u.id;
            """, connection);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            instructors.Add(new AcademyInstructorAssignmentOverview(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetDateTime(3), reader.GetFieldValue<string[]>(4)));
        return instructors;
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
            WHERE i.user_id = @user AND i.academy_id = @academy
              AND m.status = 'active' AND m.role = 'instructor'
              AND (
                    NOT EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id)
                    OR EXISTS (SELECT 1 FROM educator_affiliations ea WHERE ea.user_id = i.user_id AND ea.academy_id = i.academy_id AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND i.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND i.responsibility IN ('lead_instructor','co_instructor'))
                          ))
              )
            ORDER BY i.assigned_at;
            """, connection);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("academy", academyId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken)) ids.Add(reader.GetString(0));
        return ids;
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
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO course_enrollments (id, academy_id, course_id, user_id, status)
            SELECT @id, @academy, @course, m.user_id, 'active'
            FROM academy_memberships m
            WHERE m.academy_id = @academy AND m.user_id = @user
              AND m.status = 'active' AND m.role = 'student'
            ON CONFLICT (academy_id, course_id, user_id)
            DO UPDATE SET status = CASE
                WHEN course_enrollments.status = 'completed' THEN 'completed'
                ELSE 'active'
            END
            RETURNING id;
            """, connection);
        var enrollmentId = Guid.NewGuid();
        command.Parameters.AddWithValue("id", enrollmentId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("user", userId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is Guid id ? (id, null) : (null, "active_student_membership_required");
    }

    public async Task<string?> SaveLessonProgressAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string levelId, string lessonId, string state, decimal progressPercent, int lastPositionSeconds,
        CancellationToken cancellationToken)
    {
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
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.state, p.progress_percent, p.last_position_seconds, p.updated_at
            FROM lesson_progress p
            JOIN course_enrollments e ON e.id = p.enrollment_id
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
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

    public async Task<IReadOnlyList<InstructorAssessmentAttemptRecord>?> ListInstructorAssessmentAttemptsAsync(
        Guid instructorId, string academyId, string courseId, Guid enrollmentId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT a.id, a.assessment_id, a.assessment_version, a.score,
                   a.max_score, a.passed, a.submitted_at
            FROM academy_course_instructors assigned
            JOIN academy_memberships instructor_membership
              ON instructor_membership.academy_id = assigned.academy_id
             AND instructor_membership.user_id = assigned.user_id
             AND instructor_membership.role = 'instructor'
             AND instructor_membership.status = 'active'
            JOIN academy_users instructor_user
              ON instructor_user.id = assigned.user_id AND instructor_user.is_active = true
            JOIN course_enrollments e
              ON e.academy_id = assigned.academy_id
             AND e.course_id = assigned.course_id
             AND e.id = @enrollment
             AND e.status IN ('active', 'completed')
            JOIN academy_memberships student_membership
              ON student_membership.academy_id = e.academy_id
             AND student_membership.user_id = e.user_id
             AND student_membership.role = 'student'
             AND student_membership.status = 'active'
            JOIN academy_users student_user
              ON student_user.id = e.user_id AND student_user.is_active = true
            LEFT JOIN assessment_attempts a
              ON a.enrollment_id = e.id AND a.submitted_at IS NOT NULL
            WHERE assigned.user_id = @instructor
              AND assigned.academy_id = @academy
              AND assigned.course_id = @course
              AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = assigned.user_id AND ea.academy_id = assigned.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = assigned.user_id AND ea.academy_id = assigned.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND assigned.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND assigned.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
            ORDER BY a.submitted_at DESC
            LIMIT 200;
            """, connection);
        command.Parameters.AddWithValue("instructor", instructorId);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var attempts = new List<InstructorAssessmentAttemptRecord>();
        var learnerFound = false;
        while (await reader.ReadAsync(cancellationToken))
        {
            learnerFound = true;
            if (reader.IsDBNull(0)) continue;
            var submitted = reader.GetDateTime(6);
            attempts.Add(new InstructorAssessmentAttemptRecord(
                reader.GetGuid(0), reader.GetString(1), reader.GetInt32(2),
                reader.IsDBNull(3) ? null : reader.GetDecimal(3),
                reader.IsDBNull(4) ? null : reader.GetDecimal(4),
                reader.IsDBNull(5) ? null : reader.GetBoolean(5),
                new DateTimeOffset(DateTime.SpecifyKind(submitted, DateTimeKind.Utc))));
        }
        return learnerFound ? attempts : null;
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
                SELECT e.id
                FROM academy_course_instructors assigned
                JOIN academy_memberships instructor_membership
                  ON instructor_membership.academy_id = assigned.academy_id
                 AND instructor_membership.user_id = assigned.user_id
                 AND instructor_membership.role = 'instructor'
                 AND instructor_membership.status = 'active'
                JOIN academy_users instructor_user
                  ON instructor_user.id = assigned.user_id
                 AND instructor_user.is_active = true
                JOIN course_enrollments e
                  ON e.academy_id = assigned.academy_id
                 AND e.course_id = assigned.course_id
                 AND e.status IN ('active', 'completed')
                JOIN academy_memberships student_membership
                  ON student_membership.academy_id = e.academy_id
                 AND student_membership.user_id = e.user_id
                 AND student_membership.role = 'student'
                 AND student_membership.status = 'active'
                JOIN academy_users student_user
                  ON student_user.id = e.user_id AND student_user.is_active = true
                WHERE assigned.user_id = @instructor
                  AND assigned.academy_id = @academy
                  AND assigned.course_id = @course
                  AND (
                    NOT EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = assigned.user_id AND ea.academy_id = assigned.academy_id
                    )
                    OR EXISTS (
                        SELECT 1 FROM educator_affiliations ea
                        WHERE ea.user_id = assigned.user_id AND ea.academy_id = assigned.academy_id
                          AND ea.status = 'active'
                          AND (ea.starts_at IS NULL OR ea.starts_at <= now())
                          AND (ea.ends_at IS NULL OR ea.ends_at > now())
                          AND (
                                (ea.role = 'teaching_assistant' AND assigned.responsibility = 'teaching_assistant')
                                OR (ea.role IN ('teacher','trainer','lecturer')
                                    AND assigned.responsibility IN ('lead_instructor','co_instructor'))
                          )
                    )
                )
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
            FROM course_enrollments_scope scoped
            JOIN course_enrollments e ON e.id = scoped.id
            JOIN academy_users u ON u.id = e.user_id
            LEFT JOIN learner_progress p ON p.enrollment_id = e.id
            LEFT JOIN learner_assessments a ON a.enrollment_id = e.id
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
        if (requiredLessons.Count == 0) return (null, "course_has_no_published_lessons");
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

    public async Task<IReadOnlyList<AssessmentAttemptRecord>?> ListAssessmentAttemptsAsync(
        Guid userId, Guid enrollmentId, string assessmentId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT a.id, a.assessment_version, a.score, a.max_score, a.passed,
                   a.started_at, a.submitted_at
            FROM course_enrollments e
            JOIN academy_memberships m
              ON m.academy_id = e.academy_id AND m.user_id = e.user_id
             AND m.status = 'active' AND m.role = 'student'
            LEFT JOIN assessment_attempts a
              ON a.enrollment_id = e.id AND a.assessment_id = @assessment
            WHERE e.id = @enrollment AND e.user_id = @user AND e.status = 'active'
            ORDER BY a.submitted_at DESC NULLS LAST, a.started_at DESC
            LIMIT 100;
            """, connection);
        command.Parameters.AddWithValue("enrollment", enrollmentId);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("assessment", assessmentId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var attempts = new List<AssessmentAttemptRecord>();
        var enrollmentFound = false;
        while (await reader.ReadAsync(cancellationToken))
        {
            enrollmentFound = true;
            if (reader.IsDBNull(0)) continue;
            var started = reader.GetDateTime(5);
            var submitted = reader.IsDBNull(6) ? (DateTime?)null : reader.GetDateTime(6);
            attempts.Add(new AssessmentAttemptRecord(
                reader.GetGuid(0), reader.GetInt32(1),
                reader.IsDBNull(2) ? null : reader.GetDecimal(2),
                reader.IsDBNull(3) ? null : reader.GetDecimal(3),
                reader.IsDBNull(4) ? null : reader.GetBoolean(4),
                new DateTimeOffset(DateTime.SpecifyKind(started, DateTimeKind.Utc)),
                submitted is null ? null : new DateTimeOffset(DateTime.SpecifyKind(submitted.Value, DateTimeKind.Utc))));
        }
        return enrollmentFound ? attempts : null;
    }

    public async Task<Guid> RecordAssessmentAttemptAsync(
        Guid userId, Guid enrollmentId, string academyId, string courseId,
        string assessmentId, AssessmentGrade grade,
        CancellationToken cancellationToken)
    {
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

    public async Task<AuditEventPage> ListAuditEventsAsync(
        string? academyId, string? action, string? resourceType, string? actorEmail,
        DateTimeOffset? createdFrom, DateTimeOffset? createdTo,
        int page, int pageSize, CancellationToken cancellationToken)
    {
        if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100)
            throw new ArgumentOutOfRangeException(nameof(page), "Page must be between 1 and 1,000,000 and page size must be between 1 and 100.");
        if (action is not null && (string.IsNullOrWhiteSpace(action) || action.Length > 100))
            throw new ArgumentException("Audit action filters must contain 1-100 characters.", nameof(action));
        if (resourceType is not null && (string.IsNullOrWhiteSpace(resourceType) || resourceType.Length > 80))
            throw new ArgumentException("Audit resource type filters must contain 1-80 characters.", nameof(resourceType));
        if (actorEmail is not null && (string.IsNullOrWhiteSpace(actorEmail) || actorEmail.Length > 254))
            throw new ArgumentException("Audit actor email filters must contain 1-254 characters.", nameof(actorEmail));
        if (createdFrom.HasValue && createdTo.HasValue && createdTo.Value <= createdFrom.Value)
            throw new ArgumentException("Audit time range end must be later than its start.", nameof(createdTo));
        if (createdFrom.HasValue && createdTo.HasValue
            && createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366))
            throw new ArgumentException("Audit time range cannot exceed 366 days.", nameof(createdTo));
        if (_dataSource is null) throw new InvalidOperationException("Identity database is unavailable.");

        const string filter = """
            WHERE (@academy_id IS NULL OR academy_id = @academy_id)
              AND (@action IS NULL OR action = @action)
              AND (@resource_type IS NULL OR resource_type = @resource_type)
              AND (@actor_email IS NULL OR EXISTS (
                  SELECT 1 FROM academy_users actor
                  WHERE actor.id = actor_user_id AND lower(actor.email) = lower(@actor_email)))
              AND (@created_from IS NULL OR created_at >= @created_from)
              AND (@created_to IS NULL OR created_at < @created_to)
            """;
        var items = new List<AuditEventRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using (var count = new NpgsqlCommand($"SELECT COUNT(*) FROM academy_audit_events {filter};", connection))
        {
            count.Parameters.Add("academy_id", NpgsqlDbType.Text).Value = (object?)academyId ?? DBNull.Value;
            count.Parameters.Add("action", NpgsqlDbType.Text).Value = (object?)action ?? DBNull.Value;
            count.Parameters.Add("resource_type", NpgsqlDbType.Text).Value = (object?)resourceType ?? DBNull.Value;
            count.Parameters.Add("actor_email", NpgsqlDbType.Text).Value = (object?)actorEmail ?? DBNull.Value;
            count.Parameters.Add("created_from", NpgsqlDbType.TimestampTz).Value = (object?)createdFrom?.ToUniversalTime() ?? DBNull.Value;
            count.Parameters.Add("created_to", NpgsqlDbType.TimestampTz).Value = (object?)createdTo?.ToUniversalTime() ?? DBNull.Value;
            var scalar = await count.ExecuteScalarAsync(cancellationToken);
            var totalCount = Convert.ToInt64(scalar, System.Globalization.CultureInfo.InvariantCulture);

            const string sql = """
                SELECT e.id, e.actor_user_id, u.email, e.academy_id,
                       e.action, e.resource_type, e.resource_id, e.metadata::text,
                       e.created_at
                FROM academy_audit_events e
                LEFT JOIN academy_users u ON u.id = e.actor_user_id
                WHERE (@academy_id IS NULL OR e.academy_id = @academy_id)
                  AND (@action IS NULL OR e.action = @action)
                  AND (@resource_type IS NULL OR e.resource_type = @resource_type)
                  AND (@actor_email IS NULL OR lower(u.email) = lower(@actor_email))
                  AND (@created_from IS NULL OR e.created_at >= @created_from)
                  AND (@created_to IS NULL OR e.created_at < @created_to)
                ORDER BY e.created_at DESC, e.id DESC
                LIMIT @limit OFFSET @offset;
                """;
            await using var command = new NpgsqlCommand(sql, connection);
            command.Parameters.Add("academy_id", NpgsqlDbType.Text).Value = (object?)academyId ?? DBNull.Value;
            command.Parameters.Add("action", NpgsqlDbType.Text).Value = (object?)action ?? DBNull.Value;
            command.Parameters.Add("resource_type", NpgsqlDbType.Text).Value = (object?)resourceType ?? DBNull.Value;
            command.Parameters.Add("actor_email", NpgsqlDbType.Text).Value = (object?)actorEmail ?? DBNull.Value;
            command.Parameters.Add("created_from", NpgsqlDbType.TimestampTz).Value = (object?)createdFrom?.ToUniversalTime() ?? DBNull.Value;
            command.Parameters.Add("created_to", NpgsqlDbType.TimestampTz).Value = (object?)createdTo?.ToUniversalTime() ?? DBNull.Value;
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.AddWithValue("offset", checked((page - 1) * pageSize));
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                var actorId = reader.IsDBNull(1) ? (Guid?)null : reader.GetGuid(1);
                var createdAt = reader.GetDateTime(8);
                items.Add(new AuditEventRecord(
                    reader.GetGuid(0), actorId,
                    reader.IsDBNull(2) ? null : reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetString(3),
                    reader.GetString(4), reader.GetString(5), reader.GetString(6),
                    reader.GetString(7),
                    new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc))));
            }
            return new AuditEventPage(items, totalCount);
        }
    }


    public async Task<string> CreateRefreshTokenAsync(
        Guid userId, Guid accessTokenId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) throw new InvalidOperationException("Identity database is unavailable.");
        var token = RefreshTokenCodec.Create();
        var familyId = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            INSERT INTO academy_refresh_tokens (id, user_id, token_hash, family_id, access_token_id, expires_at)
            SELECT @id, id, @hash, @family_id, @access_token_id, now() + interval '30 days'
            FROM academy_users WHERE id = @user_id AND is_active = true;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("hash", RefreshTokenCodec.Hash(token));
        command.Parameters.AddWithValue("family_id", familyId);
        command.Parameters.AddWithValue("access_token_id", accessTokenId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
            throw new InvalidOperationException("Cannot issue a refresh token for an inactive account.");
        return token;
    }

    public async Task<(AcademyUser? User, string? RefreshToken, Guid? ReuseDetectedUserId)> RotateRefreshTokenAsync(
        string? presentedToken, Guid accessTokenId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null || !RefreshTokenCodec.IsWellFormed(presentedToken))
            return (null, null, null);

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid userId;
        Guid familyId;
        bool revoked;
        DateTime expiresAt;
        await using (var lookup = new NpgsqlCommand("""
            SELECT user_id, family_id, expires_at, revoked_at
            FROM academy_refresh_tokens
            WHERE token_hash = @hash
            FOR UPDATE;
            """, connection, transaction))
        {
            lookup.Parameters.AddWithValue("hash", RefreshTokenCodec.Hash(presentedToken!));
            await using var reader = await lookup.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken)) return (null, null, null);
            userId = reader.GetGuid(0);
            familyId = reader.GetGuid(1);
            expiresAt = reader.GetDateTime(2);
            revoked = !reader.IsDBNull(3);
        }

        if (revoked)
        {
            // A consumed token being presented again indicates possible theft or
            // a concurrent replay. Revoke only this device's refresh-token family.
            await using var revokeSessions = new NpgsqlCommand("""
                UPDATE academy_refresh_tokens SET revoked_at = now()
                WHERE family_id = @family_id AND revoked_at IS NULL;
                """, connection, transaction);
            revokeSessions.Parameters.AddWithValue("family_id", familyId);
            await revokeSessions.ExecuteNonQueryAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            return (null, null, userId);
        }

        if (expiresAt <= DateTime.UtcNow) return (null, null, null);

        await using (var revoke = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens SET revoked_at = now()
            WHERE token_hash = @hash AND revoked_at IS NULL;
            """, connection, transaction))
        {
            revoke.Parameters.AddWithValue("hash", RefreshTokenCodec.Hash(presentedToken!));
            if (await revoke.ExecuteNonQueryAsync(cancellationToken) != 1)
                return (null, null, null);
        }

        AcademyUser? user = null;
        await using (var find = new NpgsqlCommand("""
            SELECT id, email, global_role, email_confirmed, created_at
            FROM academy_users WHERE id = @id AND is_active = true;
            """, connection, transaction))
        {
            find.Parameters.AddWithValue("id", userId);
            await using var reader = await find.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                var created = reader.GetDateTime(4);
                user = new AcademyUser(reader.GetGuid(0), reader.GetString(1),
                    reader.GetString(2), reader.GetBoolean(3),
                    new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)));
            }
        }
        if (user is null) return (null, null, null);

        var replacement = RefreshTokenCodec.Create();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO academy_refresh_tokens (id, user_id, token_hash, family_id, access_token_id, expires_at)
            VALUES (@id, @user_id, @hash, @family_id, @access_token_id, now() + interval '30 days');
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("user_id", userId);
            insert.Parameters.AddWithValue("hash", RefreshTokenCodec.Hash(replacement));
            insert.Parameters.AddWithValue("family_id", familyId);
            insert.Parameters.AddWithValue("access_token_id", accessTokenId);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }
        await transaction.CommitAsync(cancellationToken);
        return (user, replacement, null);
    }

    public async Task<bool> IsAccessTokenActiveAsync(
        Guid userId, Guid accessTokenId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) return false;
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM academy_refresh_tokens
                    WHERE user_id = @user_id AND access_token_id = @access_token_id
                      AND revoked_at IS NULL AND expires_at > now()
                );
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("access_token_id", accessTokenId);
            return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
        }
        catch (NpgsqlException)
        {
            return false;
        }
        catch (TimeoutException)
        {
            return false;
        }
    }

    public async Task RevokeRefreshTokenAsync(
        Guid userId, string? presentedToken, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null || !RefreshTokenCodec.IsWellFormed(presentedToken)) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens SET revoked_at = now()
            WHERE user_id = @user_id AND token_hash = @hash AND revoked_at IS NULL;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("hash", RefreshTokenCodec.Hash(presentedToken!));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public async Task RevokeAllRefreshTokensAsync(
        Guid userId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) return;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens SET revoked_at = now()
            WHERE user_id = @user_id AND revoked_at IS NULL;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }


    public async Task<IReadOnlyList<RefreshSessionRecord>> ListActiveRefreshSessionsAsync(
        Guid userId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) return [];
        const string sql = """
            SELECT id, access_token_id, created_at, expires_at
            FROM academy_refresh_tokens
            WHERE user_id = @user_id AND revoked_at IS NULL AND expires_at > now()
            ORDER BY created_at DESC;
            """;
        var sessions = new List<RefreshSessionRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user_id", userId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var created = reader.GetDateTime(2);
            var expires = reader.GetDateTime(3);
            sessions.Add(new RefreshSessionRecord(
                reader.GetGuid(0),
                reader.IsDBNull(1) ? null : reader.GetGuid(1),
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(expires, DateTimeKind.Utc))));
        }
        return sessions;
    }

    public async Task<bool> RevokeRefreshSessionAsync(
        Guid userId, Guid sessionId, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens
            SET revoked_at = now()
            WHERE id = @id AND user_id = @user_id
              AND revoked_at IS NULL AND expires_at > now();
            """, connection);
        command.Parameters.AddWithValue("id", sessionId);
        command.Parameters.AddWithValue("user_id", userId);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1;
    }

    public async Task<int> RevokeOtherRefreshSessionsAsync(
        Guid userId, string? currentRefreshToken, CancellationToken cancellationToken = default)
    {
        if (_dataSource is null || !RefreshTokenCodec.IsWellFormed(currentRefreshToken)) return -1;
        var currentHash = RefreshTokenCodec.Hash(currentRefreshToken!);
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        Guid currentFamilyId;
        await using (var verify = new NpgsqlCommand("""
            SELECT family_id FROM academy_refresh_tokens
            WHERE user_id = @user_id AND token_hash = @hash
              AND revoked_at IS NULL AND expires_at > now();
            """, connection, transaction))
        {
            verify.Parameters.AddWithValue("user_id", userId);
            verify.Parameters.AddWithValue("hash", currentHash);
            var family = await verify.ExecuteScalarAsync(cancellationToken);
            if (family is not Guid activeFamilyId) return -1;
            currentFamilyId = activeFamilyId;
        }
        await using var revoke = new NpgsqlCommand("""
            UPDATE academy_refresh_tokens SET revoked_at = now()
            WHERE user_id = @user_id AND family_id <> @current_family_id
              AND revoked_at IS NULL AND expires_at > now();
            """, connection, transaction);
        revoke.Parameters.AddWithValue("user_id", userId);
        revoke.Parameters.AddWithValue("current_family_id", currentFamilyId);
        var count = await revoke.ExecuteNonQueryAsync(cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return count;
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
            "SELECT global_role FROM academy_users WHERE normalized_email = @email LIMIT 1;", connection);
        exists.Parameters.AddWithValue("email", normalized);
        var existingRole = await exists.ExecuteScalarAsync(cancellationToken);
        if (existingRole is string role)
        {
            if (!string.Equals(role, "super_admin", StringComparison.Ordinal))
            {
                throw new InvalidOperationException(
                    "The configured bootstrap administrator email already belongs to a non-SuperAdmin account. " +
                    "Use a dedicated unused administrator email or promote the account through an audited administrator workflow.");
            }

            // Never reset an existing SuperAdmin password during ordinary restarts.
            return;
        }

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

    public async Task<bool> CheckDatabaseReadyAsync(CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (_dataSource is null) return false;

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand("SELECT 1;", connection);
            return await command.ExecuteScalarAsync(cancellationToken) is int result
                && result == 1;
        }
        catch (NpgsqlException)
        {
            return false;
        }
        catch (TimeoutException)
        {
            return false;
        }
    }

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}

public sealed record MediaAssetRecord(
    Guid Id, string AcademyId, string CourseId, string? LevelId, string? UnitId, string? LessonId,
    string Kind, string ContentType, string StorageKey, long SizeBytes, string Sha256, string Status);

public sealed record LessonProgressRecord(
    string State, decimal ProgressPercent, int LastPositionSeconds, DateTimeOffset UpdatedAt);

public sealed record CourseInstructorAssignmentRecord(string Email, DateTimeOffset AssignedAt, string Responsibility);

public sealed record AcademyInstructorAssignmentOverview(
    Guid UserId, string Email, string MembershipStatus, DateTime JoinedAt,
    IReadOnlyList<string> AssignedCourseIds);

public sealed record CourseCertificateRecord(
    Guid Id, string CertificateNumber, string AcademyId, string CourseId,
    int LessonCount, string Status, DateTimeOffset IssuedAt, DateTimeOffset? RevokedAt);

