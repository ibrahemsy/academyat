using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record PlatformPlanEntitlementRecord(
    Guid Id,
    Guid PlanId,
    string Key,
    bool Enabled,
    long? Quota,
    JsonObject Metadata,
    DateTimeOffset UpdatedAt);

public sealed class PlatformSubscriptionAdminStore : IAsyncDisposable
{
    private static readonly Regex EntitlementKeyPattern =
        new("^[a-z][a-z0-9_.-]{1,95}$", RegexOptions.CultureInvariant);
    private readonly NpgsqlDataSource? _dataSource;

    public PlatformSubscriptionAdminStore(IConfiguration configuration)
    {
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

    public static bool TryNormalizeEntitlementKey(string? value, out string? key)
    {
        key = null;
        if (string.IsNullOrWhiteSpace(value)) return false;
        var normalized = value.Trim().ToLowerInvariant();
        if (normalized.Length > 96 || !EntitlementKeyPattern.IsMatch(normalized))
            return false;
        key = normalized;
        return true;
    }

    public async Task<(IReadOnlyList<PlatformPlanEntitlementRecord> Items, string? Error)>
        ListForPlanAsync(Guid planId, CancellationToken ct)
    {
        if (planId == Guid.Empty)
            return (Array.Empty<PlatformPlanEntitlementRecord>(), "invalid_plan_id");
        if (_dataSource is null)
            return (Array.Empty<PlatformPlanEntitlementRecord>(), "database_unavailable");

        try
        {
            var items = new List<PlatformPlanEntitlementRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT id, plan_id, entitlement_key, enabled, quota_value, metadata, updated_at
                FROM platform_subscription_entitlements
                WHERE plan_id = @plan_id
                ORDER BY entitlement_key;
                """, connection);
            command.Parameters.AddWithValue("plan_id", planId);
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new PlatformPlanEntitlementRecord(
                    reader.GetGuid(0),
                    reader.GetGuid(1),
                    reader.GetString(2),
                    reader.GetBoolean(3),
                    reader.IsDBNull(4) ? null : reader.GetInt64(4),
                    JsonNode.Parse(reader.GetString(5)) as JsonObject ?? new JsonObject(),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc))));
            }
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<PlatformPlanEntitlementRecord>(), "database_unavailable");
        }
    }

    public async Task<(PlatformPlanEntitlementRecord? Item, string? Error)> UpsertAsync(
        Guid planId,
        string? entitlementKey,
        bool enabled,
        long? quota,
        JsonObject? metadata,
        CancellationToken ct)
    {
        if (planId == Guid.Empty) return (null, "invalid_plan_id");
        if (!TryNormalizeEntitlementKey(entitlementKey, out var key))
            return (null, "invalid_entitlement_key");
        if (quota is < 0) return (null, "invalid_entitlement_quota");
        if (_dataSource is null) return (null, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                INSERT INTO platform_subscription_entitlements
                    (id, plan_id, entitlement_key, enabled, quota_value, metadata, created_at, updated_at)
                VALUES
                    (@id, @plan_id, @key, @enabled, @quota, @metadata, now(), now())
                ON CONFLICT (plan_id, entitlement_key)
                DO UPDATE SET
                    enabled = EXCLUDED.enabled,
                    quota_value = EXCLUDED.quota_value,
                    metadata = EXCLUDED.metadata,
                    updated_at = now()
                RETURNING id, plan_id, entitlement_key, enabled, quota_value, metadata, updated_at;
                """, connection);
            command.Parameters.AddWithValue("id", Guid.NewGuid());
            command.Parameters.AddWithValue("plan_id", planId);
            command.Parameters.AddWithValue("key", key!);
            command.Parameters.AddWithValue("enabled", enabled);
            command.Parameters.AddWithValue("quota", (object?)quota ?? DBNull.Value);
            command.Parameters.Add("metadata", NpgsqlDbType.Jsonb).Value =
                metadata?.ToJsonString() ?? "{}";

            await using var reader = await command.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "entitlement_write_failed");
            return (new PlatformPlanEntitlementRecord(
                reader.GetGuid(0),
                reader.GetGuid(1),
                reader.GetString(2),
                reader.GetBoolean(3),
                reader.IsDBNull(4) ? null : reader.GetInt64(4),
                JsonNode.Parse(reader.GetString(5)) as JsonObject ?? new JsonObject(),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc))), null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.ForeignKeyViolation)
        {
            return (null, "plan_not_found");
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }
}
