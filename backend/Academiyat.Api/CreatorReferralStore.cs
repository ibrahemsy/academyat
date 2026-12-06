using System.Security.Cryptography;
using Npgsql;

namespace Academiyat.Api;

public sealed record CreatorReferralCodeRecord(
    Guid Id, string Code, string LandingPath, string Status,
    DateTimeOffset CreatedAt, long AttributionCount);

public sealed class CreatorReferralStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public bool IsAvailable => _dataSource is not null;

    public CreatorReferralStore(IConfiguration configuration)
    {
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

    public static bool IsValidReferralCode(string? code) =>
        code is { Length: 32 }
        && code.All(Uri.IsHexDigit);

    public static bool TryNormalizeLandingPath(
        string? value, string creatorSlug, out string landingPath)
    {
        var expectedSlug = Uri.EscapeDataString(creatorSlug);
        landingPath = "/creator/" + expectedSlug;
        if (string.IsNullOrWhiteSpace(value)) return true;

        var candidate = value.Trim();
        if (candidate.Length > 256
            || !candidate.StartsWith("/creator/", StringComparison.Ordinal)
            || candidate.Contains('%')
            || candidate.Contains('\\')
            || candidate.Contains('?')
            || candidate.Contains('#')
            || candidate.Any(char.IsControl))
            return false;

        // Only allow the creator's own profile or its public courses page.
        // Exact segment matching avoids encoded/double-encoded traversal,
        // duplicate separators and redirects into unrelated application routes.
        var segments = candidate.Split('/', StringSplitOptions.None);
        if (segments.Length is not (3 or 4)
            || segments[0].Length != 0
            || segments[1] != "creator"
            || !string.Equals(segments[2], expectedSlug, StringComparison.Ordinal)
            || (segments.Length == 4 && segments[3] != "courses"))
            return false;

        landingPath = candidate;
        return true;
    }

    public async Task<(CreatorReferralCodeRecord? Code, string? Error)> CreateAsync(
        Guid userId, string? requestedLandingPath, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);

        Guid workspaceId;
        string slug;
        await using (var workspace = new NpgsqlCommand("""
            SELECT id, public_slug
            FROM creator_workspaces
            WHERE user_id = @user_id AND status = 'active'
            LIMIT 1;
            """, connection))
        {
            workspace.Parameters.AddWithValue("user_id", userId);
            await using var reader = await workspace.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "active_creator_workspace_required");
            workspaceId = reader.GetGuid(0);
            slug = reader.GetString(1);
        }

        if (!TryNormalizeLandingPath(requestedLandingPath, slug, out var landingPath))
            return (null, "invalid_referral_landing_path");

        for (var attempt = 0; attempt < 5; attempt++)
        {
            var code = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
            try
            {
                await using var command = new NpgsqlCommand("""
                    INSERT INTO creator_referral_codes (
                        id, creator_profile_id, code, landing_path, status, created_at)
                    VALUES (@id, @workspace_id, @code, @landing_path, 'active', now())
                    RETURNING id, code, landing_path, status, created_at;
                    """, connection);
                command.Parameters.AddWithValue("id", Guid.NewGuid());
                command.Parameters.AddWithValue("workspace_id", workspaceId);
                command.Parameters.AddWithValue("code", code);
                command.Parameters.AddWithValue("landing_path", landingPath);
                await using var reader = await command.ExecuteReaderAsync(ct);
                if (!await reader.ReadAsync(ct)) return (null, "referral_code_create_failed");
                return (new CreatorReferralCodeRecord(
                    reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                    reader.GetString(3), new DateTimeOffset(
                        DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)), 0), null);
            }
            catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                // Random code collision: generate a new code and retry.
            }
        }

        return (null, "referral_code_create_failed");
    }

    public async Task<IReadOnlyList<CreatorReferralCodeRecord>> ListAsync(
        Guid userId, CancellationToken ct)
    {
        if (_dataSource is null) return Array.Empty<CreatorReferralCodeRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT rc.id, rc.code, rc.landing_path, rc.status, rc.created_at,
                   COUNT(ra.id)::bigint AS attribution_count
            FROM creator_referral_codes rc
            JOIN creator_workspaces w ON w.id = rc.creator_profile_id
            LEFT JOIN creator_referral_attributions ra ON ra.referral_code_id = rc.id
            WHERE w.user_id = @user_id
            GROUP BY rc.id, rc.code, rc.landing_path, rc.status, rc.created_at
            ORDER BY rc.created_at DESC, rc.id
            LIMIT 100;
            """, connection);
        command.Parameters.AddWithValue("user_id", userId);
        var result = new List<CreatorReferralCodeRecord>();
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
        {
            result.Add(new CreatorReferralCodeRecord(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), new DateTimeOffset(
                    DateTime.SpecifyKind(reader.GetDateTime(4), DateTimeKind.Utc)),
                reader.GetInt64(5)));
        }
        return result;
    }

    public async Task<string?> UpdateStatusAsync(
        Guid userId, Guid codeId, string status, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (status is not ("active" or "paused" or "revoked"))
            return "invalid_referral_code_status";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE creator_referral_codes rc
            SET status = @status
            FROM creator_workspaces w
            WHERE rc.creator_profile_id = w.id
              AND w.user_id = @user_id
              AND rc.id = @code_id
              AND rc.status <> 'revoked'
              AND (@status <> 'active' OR rc.status IN ('active', 'paused'));
            """, connection);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("user_id", userId);
        command.Parameters.AddWithValue("code_id", codeId);
        return await command.ExecuteNonQueryAsync(ct) == 1
            ? null
            : "referral_code_not_found_or_terminal";
    }

    public async Task<string?> AttributeFirstTouchAsync(
        Guid learnerUserId, string code, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (!IsValidReferralCode(code))
            return "invalid_referral_code";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            INSERT INTO creator_referral_attributions (
                id, referral_code_id, learner_user_id, attributed_at,
                attribution_model, expires_at, created_at)
            SELECT @id, rc.id, @learner_id, now(),
                   'first_touch', now() + interval '90 days', now()
            FROM creator_referral_codes rc
            JOIN creator_workspaces w ON w.id = rc.creator_profile_id
            WHERE rc.code = @code
              AND rc.status = 'active'
              AND w.status = 'active'
              AND w.user_id <> @learner_id
            ON CONFLICT (learner_user_id, attribution_model) DO NOTHING
            RETURNING id;
            """, connection);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("learner_id", learnerUserId);
        command.Parameters.AddWithValue("code", code.ToLowerInvariant());
        var result = await command.ExecuteScalarAsync(ct);
        if (result is Guid) return null;

        await using var existing = new NpgsqlCommand("""
            SELECT 1
            FROM creator_referral_attributions
            WHERE learner_user_id = @learner_id
              AND attribution_model = 'first_touch'
            LIMIT 1;
            """, connection);
        existing.Parameters.AddWithValue("learner_id", learnerUserId);
        return await existing.ExecuteScalarAsync(ct) is not null
            ? "already_attributed"
            : "invalid_referral_code";
    }
}
