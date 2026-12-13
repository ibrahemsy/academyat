using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Npgsql;

namespace Academiyat.Api;

public sealed class PlatformBillingStore : IAsyncDisposable
{
    private static readonly Regex PlanKeyPattern = new("^[a-z0-9][a-z0-9_-]{1,63}$", RegexOptions.Compiled);
    private readonly NpgsqlDataSource? _dataSource;

    public PlatformBillingStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }

    private static string? ValidatePrice(string currency, string provider, string? country, long amount)
    {
        if (string.IsNullOrWhiteSpace(currency) || !Regex.IsMatch(currency, "^[A-Z]{3}$")) return "invalid_currency";
        if (string.IsNullOrWhiteSpace(provider) || provider is not ("google_play" or "apple_app_store" or "web" or "local_provider"))
            return "invalid_price_provider";
        if (!string.IsNullOrWhiteSpace(country) && !Regex.IsMatch(country, "^[A-Z]{2}$"))
            return "invalid_country_code";
        if (amount < 0) return "invalid_price_amount";
        return null;
    }

    public async Task<IReadOnlyList<object>> ListPlansAsync(CancellationToken cancellationToken)
    {
        if (_dataSource is null) return [];
        var plans = new Dictionary<Guid, (object Plan, List<object> Prices)>();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand("""
            SELECT p.id, p.plan_key, p.display_name::text, p.billing_interval, p.is_active,
                   p.created_at, pr.id, pr.country_code, pr.currency_code, pr.amount_minor,
                   pr.provider, pr.provider_product_id, pr.effective_from, pr.effective_until
            FROM platform_subscription_plans p
            LEFT JOIN platform_prices pr ON pr.plan_id = p.id
            ORDER BY p.created_at DESC, pr.effective_from DESC;
            """, connection);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            var id = reader.GetGuid(0);
            if (!plans.TryGetValue(id, out var entry))
            {
                using var nameDocument = System.Text.Json.JsonDocument.Parse(reader.GetString(2));
                var name = nameDocument.RootElement.Clone();
                var plan = new
                {
                    id,
                    planKey = reader.GetString(1),
                    displayName = name,
                    billingInterval = reader.GetString(3),
                    isActive = reader.GetBoolean(4),
                    createdAt = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc))
                };
                entry = (plan, new List<object>());
                plans.Add(id, entry);
            }
            if (!reader.IsDBNull(6))
            {
                entry.Prices.Add(new
                {
                    id = reader.GetGuid(6),
                    countryCode = reader.IsDBNull(7) ? null : reader.GetString(7).Trim(),
                    currencyCode = reader.GetString(8).Trim(),
                    amountMinor = reader.GetInt64(9),
                    provider = reader.GetString(10),
                    providerProductId = reader.IsDBNull(11) ? null : reader.GetString(11),
                    effectiveFrom = new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc)),
                    effectiveUntil = reader.IsDBNull(13) ? (DateTimeOffset?)null :
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))
                });
            }
        }
        return plans.Values.Select(entry => (object)new
        {
            plan = entry.Plan,
            prices = entry.Prices
        }).ToArray();
    }

    public async Task<(Guid? Id, string? Error)> CreatePlanAsync(
        string planKey, JsonObject displayName, string billingInterval,
        string currencyCode, string provider, string? countryCode,
        string? providerProductId, long amountMinor, Guid actorId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        var key = planKey?.Trim().ToLowerInvariant() ?? string.Empty;
        if (!PlanKeyPattern.IsMatch(key)) return (null, "invalid_plan_key");
        if (billingInterval is not ("monthly" or "yearly" or "one_time"))
            return (null, "invalid_billing_interval");
        if (displayName is null
            || string.IsNullOrWhiteSpace(displayName["ar"]?.ToString())
            || string.IsNullOrWhiteSpace(displayName["en"]?.ToString())
            || displayName["ar"]!.ToString().Length > 160
            || displayName["en"]!.ToString().Length > 160)
            return (null, "invalid_display_name");
        if (string.IsNullOrWhiteSpace(currencyCode) || string.IsNullOrWhiteSpace(provider)) return (null, "invalid_price_configuration");
        var currency = currencyCode.Trim().ToUpperInvariant();
        var providerKey = provider.Trim().ToLowerInvariant();
        var country = string.IsNullOrWhiteSpace(countryCode) ? null : countryCode.Trim().ToUpperInvariant();
        var priceError = ValidatePrice(currency, providerKey, country, amountMinor);
        if (priceError is not null) return (null, priceError);
        if (providerProductId is { Length: > 256 }) return (null, "provider_product_id_too_long");

        var id = Guid.NewGuid();
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            await using (var plan = new NpgsqlCommand("""
                INSERT INTO platform_subscription_plans (id, plan_key, display_name, billing_interval, is_active)
                VALUES (@id, @key, @name::jsonb, @interval, true);
                """, connection, transaction))
            {
                plan.Parameters.AddWithValue("id", id);
                plan.Parameters.AddWithValue("key", key);
                plan.Parameters.AddWithValue("name", displayName.ToJsonString());
                plan.Parameters.AddWithValue("interval", billingInterval);
                await plan.ExecuteNonQueryAsync(cancellationToken);
            }
            var priceId = Guid.NewGuid();
            await using (var price = new NpgsqlCommand("""
                INSERT INTO platform_prices
                    (id, plan_id, country_code, currency_code, amount_minor, provider, provider_product_id)
                VALUES (@id, @plan, @country, @currency, @amount, @provider, @product);
                """, connection, transaction))
            {
                price.Parameters.AddWithValue("id", priceId);
                price.Parameters.AddWithValue("plan", id);
                price.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                price.Parameters.AddWithValue("currency", currency);
                price.Parameters.AddWithValue("amount", amountMinor);
                price.Parameters.AddWithValue("provider", providerKey);
                price.Parameters.AddWithValue("product", (object?)providerProductId ?? DBNull.Value);
                await price.ExecuteNonQueryAsync(cancellationToken);
            }
            await using (var audit = new NpgsqlCommand("""
                INSERT INTO platform_price_change_audit
                    (id, price_id, plan_id, actor_user_id, actor_platform_role,
                     previous_amount_minor, new_amount_minor, currency_code, provider, reason)
                VALUES (@id, @price, @plan, @actor, 'super_admin', NULL, @amount, @currency, @provider, 'initial plan price');
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("price", priceId);
                audit.Parameters.AddWithValue("plan", id);
                audit.Parameters.AddWithValue("actor", actorId);
                audit.Parameters.AddWithValue("amount", amountMinor);
                audit.Parameters.AddWithValue("currency", currency);
                audit.Parameters.AddWithValue("provider", providerKey);
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }
            await transaction.CommitAsync(cancellationToken);
            return (id, null);
        }
        catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "plan_key_already_exists");
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }

    public async Task<string?> AddPriceAsync(
        Guid planId, string currencyCode, string provider, string? countryCode,
        string? providerProductId, long amountMinor, string reason, Guid actorId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return "database_unavailable";
        if (string.IsNullOrWhiteSpace(currencyCode) || string.IsNullOrWhiteSpace(provider)) return "invalid_price_configuration";
        var currency = currencyCode.Trim().ToUpperInvariant();
        var providerKey = provider.Trim().ToLowerInvariant();
        var country = string.IsNullOrWhiteSpace(countryCode) ? null : countryCode.Trim().ToUpperInvariant();
        var error = ValidatePrice(currency, providerKey, country, amountMinor);
        if (error is not null) return error;
        if (providerProductId is { Length: > 256 }) return "provider_product_id_too_long";
        if (string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500) return "price_change_reason_required";

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        try
        {
            await using (var planLock = new NpgsqlCommand(
                "SELECT id FROM platform_subscription_plans WHERE id = @id FOR UPDATE;", connection, transaction))
            {
                planLock.Parameters.AddWithValue("id", planId);
                if (await planLock.ExecuteScalarAsync(cancellationToken) is null)
                    return "subscription_plan_not_found";
            }
            long? previousAmount = null;
            await using (var previous = new NpgsqlCommand("""
                SELECT amount_minor FROM platform_prices
                WHERE plan_id = @plan
                  AND COALESCE(country_code, '') = COALESCE(@country, '')
                  AND currency_code = @currency AND provider = @provider
                  AND effective_until IS NULL
                ORDER BY effective_from DESC
                LIMIT 1 FOR UPDATE;
                """, connection, transaction))
            {
                previous.Parameters.AddWithValue("plan", planId);
                previous.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                previous.Parameters.AddWithValue("currency", currency);
                previous.Parameters.AddWithValue("provider", providerKey);
                var value = await previous.ExecuteScalarAsync(cancellationToken);
                if (value is not null) previousAmount = Convert.ToInt64(value);
            }
            await using (var close = new NpgsqlCommand("""
                UPDATE platform_prices SET effective_until = now()
                WHERE plan_id = @plan
                  AND COALESCE(country_code, '') = COALESCE(@country, '')
                  AND currency_code = @currency AND provider = @provider
                  AND effective_until IS NULL;
                """, connection, transaction))
            {
                close.Parameters.AddWithValue("plan", planId);
                close.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                close.Parameters.AddWithValue("currency", currency);
                close.Parameters.AddWithValue("provider", providerKey);
                await close.ExecuteNonQueryAsync(cancellationToken);
            }
            var priceId = Guid.NewGuid();
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO platform_prices
                    (id, plan_id, country_code, currency_code, amount_minor, provider, provider_product_id)
                VALUES (@id, @plan, @country, @currency, @amount, @provider, @product);
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", priceId);
                insert.Parameters.AddWithValue("plan", planId);
                insert.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                insert.Parameters.AddWithValue("currency", currency);
                insert.Parameters.AddWithValue("amount", amountMinor);
                insert.Parameters.AddWithValue("provider", providerKey);
                insert.Parameters.AddWithValue("product", (object?)providerProductId ?? DBNull.Value);
                await insert.ExecuteNonQueryAsync(cancellationToken);
            }
            await using (var audit = new NpgsqlCommand("""
                INSERT INTO platform_price_change_audit
                    (id, price_id, plan_id, actor_user_id, actor_platform_role,
                     previous_amount_minor, new_amount_minor, currency_code, provider, reason)
                VALUES (@id, @price, @plan, @actor, 'super_admin', @previous, @amount, @currency, @provider, @reason);
                """, connection, transaction))
            {
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("price", priceId);
                audit.Parameters.AddWithValue("plan", planId);
                audit.Parameters.AddWithValue("actor", actorId);
                audit.Parameters.AddWithValue("previous", (object?)previousAmount ?? DBNull.Value);
                audit.Parameters.AddWithValue("amount", amountMinor);
                audit.Parameters.AddWithValue("currency", currency);
                audit.Parameters.AddWithValue("provider", providerKey);
                audit.Parameters.AddWithValue("reason", reason.Trim());
                await audit.ExecuteNonQueryAsync(cancellationToken);
            }
            await transaction.CommitAsync(cancellationToken);
            return null;
        }
        catch
        {
            await transaction.RollbackAsync(cancellationToken);
            throw;
        }
    }
}
