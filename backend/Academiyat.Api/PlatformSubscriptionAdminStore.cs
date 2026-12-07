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

public sealed record AdminPlatformSubscriptionRecord(
    Guid Id,
    Guid UserId,
    Guid PlanId,
    string PlanKey,
    string Status,
    string Provider,
    string CurrencyCode,
    long AmountMinor,
    DateTimeOffset? CurrentPeriodStart,
    DateTimeOffset? CurrentPeriodEnd,
    bool CancelAtPeriodEnd,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);


public sealed record AdminPlatformEntitlementUsageRecord(
    Guid SubscriptionId,
    Guid UserId,
    string PlanKey,
    string EntitlementKey,
    long UsedUnits,
    long? Quota,
    DateTimeOffset PeriodStart,
    DateTimeOffset PeriodEnd,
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
    public async Task<(IReadOnlyList<AdminPlatformSubscriptionRecord> Items, string? Error)>
        ListSubscriptionsAsync(string? status, string? provider, int page, int pageSize, CancellationToken ct)
    {
        if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100)
            return (Array.Empty<AdminPlatformSubscriptionRecord>(), "invalid_pagination");
        if (status is not null && status is not (
            "pending" or "trialing" or "active" or "past_due" or "paused" or
            "cancelled" or "expired" or "incomplete"))
            return (Array.Empty<AdminPlatformSubscriptionRecord>(), "invalid_subscription_status");
        if (provider is not null && provider is not (
            "web" or "google_play" or "apple_app_store" or "local_provider"))
            return (Array.Empty<AdminPlatformSubscriptionRecord>(), "invalid_subscription_provider");
        if (_dataSource is null)
            return (Array.Empty<AdminPlatformSubscriptionRecord>(), "database_unavailable");

        try
        {
            var items = new List<AdminPlatformSubscriptionRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT s.id, s.user_id, s.plan_id, p.plan_key, s.status, s.provider,
                       s.currency_code, s.amount_minor, s.current_period_start,
                       s.current_period_end, s.cancel_at_period_end,
                       s.created_at, s.updated_at
                FROM platform_user_subscriptions s
                JOIN platform_subscription_plans p ON p.id = s.plan_id
                WHERE (@status IS NULL OR s.status = @status)
                  AND (@provider IS NULL OR s.provider = @provider)
                ORDER BY s.created_at DESC, s.id DESC
                LIMIT @limit OFFSET @offset;
                """, connection);
            command.Parameters.Add("status", NpgsqlDbType.Text).Value =
                (object?)status ?? DBNull.Value;
            command.Parameters.Add("provider", NpgsqlDbType.Text).Value =
                (object?)provider ?? DBNull.Value;
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.AddWithValue("offset", (page - 1) * pageSize);

            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new AdminPlatformSubscriptionRecord(
                    reader.GetGuid(0),
                    reader.GetGuid(1),
                    reader.GetGuid(2),
                    reader.GetString(3),
                    reader.GetString(4),
                    reader.GetString(5),
                    reader.GetString(6).Trim(),
                    reader.GetInt64(7),
                    reader.IsDBNull(8) ? null : reader.GetFieldValue<DateTimeOffset>(8),
                    reader.IsDBNull(9) ? null : reader.GetFieldValue<DateTimeOffset>(9),
                    reader.GetBoolean(10),
                    reader.GetFieldValue<DateTimeOffset>(11),
                    reader.GetFieldValue<DateTimeOffset>(12)));
            }
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<AdminPlatformSubscriptionRecord>(), "database_unavailable");
        }
    }


    public async Task<(IReadOnlyList<AdminPlatformEntitlementUsageRecord> Items, string? Error)>
        ListEntitlementUsageAsync(int page, int pageSize, CancellationToken ct)
    {
        if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100)
            return (Array.Empty<AdminPlatformEntitlementUsageRecord>(), "invalid_pagination");
        if (_dataSource is null)
            return (Array.Empty<AdminPlatformEntitlementUsageRecord>(), "database_unavailable");

        try
        {
            var items = new List<AdminPlatformEntitlementUsageRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT u.subscription_id, s.user_id, p.plan_key, u.entitlement_key,
                       u.used_units, e.quota_value, u.period_start, u.period_end, u.updated_at
                FROM platform_subscription_entitlement_usage u
                JOIN platform_user_subscriptions s ON s.id = u.subscription_id
                JOIN platform_subscription_plans p ON p.id = s.plan_id
                LEFT JOIN platform_subscription_entitlements e
                  ON e.plan_id = s.plan_id AND e.entitlement_key = u.entitlement_key
                ORDER BY u.updated_at DESC, u.subscription_id, u.entitlement_key
                LIMIT @limit OFFSET @offset;
                """, connection);
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.AddWithValue("offset", (page - 1) * pageSize);

            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new AdminPlatformEntitlementUsageRecord(
                    reader.GetGuid(0),
                    reader.GetGuid(1),
                    reader.GetString(2),
                    reader.GetString(3),
                    reader.GetInt64(4),
                    reader.IsDBNull(5) ? null : reader.GetInt64(5),
                    reader.GetFieldValue<DateTimeOffset>(6),
                    reader.GetFieldValue<DateTimeOffset>(7),
                    reader.GetFieldValue<DateTimeOffset>(8)));
            }
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<AdminPlatformEntitlementUsageRecord>(), "database_unavailable");
        }
    }

}
