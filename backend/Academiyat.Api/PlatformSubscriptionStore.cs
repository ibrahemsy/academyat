using Npgsql;

namespace Academiyat.Api;

public sealed record PlatformEntitlementValue(
    string Key,
    bool Enabled,
    long? Quota);

public sealed record CurrentPlatformSubscriptionRecord(
    Guid Id,
    Guid PlanId,
    string PlanKey,
    string Status,
    string Provider,
    string CurrencyCode,
    long AmountMinor,
    DateTimeOffset? CurrentPeriodStart,
    DateTimeOffset? CurrentPeriodEnd,
    bool CancelAtPeriodEnd,
    IReadOnlyList<PlatformEntitlementValue> Entitlements);

public sealed class PlatformSubscriptionStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public PlatformSubscriptionStore(IConfiguration configuration)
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

    public async Task<(CurrentPlatformSubscriptionRecord? Subscription, string? Error)>
        GetCurrentForUserAsync(Guid userId, CancellationToken ct)
    {
        if (userId == Guid.Empty) return (null, "invalid_user_id");
        if (_dataSource is null) return (null, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT s.id, s.plan_id, p.plan_key, s.status, s.provider,
                       s.currency_code, s.amount_minor, s.current_period_start,
                       s.current_period_end, s.cancel_at_period_end,
                       e.entitlement_key, e.enabled, e.quota_value
                FROM platform_user_subscriptions s
                JOIN platform_subscription_plans p ON p.id = s.plan_id
                LEFT JOIN platform_subscription_entitlements e ON e.plan_id = s.plan_id
                WHERE s.user_id = @user_id
                  AND s.status IN ('trialing','active','past_due')
                  AND (s.current_period_end IS NULL OR s.current_period_end > now())
                ORDER BY e.entitlement_key;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);

            await using var reader = await command.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, null);

            var id = reader.GetGuid(0);
            var planId = reader.GetGuid(1);
            var planKey = reader.GetString(2);
            var status = reader.GetString(3);
            var provider = reader.GetString(4);
            var currency = reader.GetString(5).Trim();
            var amount = reader.GetInt64(6);
            var periodStart = reader.IsDBNull(7)
                ? (DateTimeOffset?)null : reader.GetFieldValue<DateTimeOffset>(7);
            var periodEnd = reader.IsDBNull(8)
                ? (DateTimeOffset?)null : reader.GetFieldValue<DateTimeOffset>(8);
            var cancelAtPeriodEnd = reader.GetBoolean(9);
            var entitlements = new List<PlatformEntitlementValue>();

            do
            {
                if (!reader.IsDBNull(10))
                {
                    entitlements.Add(new PlatformEntitlementValue(
                        reader.GetString(10),
                        reader.GetBoolean(11),
                        reader.IsDBNull(12) ? null : reader.GetInt64(12)));
                }
            }
            while (await reader.ReadAsync(ct));

            return (new CurrentPlatformSubscriptionRecord(
                id, planId, planKey, status, provider, currency, amount,
                periodStart, periodEnd, cancelAtPeriodEnd, entitlements), null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (null, "database_unavailable");
        }
    }
}
