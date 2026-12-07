using System.Text.Json;
using System.Text.Json.Nodes;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

// ---------- Records ----------

public sealed record PlatformPlanRecord(
    Guid Id,
    string PlanKey,
    JsonObject DisplayName,
    string BillingInterval,
    bool IsActive,
    DateTimeOffset CreatedAt);

public sealed record PlatformSubscriptionCheckoutIntentRecord(
    Guid Id,
    Guid UserId,
    Guid PlanId,
    Guid PriceId,
    string ProviderKey,
    string IdempotencyKey,
    string CurrencyCode,
    long AmountMinor,
    string Status,
    string? ProviderSessionId);

public sealed record PlatformPriceRecord(
    Guid Id,
    Guid PlanId,
    string? CountryCode,
    string CurrencyCode,
    long AmountMinor,
    string Provider,
    string? ProviderProductId,
    DateTimeOffset EffectiveFrom,
    DateTimeOffset? EffectiveUntil,
    DateTimeOffset CreatedAt);

public sealed record CommissionRuleRecord(
    Guid Id,
    Guid? CreatorProfileId,
    string? CountryCode,
    string ProductType,
    int CommissionBasisPoints,
    DateTimeOffset EffectiveFrom,
    DateTimeOffset? EffectiveUntil);

public sealed record PaymentTransactionRecord(
    Guid Id,
    Guid? LearnerUserId,
    Guid? CreatorProfileId,
    string ProviderKey,
    string? ProviderTransactionId,
    string IdempotencyKey,
    string CurrencyCode,
    long GrossAmountMinor,
    long RefundedAmountMinor,
    string Status,
    JsonObject Metadata,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record AdminPaymentTransactionRecord(
    Guid Id,
    Guid? LearnerUserId,
    string? LearnerEmail,
    Guid? CreatorProfileId,
    string ProviderKey,
    string? ProviderTransactionId,
    string IdempotencyKey,
    string CurrencyCode,
    long GrossAmountMinor,
    long RefundedAmountMinor,
    string Status,
    JsonObject Metadata,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record AdminPaymentTransactionPage(
    IReadOnlyList<AdminPaymentTransactionRecord> Items,
    int TotalCount,
    int Page,
    int PageSize);

public sealed record BillingReconciliationIssue(
    string Type,
    Guid? TransactionId,
    string? ProviderKey,
    string? ProviderTransactionId,
    string? CurrencyCode,
    long? AmountMinor,
    long? RelatedCount);

public sealed record BillingReconciliationReport(
    long CapturedWithoutCommissionCount,
    long CommissionWithoutPaymentCount,
    long DuplicateProviderTransactionCount,
    long DuplicateCommissionEntryCount,
    long CommissionSplitMismatchCount,
    long RefundOverGrossCount,
    IReadOnlyList<BillingReconciliationIssue> Issues,
    bool Truncated);

public sealed record CommissionEntryRecord(
    Guid Id,
    Guid TransactionId,
    Guid CreatorProfileId,
    Guid? RuleId,
    string CurrencyCode,
    long GrossAmountMinor,
    long PlatformAmountMinor,
    long CreatorAmountMinor,
    string Status,
    DateTimeOffset? AvailableAt,
    DateTimeOffset CreatedAt);

public sealed record CreatorEarningLedgerRecord(
    Guid Id,
    Guid TransactionId,
    string CurrencyCode,
    long GrossAmountMinor,
    long PlatformAmountMinor,
    long CreatorAmountMinor,
    string Status,
    DateTimeOffset? AvailableAt,
    DateTimeOffset CreatedAt);

public sealed record CreatorEarningsSummaryRecord(
    string CurrencyCode,
    long PendingMinor,
    long HeldMinor,
    long AvailableMinor,
    long ReversedMinor,
    long ReservedMinor,
    long SpendableMinor,
    long PaidOutMinor);

public sealed record CreatorEarningLedgerPage(
    IReadOnlyList<CreatorEarningLedgerRecord> Items,
    long TotalCount,
    int Page,
    int PageSize);

public sealed record CreatorPayoutRequestPage(
    IReadOnlyList<PayoutRequestRecord> Items,
    long TotalCount,
    int Page,
    int PageSize);

public sealed record AdminPayoutRequestPage(
    IReadOnlyList<PayoutRequestRecord> Items,
    long TotalCount,
    int Page,
    int PageSize);

public sealed record PayoutRequestRecord(
    Guid Id,
    Guid CreatorProfileId,
    string CurrencyCode,
    long AmountMinor,
    string PayoutProvider,
    string DestinationReference,
    string Status,
    Guid? ReviewedBy,
    string? ProviderPayoutReference,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record ProviderConfigRecord(
    Guid Id,
    string ProviderKey,
    string? CountryCode,
    string? CurrencyCode,
    string Environment,
    string Status,
    string? CredentialsSecretReference,
    JsonObject Capabilities,
    DateTimeOffset CreatedAt);

/// <summary>
/// Authoritative store for platform subscription pricing, marketplace commissions,
/// payment transactions, ledger entries and payout requests.
/// Never stores card numbers, CVV or raw provider secrets.
/// </summary>
public sealed class MarketplaceBillingStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;
    private readonly ILogger<MarketplaceBillingStore> _logger;

    public MarketplaceBillingStore(IConfiguration configuration, ILogger<MarketplaceBillingStore> logger)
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

    // ---------- Platform subscription plans ----------

    public async Task<(PlatformPlanRecord? Plan, string? Error)> CreatePlanAsync(
        string planKey,
        JsonObject displayName,
        string billingInterval,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(planKey) || planKey.Length > 64)
            return (null, "invalid_plan_key");
        if (billingInterval is not ("monthly" or "yearly" or "one_time"))
            return (null, "invalid_billing_interval");

        var id = Guid.NewGuid();
        var key = planKey.Trim().ToLowerInvariant();

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var cmd = new NpgsqlCommand("""
                INSERT INTO platform_subscription_plans (id, plan_key, display_name, billing_interval, is_active, created_at)
                VALUES (@id, @key, @display::jsonb, @interval, true, now())
                RETURNING created_at;
                """, connection);
            cmd.Parameters.AddWithValue("id", id);
            cmd.Parameters.AddWithValue("key", key);
            cmd.Parameters.AddWithValue("display", displayName.ToJsonString());
            cmd.Parameters.AddWithValue("interval", billingInterval);

            var created = (DateTime)(await cmd.ExecuteScalarAsync(ct) ?? DateTime.UtcNow);
            return (new PlatformPlanRecord(
                id, key, displayName, billingInterval, true,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (null, "plan_key_exists");
        }
    }

    public async Task<(IReadOnlyList<PlatformPlanRecord> Plans, string? Error)> ListPlansWithStatusAsync(
        bool activeOnly, CancellationToken ct)
    {
        if (_dataSource is null)
            return (Array.Empty<PlatformPlanRecord>(), "database_unavailable");

        try
        {
            var list = new List<PlatformPlanRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            var sql = activeOnly
                ? "SELECT id, plan_key, display_name, billing_interval, is_active, created_at FROM platform_subscription_plans WHERE is_active = true ORDER BY plan_key;"
                : "SELECT id, plan_key, display_name, billing_interval, is_active, created_at FROM platform_subscription_plans ORDER BY plan_key;";

            await using var cmd = new NpgsqlCommand(sql, connection);
            await using var reader = await cmd.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                var display = JsonNode.Parse(reader.GetString(2)) as JsonObject ?? new JsonObject();
                list.Add(new PlatformPlanRecord(
                    reader.GetGuid(0),
                    reader.GetString(1),
                    display,
                    reader.GetString(3),
                    reader.GetBoolean(4),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc))));
            }
            return (list, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            _logger.LogError(exception, "Unable to load platform subscription plans");
            return (Array.Empty<PlatformPlanRecord>(), "database_unavailable");
        }
    }

    // ---------- Platform prices (super-admin only at API layer) ----------

    public async Task<(PlatformPriceRecord? Price, string? Error)> SetPriceAsync(
        Guid planId,
        string? countryCode,
        string currencyCode,
        long amountMinor,
        string provider,
        string? providerProductId,
        Guid actorUserId,
        string reason,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (amountMinor < 0) return (null, "invalid_amount");
        if (!TryNormalizeCurrencyCode(currencyCode, out var currency) || currency is null)
            return (null, "invalid_currency");
        if (provider is not ("google_play" or "apple_app_store" or "web" or "local_provider"))
            return (null, "invalid_provider");
        if (string.IsNullOrWhiteSpace(reason) || reason.Length > 500)
            return (null, "reason_required");

        if (!TryNormalizeCountryCode(countryCode, out var country))
            return (null, "invalid_country_code");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            // Close previous open-ended price for same plan/country/currency/provider
            long? previousAmount = null;
            Guid? previousPriceId = null;
            await using (var find = new NpgsqlCommand("""
                SELECT id, amount_minor FROM platform_prices
                WHERE plan_id = @plan_id
                  AND ((country_code IS NULL AND @country IS NULL) OR country_code = @country)
                  AND currency_code = @currency
                  AND provider = @provider
                  AND effective_until IS NULL
                ORDER BY effective_from DESC
                LIMIT 1
                FOR UPDATE;
                """, connection, transaction))
            {
                find.Parameters.AddWithValue("plan_id", planId);
                find.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                find.Parameters.AddWithValue("currency", currency);
                find.Parameters.AddWithValue("provider", provider);
                await using var reader = await find.ExecuteReaderAsync(ct);
                if (await reader.ReadAsync(ct))
                {
                    previousPriceId = reader.GetGuid(0);
                    previousAmount = reader.GetInt64(1);
                }
                await reader.CloseAsync();
            }

            if (previousPriceId is not null)
            {
                await using var close = new NpgsqlCommand("""
                    UPDATE platform_prices SET effective_until = now()
                    WHERE id = @id AND effective_until IS NULL;
                    """, connection, transaction);
                close.Parameters.AddWithValue("id", previousPriceId.Value);
                await close.ExecuteNonQueryAsync(ct);
            }

            var priceId = Guid.NewGuid();
            DateTime effectiveFrom;
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO platform_prices (
                    id, plan_id, country_code, currency_code, amount_minor,
                    provider, provider_product_id, effective_from, created_at)
                VALUES (
                    @id, @plan_id, @country, @currency, @amount,
                    @provider, @product_id, now(), now())
                RETURNING effective_from, created_at;
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", priceId);
                insert.Parameters.AddWithValue("plan_id", planId);
                insert.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                insert.Parameters.AddWithValue("currency", currency);
                insert.Parameters.AddWithValue("amount", amountMinor);
                insert.Parameters.AddWithValue("provider", provider);
                insert.Parameters.AddWithValue("product_id", (object?)providerProductId ?? DBNull.Value);

                await using var reader = await insert.ExecuteReaderAsync(ct);
                if (!await reader.ReadAsync(ct))
                {
                    await transaction.RollbackAsync(ct);
                    return (null, "insert_failed");
                }
                effectiveFrom = reader.GetDateTime(0);
                var createdAt = reader.GetDateTime(1);
                await reader.CloseAsync();

                // Immutable audit — actor_platform_role constrained to super_admin in schema
                await using var audit = new NpgsqlCommand("""
                    INSERT INTO platform_price_change_audit (
                        id, price_id, plan_id, actor_user_id, actor_platform_role,
                        previous_amount_minor, new_amount_minor, currency_code, provider, reason, created_at)
                    VALUES (
                        @id, @price_id, @plan_id, @actor, 'super_admin',
                        @prev, @new, @currency, @provider, @reason, now());
                    """, connection, transaction);
                audit.Parameters.AddWithValue("id", Guid.NewGuid());
                audit.Parameters.AddWithValue("price_id", priceId);
                audit.Parameters.AddWithValue("plan_id", planId);
                audit.Parameters.AddWithValue("actor", actorUserId);
                audit.Parameters.AddWithValue("prev", (object?)previousAmount ?? DBNull.Value);
                audit.Parameters.AddWithValue("new", amountMinor);
                audit.Parameters.AddWithValue("currency", currency);
                audit.Parameters.AddWithValue("provider", provider);
                audit.Parameters.AddWithValue("reason", reason.Trim());
                await audit.ExecuteNonQueryAsync(ct);

                await transaction.CommitAsync(ct);

                return (new PlatformPriceRecord(
                    priceId, planId, country, currency, amountMinor, provider, providerProductId,
                    new DateTimeOffset(DateTime.SpecifyKind(effectiveFrom, DateTimeKind.Utc)),
                    null,
                    new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc))), null);
            }
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.ForeignKeyViolation)
        {
            await transaction.RollbackAsync(ct);
            return (null, "plan_not_found");
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<PlatformPriceRecord?> GetEffectivePriceAsync(
        Guid planId,
        string? countryCode,
        string currencyCode,
        string provider,
        DateTimeOffset at,
        CancellationToken ct)
    {
        if (_dataSource is null) return null;
        var currency = currencyCode.Trim().ToUpperInvariant();
        var country = string.IsNullOrWhiteSpace(countryCode) ? null : countryCode.Trim().ToUpperInvariant();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        // Prefer country-specific, fall back to global (NULL country)
        await using var cmd = new NpgsqlCommand("""
            SELECT id, plan_id, country_code, currency_code, amount_minor, provider,
                   provider_product_id, effective_from, effective_until, created_at
            FROM platform_prices
            WHERE plan_id = @plan_id
              AND currency_code = @currency
              AND provider = @provider
              AND effective_from <= @at
              AND (effective_until IS NULL OR effective_until > @at)
              AND ((country_code IS NULL AND @country IS NULL) OR country_code = @country OR country_code IS NULL)
            ORDER BY
              CASE WHEN country_code = @country THEN 0 WHEN country_code IS NULL THEN 1 ELSE 2 END,
              effective_from DESC
            LIMIT 1;
            """, connection);
        cmd.Parameters.AddWithValue("plan_id", planId);
        cmd.Parameters.AddWithValue("currency", currency);
        cmd.Parameters.AddWithValue("provider", provider);
        cmd.Parameters.AddWithValue("at", at.UtcDateTime);
        cmd.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct)) return null;

        return new PlatformPriceRecord(
            reader.GetGuid(0),
            reader.GetGuid(1),
            reader.IsDBNull(2) ? null : reader.GetString(2),
            reader.GetString(3),
            reader.GetInt64(4),
            reader.GetString(5),
            reader.IsDBNull(6) ? null : reader.GetString(6),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
            reader.IsDBNull(8) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)));
    }

    // ---------- Commission rules ----------

    public async Task<(CommissionRuleRecord? Rule, string? Error)> UpsertCommissionRuleAsync(
        Guid? creatorProfileId,
        string? countryCode,
        string productType,
        int commissionBasisPoints,
        Guid createdBy,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (productType is not ("course" or "subscription" or "live_session" or "digital_resource"))
            return (null, "invalid_product_type");
        if (commissionBasisPoints is < 0 or > 10000)
            return (null, "invalid_basis_points");

        if (!TryNormalizeCountryCode(countryCode, out var country))
            return (null, "invalid_country_code");
        var id = Guid.NewGuid();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            // Close overlapping open-ended rule for same scope
            await using (var close = new NpgsqlCommand("""
                UPDATE marketplace_commission_rules
                SET effective_until = now()
                WHERE effective_until IS NULL
                  AND product_type = @product
                  AND ((creator_profile_id IS NULL AND @creator IS NULL) OR creator_profile_id = @creator)
                  AND ((country_code IS NULL AND @country IS NULL) OR country_code = @country);
                """, connection, transaction))
            {
                close.Parameters.AddWithValue("product", productType);
                close.Parameters.AddWithValue("creator", (object?)creatorProfileId ?? DBNull.Value);
                close.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                await close.ExecuteNonQueryAsync(ct);
            }

            await using var insert = new NpgsqlCommand("""
                INSERT INTO marketplace_commission_rules (
                    id, creator_profile_id, country_code, product_type,
                    commission_basis_points, effective_from, created_by, created_at)
                VALUES (
                    @id, @creator, @country, @product,
                    @bps, now(), @actor, now())
                RETURNING effective_from;
                """, connection, transaction);
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("creator", (object?)creatorProfileId ?? DBNull.Value);
            insert.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
            insert.Parameters.AddWithValue("product", productType);
            insert.Parameters.AddWithValue("bps", commissionBasisPoints);
            insert.Parameters.AddWithValue("actor", createdBy);

            var from = (DateTime)(await insert.ExecuteScalarAsync(ct) ?? DateTime.UtcNow);
            await transaction.CommitAsync(ct);

            return (new CommissionRuleRecord(
                id, creatorProfileId, country, productType, commissionBasisPoints,
                new DateTimeOffset(DateTime.SpecifyKind(from, DateTimeKind.Utc)), null), null);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<CommissionRuleRecord?> ResolveCommissionRuleAsync(
        Guid? creatorProfileId,
        string? countryCode,
        string productType,
        DateTimeOffset at,
        CancellationToken ct)
    {
        if (_dataSource is null) return null;

        var country = string.IsNullOrWhiteSpace(countryCode) ? null : countryCode.Trim().ToUpperInvariant();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        // Most specific first: creator+country > creator > country > global
        await using var cmd = new NpgsqlCommand("""
            SELECT id, creator_profile_id, country_code, product_type,
                   commission_basis_points, effective_from, effective_until
            FROM marketplace_commission_rules
            WHERE product_type = @product
              AND effective_from <= @at
              AND (effective_until IS NULL OR effective_until > @at)
              AND (
                    (creator_profile_id = @creator AND country_code = @country)
                 OR (creator_profile_id = @creator AND country_code IS NULL)
                 OR (creator_profile_id IS NULL AND country_code = @country)
                 OR (creator_profile_id IS NULL AND country_code IS NULL)
              )
            ORDER BY
              CASE
                WHEN creator_profile_id IS NOT NULL AND country_code IS NOT NULL THEN 0
                WHEN creator_profile_id IS NOT NULL THEN 1
                WHEN country_code IS NOT NULL THEN 2
                ELSE 3
              END,
              effective_from DESC
            LIMIT 1;
            """, connection);
        cmd.Parameters.AddWithValue("product", productType);
        cmd.Parameters.AddWithValue("at", at.UtcDateTime);
        cmd.Parameters.AddWithValue("creator", (object?)creatorProfileId ?? DBNull.Value);
        cmd.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct)) return null;

        return new CommissionRuleRecord(
            reader.GetGuid(0),
            reader.IsDBNull(1) ? null : reader.GetGuid(1),
            reader.IsDBNull(2) ? null : reader.GetString(2),
            reader.GetString(3),
            reader.GetInt32(4),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc)),
            reader.IsDBNull(6) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(6), DateTimeKind.Utc)));
    }

    public static bool TryNormalizeCountryCode(string? value, out string? normalized)
    {
        normalized = null;
        if (string.IsNullOrWhiteSpace(value))
            return true;

        var candidate = value.Trim();
        if (candidate.Length != 2 || !candidate.All(char.IsAsciiLetter))
            return false;

        normalized = candidate.ToUpperInvariant();
        return true;
    }

    public static bool TryNormalizeCurrencyCode(string? value, out string? normalized)
    {
        normalized = null;
        if (string.IsNullOrWhiteSpace(value))
            return true;

        var candidate = value.Trim();
        if (candidate.Length != 3 || !candidate.All(char.IsAsciiLetter))
            return false;

        normalized = candidate.ToUpperInvariant();
        return true;
    }

    /// <summary>
    /// Pure calculation: platform share from basis points. Always balances.
    /// </summary>
    public static (long PlatformAmount, long CreatorAmount) CalculateSplit(
        long grossAmountMinor, int commissionBasisPoints)
    {
        if (grossAmountMinor < 0) throw new ArgumentOutOfRangeException(nameof(grossAmountMinor));
        if (commissionBasisPoints is < 0 or > 10000)
            throw new ArgumentOutOfRangeException(nameof(commissionBasisPoints));

        // Integer math avoids floating point drift; platform takes floor of share.
        var platform = grossAmountMinor * commissionBasisPoints / 10000L;
        var creator = grossAmountMinor - platform;
        return (platform, creator);
    }

    public static bool IsSameCapturedPaymentIntent(
        PaymentTransactionRecord existing,
        Guid? learnerUserId,
        Guid creatorProfileId,
        string providerKey,
        string? providerTransactionId,
        string currencyCode,
        long grossAmountMinor)
    {
        return existing.LearnerUserId == learnerUserId
            && existing.CreatorProfileId == creatorProfileId
            && string.Equals(existing.ProviderKey, providerKey.Trim(), StringComparison.OrdinalIgnoreCase)
            && string.Equals(existing.ProviderTransactionId, providerTransactionId, StringComparison.Ordinal)
            && string.Equals(existing.CurrencyCode, currencyCode.Trim(), StringComparison.OrdinalIgnoreCase)
            && existing.GrossAmountMinor == grossAmountMinor;
    }


    public async Task<(Guid? IntentId, string? Error)> CreatePlatformSubscriptionCheckoutIntentAsync(
        Guid userId, Guid planId, PlatformPriceRecord price, string idempotencyKey,
        string providerKey, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (userId == Guid.Empty || planId == Guid.Empty) return (null, "invalid_checkout_identity");
        if (price.PlanId != planId || price.AmountMinor <= 0)
            return (null, "invalid_server_price");
        if (string.IsNullOrWhiteSpace(idempotencyKey) || idempotencyKey.Trim().Length > 128)
            return (null, "invalid_idempotency_key");
        if (providerKey is not ("web" or "google_play" or "apple_app_store" or "local_provider"))
            return (null, "invalid_provider");

        var key = idempotencyKey.Trim();
        var id = Guid.NewGuid();
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var transaction = await connection.BeginTransactionAsync(ct);
            await using (var userLock = new NpgsqlCommand(
                "SELECT pg_advisory_xact_lock(hashtextextended(@user_id::text, 0));",
                connection, transaction))
            {
                userLock.Parameters.AddWithValue("user_id", userId);
                await userLock.ExecuteNonQueryAsync(ct);
            }
            await using (var pending = new NpgsqlCommand("""
                SELECT idempotency_key
                FROM platform_subscription_checkout_intents
                WHERE user_id = @user_id AND status = 'created'
                ORDER BY created_at DESC
                LIMIT 1
                FOR UPDATE;
                """, connection, transaction))
            {
                pending.Parameters.AddWithValue("user_id", userId);
                var pendingKey = await pending.ExecuteScalarAsync(ct) as string;
                if (pendingKey is not null
                    && !string.Equals(pendingKey, key, StringComparison.Ordinal))
                {
                    await transaction.RollbackAsync(ct);
                    return (null, "checkout_already_in_progress");
                }
            }
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO platform_subscription_checkout_intents (
                    id, user_id, plan_id, price_id, provider_key, idempotency_key,
                    country_code, currency_code, amount_minor, status, created_at, updated_at)
                SELECT @id, @user_id, @plan_id, @price_id, @provider, @key,
                       @country, @currency, @amount, 'created', now(), now()
                WHERE EXISTS (
                    SELECT 1 FROM platform_subscription_plans
                    WHERE id = @plan_id AND is_active = true)
                ON CONFLICT (idempotency_key) DO NOTHING;
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", id);
                insert.Parameters.AddWithValue("user_id", userId);
                insert.Parameters.AddWithValue("plan_id", planId);
                insert.Parameters.AddWithValue("price_id", price.Id);
                insert.Parameters.AddWithValue("provider", providerKey);
                insert.Parameters.AddWithValue("key", key);
                insert.Parameters.AddWithValue("country", (object?)price.CountryCode ?? DBNull.Value);
                insert.Parameters.AddWithValue("currency", price.CurrencyCode);
                insert.Parameters.AddWithValue("amount", price.AmountMinor);
                await insert.ExecuteNonQueryAsync(ct);
            }

            await using var read = new NpgsqlCommand("""
                SELECT id, user_id, plan_id, price_id, provider_key, currency_code,
                       amount_minor, status
                FROM platform_subscription_checkout_intents
                WHERE idempotency_key = @key
                FOR UPDATE;
                """, connection, transaction);
            read.Parameters.AddWithValue("key", key);
            await using var reader = await read.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct))
            {
                await transaction.RollbackAsync(ct);
                return (null, "active_plan_not_found");
            }

            var existingId = reader.GetGuid(0);
            var matches = reader.GetGuid(1) == userId
                && reader.GetGuid(2) == planId
                && reader.GetGuid(3) == price.Id
                && string.Equals(reader.GetString(4), providerKey, StringComparison.Ordinal)
                && string.Equals(reader.GetString(5).Trim(), price.CurrencyCode, StringComparison.Ordinal)
                && reader.GetInt64(6) == price.AmountMinor;
            var status = reader.GetString(7);
            await reader.CloseAsync();

            if (!matches)
            {
                await transaction.RollbackAsync(ct);
                return (null, "idempotency_key_conflict");
            }
            if (status is "captured" or "failed" or "cancelled" or "expired")
            {
                await transaction.RollbackAsync(ct);
                return (null, "checkout_intent_terminal");
            }
            await transaction.CommitAsync(ct);
            return (existingId, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            _logger.LogError(exception, "Unable to create platform subscription checkout intent");
            return (null, "database_unavailable");
        }
    }

    public async Task SavePlatformSubscriptionCheckoutSessionAsync(
        Guid intentId, string providerSessionId, CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        if (intentId == Guid.Empty || string.IsNullOrWhiteSpace(providerSessionId)
            || providerSessionId.Length > 256)
            throw new ArgumentException("invalid_checkout_session");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE platform_subscription_checkout_intents
            SET provider_session_id = @session, updated_at = now()
            WHERE id = @id AND status = 'created'
              AND (provider_session_id IS NULL OR provider_session_id = @session);
            """, connection);
        command.Parameters.AddWithValue("id", intentId);
        command.Parameters.AddWithValue("session", providerSessionId.Trim());
        if (await command.ExecuteNonQueryAsync(ct) != 1)
            throw new InvalidOperationException("subscription_checkout_session_conflict");
    }


    public async Task<bool> MarkPlatformSubscriptionCheckoutTerminalAsync(
        string idempotencyKey, string? providerTransactionId, string status, CancellationToken ct)
    {
        if (_dataSource is null || string.IsNullOrWhiteSpace(idempotencyKey)
            || idempotencyKey.Length > 128 || status is not ("failed" or "cancelled"))
            return false;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE platform_subscription_checkout_intents
            SET status = @status,
                provider_transaction_id = COALESCE(@provider_tx, provider_transaction_id),
                updated_at = now()
            WHERE idempotency_key = @key
              AND status IN ('created', @status)
              AND (provider_transaction_id IS NULL
                   OR @provider_tx IS NULL
                   OR provider_transaction_id = @provider_tx);
            """, connection);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("key", idempotencyKey.Trim());
        command.Parameters.AddWithValue("provider_tx", (object?)providerTransactionId ?? DBNull.Value);
        return await command.ExecuteNonQueryAsync(ct) == 1;
    }

    // ---------- Server-owned checkout intents ----------

    public async Task<string?> CreateCheckoutIntentAsync(
        Guid learnerUserId, Guid creatorProfileId, string providerKey,
        string idempotencyKey, string currencyCode, long grossAmountMinor,
        string productType, string? countryCode, string? description,
        Guid? courseId, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        if (learnerUserId == Guid.Empty || creatorProfileId == Guid.Empty)
            return "invalid_checkout_identity";
        if (string.IsNullOrWhiteSpace(providerKey) || providerKey.Length > 64)
            return "invalid_provider";
        if (string.IsNullOrWhiteSpace(idempotencyKey) || idempotencyKey.Length > 128)
            return "invalid_idempotency_key";
        if (grossAmountMinor <= 0) return "invalid_amount";
        if (currencyCode.Length != 3 || !currencyCode.All(char.IsAsciiLetter))
            return "invalid_currency";
        if (productType is not ("course" or "subscription" or "live_session" or "digital_resource"))
            return "invalid_product_type";

        var currency = currencyCode.Trim().ToUpperInvariant();
        var key = idempotencyKey.Trim();
        var provider = providerKey.Trim();
        if (!TryNormalizeCountryCode(countryCode, out var country))
            return "invalid_country_code";

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            await using (var insert = new NpgsqlCommand("""
                INSERT INTO marketplace_checkout_intents (
                    id, learner_user_id, creator_profile_id, provider_key, idempotency_key,
                    currency_code, gross_amount_minor, product_type, country_code, description,
                    course_id, status, created_at, updated_at)
                VALUES (@id, @learner, @creator, @provider, @key,
                    @currency, @amount, @product, @country, @description,
                    @course_id, 'created', now(), now())
                ON CONFLICT (idempotency_key) DO NOTHING;
                """, connection, transaction))
            {
                insert.Parameters.AddWithValue("id", Guid.NewGuid());
                insert.Parameters.AddWithValue("learner", learnerUserId);
                insert.Parameters.AddWithValue("creator", creatorProfileId);
                insert.Parameters.AddWithValue("provider", provider);
                insert.Parameters.AddWithValue("key", key);
                insert.Parameters.AddWithValue("currency", currency);
                insert.Parameters.AddWithValue("amount", grossAmountMinor);
                insert.Parameters.AddWithValue("product", productType);
                insert.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
                insert.Parameters.AddWithValue("description", (object?)description ?? DBNull.Value);
                insert.Parameters.AddWithValue("course_id", (object?)courseId ?? DBNull.Value);
                await insert.ExecuteNonQueryAsync(ct);
            }

            await using var read = new NpgsqlCommand("""
                SELECT learner_user_id, creator_profile_id, provider_key, currency_code,
                       gross_amount_minor, product_type, country_code, description, course_id, status
                FROM marketplace_checkout_intents
                WHERE idempotency_key = @key
                FOR UPDATE;
                """, connection, transaction);
            read.Parameters.AddWithValue("key", key);
            await using var reader = await read.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct))
            {
                await transaction.RollbackAsync(ct);
                return "checkout_intent_unavailable";
            }

            var matches = reader.GetGuid(0) == learnerUserId
                && reader.GetGuid(1) == creatorProfileId
                && string.Equals(reader.GetString(2), provider, StringComparison.OrdinalIgnoreCase)
                && string.Equals(reader.GetString(3).Trim(), currency, StringComparison.OrdinalIgnoreCase)
                && reader.GetInt64(4) == grossAmountMinor
                && string.Equals(reader.GetString(5), productType, StringComparison.Ordinal)
                && (reader.IsDBNull(6) ? null : reader.GetString(6).Trim()) == country
                && (reader.IsDBNull(7) ? null : reader.GetString(7)) == description
                && (reader.IsDBNull(8) ? (Guid?)null : reader.GetGuid(8)) == courseId;
            var status = reader.GetString(9);
            await reader.CloseAsync();

            if (!matches)
            {
                await transaction.RollbackAsync(ct);
                return "idempotency_key_conflict";
            }
            if (status == "captured")
            {
                await transaction.RollbackAsync(ct);
                return "checkout_already_captured";
            }

            await transaction.CommitAsync(ct);
            return null;
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task SaveCheckoutSessionAsync(
        string idempotencyKey, string providerSessionId, CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        if (string.IsNullOrWhiteSpace(providerSessionId) || providerSessionId.Length > 256)
            throw new ArgumentException("invalid_provider_session_id", nameof(providerSessionId));
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE marketplace_checkout_intents
            SET provider_session_id = @session, updated_at = now()
            WHERE idempotency_key = @key
              AND status = 'created'
              AND (provider_session_id IS NULL OR provider_session_id = @session);
            """, connection);
        command.Parameters.AddWithValue("key", idempotencyKey.Trim());
        command.Parameters.AddWithValue("session", providerSessionId.Trim());
        var changed = await command.ExecuteNonQueryAsync(ct);
        if (changed != 1) throw new InvalidOperationException("checkout_session_persistence_conflict");
    }

    public async Task<bool> MatchesCheckoutIntentAsync(
        Guid learnerUserId, Guid creatorProfileId, string providerKey,
        string idempotencyKey, string currencyCode, long grossAmountMinor,
        string productType, string? countryCode, string? providerTransactionId,
        Guid? courseId, CancellationToken ct)
    {
        if (_dataSource is null) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM marketplace_checkout_intents
                WHERE learner_user_id = @learner
                  AND creator_profile_id = @creator
                  AND lower(provider_key) = lower(@provider)
                  AND idempotency_key = @key
                  AND upper(currency_code) = upper(@currency)
                  AND gross_amount_minor = @amount
                  AND product_type = @product
                  AND country_code IS NOT DISTINCT FROM @country::char(2)
                  AND course_id IS NOT DISTINCT FROM @course_id
                  AND status IN ('created','captured')
                  AND (provider_transaction_id IS NULL
                       OR provider_transaction_id = @provider_tx)
            );
            """, connection);
        command.Parameters.AddWithValue("learner", learnerUserId);
        command.Parameters.AddWithValue("creator", creatorProfileId);
        command.Parameters.AddWithValue("provider", providerKey.Trim());
        command.Parameters.AddWithValue("key", idempotencyKey.Trim());
        command.Parameters.AddWithValue("currency", currencyCode.Trim().ToUpperInvariant());
        command.Parameters.AddWithValue("amount", grossAmountMinor);
        command.Parameters.AddWithValue("product", productType);
        command.Parameters.AddWithValue("country", (object?)countryCode?.Trim().ToUpperInvariant() ?? DBNull.Value);
        command.Parameters.AddWithValue("provider_tx", (object?)providerTransactionId ?? DBNull.Value);
        command.Parameters.AddWithValue("course_id", (object?)courseId ?? DBNull.Value);
        return (bool)(await command.ExecuteScalarAsync(ct) ?? false);
    }

    public async Task<bool> MarkCheckoutIntentTerminalAsync(
        string idempotencyKey, string providerTransactionId, string status,
        CancellationToken ct)
    {
        if (_dataSource is null) return false;
        if (status is not ("failed" or "cancelled")) return false;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE marketplace_checkout_intents
            SET status = @status,
                provider_transaction_id = @provider_tx,
                updated_at = now()
            WHERE idempotency_key = @key
              AND (status = 'created' OR status = @status)
              AND (provider_transaction_id IS NULL OR provider_transaction_id = @provider_tx);
            """, connection);
        command.Parameters.AddWithValue("status", status);
        command.Parameters.AddWithValue("key", idempotencyKey.Trim());
        command.Parameters.AddWithValue("provider_tx", providerTransactionId);
        return await command.ExecuteNonQueryAsync(ct) == 1;
    }

    public async Task MarkCheckoutIntentCapturedAsync(
        string idempotencyKey, string providerTransactionId, Guid paymentTransactionId,
        CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand("""
            UPDATE marketplace_checkout_intents
            SET status = 'captured',
                provider_transaction_id = @provider_tx,
                payment_transaction_id = @payment_tx,
                updated_at = now()
            WHERE idempotency_key = @key
              AND status IN ('created','captured')
              AND (provider_transaction_id IS NULL OR provider_transaction_id = @provider_tx)
              AND (payment_transaction_id IS NULL OR payment_transaction_id = @payment_tx);
            """, connection);
        command.Parameters.AddWithValue("key", idempotencyKey.Trim());
        command.Parameters.AddWithValue("provider_tx", providerTransactionId);
        command.Parameters.AddWithValue("payment_tx", paymentTransactionId);
        var changed = await command.ExecuteNonQueryAsync(ct);
        if (changed != 1) throw new InvalidOperationException("checkout_intent_capture_conflict");
    }

    // ---------- Payment transactions & commission ledger ----------

    public async Task<(PaymentTransactionRecord? Tx, CommissionEntryRecord? Entry, string? Error)> RecordCapturedPaymentAsync(
        Guid? learnerUserId,
        Guid creatorProfileId,
        string providerKey,
        string? providerTransactionId,
        string idempotencyKey,
        string currencyCode,
        long grossAmountMinor,
        string productType,
        string? countryCode,
        JsonObject? metadata,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, null, "database_unavailable");
        if (string.IsNullOrWhiteSpace(idempotencyKey) || idempotencyKey.Length > 128)
            return (null, null, "invalid_idempotency_key");
        if (grossAmountMinor <= 0) return (null, null, "invalid_amount");
        if (string.IsNullOrWhiteSpace(providerTransactionId) || providerTransactionId.Length > 256)
            return (null, null, "invalid_provider_transaction_id");
        if (string.IsNullOrWhiteSpace(currencyCode) || currencyCode.Length != 3)
            return (null, null, "invalid_currency");

        var currency = currencyCode.Trim().ToUpperInvariant();
        var meta = metadata ?? new JsonObject();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            // Idempotency: return existing if same key already processed
            await using (var existing = new NpgsqlCommand("""
                SELECT id, learner_user_id, creator_profile_id, provider_key, provider_transaction_id,
                       idempotency_key, currency_code, gross_amount_minor, refunded_amount_minor,
                       status, metadata, created_at, updated_at
                FROM marketplace_payment_transactions
                WHERE idempotency_key = @key
                FOR UPDATE;
                """, connection, transaction))
            {
                existing.Parameters.AddWithValue("key", idempotencyKey.Trim());
                await using var reader = await existing.ExecuteReaderAsync(ct);
                if (await reader.ReadAsync(ct))
                {
                    var existingTx = ReadTransaction(reader);
                    await reader.CloseAsync();

                    if (!IsSameCapturedPaymentIntent(
                        existingTx, learnerUserId, creatorProfileId, providerKey,
                        providerTransactionId, currency, grossAmountMinor))
                    {
                        await transaction.RollbackAsync(ct);
                        return (null, null, "idempotency_key_conflict");
                    }

                    CommissionEntryRecord? existingEntry = null;
                    await using (var entryCmd = new NpgsqlCommand("""
                        SELECT id, transaction_id, creator_profile_id, rule_id, currency_code,
                               gross_amount_minor, platform_amount_minor, creator_amount_minor,
                               status, available_at, created_at
                        FROM marketplace_commission_entries
                        WHERE transaction_id = @tx_id
                        LIMIT 1;
                        """, connection, transaction))
                    {
                        entryCmd.Parameters.AddWithValue("tx_id", existingTx.Id);
                        await using var er = await entryCmd.ExecuteReaderAsync(ct);
                        if (await er.ReadAsync(ct))
                            existingEntry = ReadCommissionEntry(er);
                    }

                    await transaction.CommitAsync(ct);
                    return (existingTx, existingEntry, null);
                }
                await reader.CloseAsync();
            }

            // Serialize captures that claim the same provider transaction, even when
            // a webhook is replayed with a different platform idempotency key.
            var providerTransactionLockKey = BuildProviderTransactionLockKey(
                providerKey, providerTransactionId);
            await using (var providerLock = new NpgsqlCommand(
                "SELECT pg_advisory_xact_lock(hashtextextended(@lock_key, 0));",
                connection, transaction))
            {
                providerLock.Parameters.AddWithValue("lock_key", providerTransactionLockKey);
                await providerLock.ExecuteNonQueryAsync(ct);
            }

            await using (var duplicateProviderTransaction = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM marketplace_payment_transactions
                    WHERE lower(provider_key) = lower(@provider)
                      AND provider_transaction_id = @provider_tx);
                """, connection, transaction))
            {
                duplicateProviderTransaction.Parameters.AddWithValue("provider", providerKey.Trim());
                duplicateProviderTransaction.Parameters.AddWithValue("provider_tx", providerTransactionId.Trim());
                if ((bool)(await duplicateProviderTransaction.ExecuteScalarAsync(ct) ?? false))
                {
                    await transaction.RollbackAsync(ct);
                    return (null, null, "provider_transaction_reused");
                }
            }

            var rule = await ResolveCommissionRuleAsync(
                creatorProfileId, countryCode, productType, DateTimeOffset.UtcNow, ct);
            var bps = rule?.CommissionBasisPoints ?? 2000; // default 20% if no rule
            var (platformAmt, creatorAmt) = CalculateSplit(grossAmountMinor, bps);

            var txId = Guid.NewGuid();
            DateTime createdAt;
            await using (var insertTx = new NpgsqlCommand("""
                INSERT INTO marketplace_payment_transactions (
                    id, learner_user_id, creator_profile_id, provider_key, provider_transaction_id,
                    idempotency_key, currency_code, gross_amount_minor, refunded_amount_minor,
                    status, metadata, created_at, updated_at)
                VALUES (
                    @id, @learner, @creator, @provider, @provider_tx,
                    @idem, @currency, @gross, 0,
                    'captured', @meta::jsonb, now(), now())
                RETURNING created_at, updated_at;
                """, connection, transaction))
            {
                insertTx.Parameters.AddWithValue("id", txId);
                insertTx.Parameters.AddWithValue("learner", (object?)learnerUserId ?? DBNull.Value);
                insertTx.Parameters.AddWithValue("creator", creatorProfileId);
                insertTx.Parameters.AddWithValue("provider", providerKey.Trim());
                insertTx.Parameters.AddWithValue("provider_tx", (object?)providerTransactionId ?? DBNull.Value);
                insertTx.Parameters.AddWithValue("idem", idempotencyKey.Trim());
                insertTx.Parameters.AddWithValue("currency", currency);
                insertTx.Parameters.AddWithValue("gross", grossAmountMinor);
                insertTx.Parameters.AddWithValue("meta", meta.ToJsonString());

                await using var reader = await insertTx.ExecuteReaderAsync(ct);
                await reader.ReadAsync(ct);
                createdAt = reader.GetDateTime(0);
                var updatedAt = reader.GetDateTime(1);
                await reader.CloseAsync();

                var entryId = Guid.NewGuid();
                var availableAt = DateTime.UtcNow.AddDays(14); // hold period
                await using var insertEntry = new NpgsqlCommand("""
                    INSERT INTO marketplace_commission_entries (
                        id, transaction_id, creator_profile_id, rule_id, currency_code,
                        gross_amount_minor, platform_amount_minor, creator_amount_minor,
                        status, available_at, created_at)
                    VALUES (
                        @id, @tx_id, @creator, @rule_id, @currency,
                        @gross, @platform, @creator_amt,
                        'pending', @available, now())
                    RETURNING created_at;
                    """, connection, transaction);
                insertEntry.Parameters.AddWithValue("id", entryId);
                insertEntry.Parameters.AddWithValue("tx_id", txId);
                insertEntry.Parameters.AddWithValue("creator", creatorProfileId);
                insertEntry.Parameters.AddWithValue("rule_id", (object?)rule?.Id ?? DBNull.Value);
                insertEntry.Parameters.AddWithValue("currency", currency);
                insertEntry.Parameters.AddWithValue("gross", grossAmountMinor);
                insertEntry.Parameters.AddWithValue("platform", platformAmt);
                insertEntry.Parameters.AddWithValue("creator_amt", creatorAmt);
                insertEntry.Parameters.AddWithValue("available", availableAt);

                var entryCreated = (DateTime)(await insertEntry.ExecuteScalarAsync(ct) ?? DateTime.UtcNow);

                await transaction.CommitAsync(ct);

                var tx = new PaymentTransactionRecord(
                    txId, learnerUserId, creatorProfileId, providerKey.Trim(), providerTransactionId,
                    idempotencyKey.Trim(), currency, grossAmountMinor, 0, "captured", meta,
                    new DateTimeOffset(DateTime.SpecifyKind(createdAt, DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc)));

                var entry = new CommissionEntryRecord(
                    entryId, txId, creatorProfileId, rule?.Id, currency,
                    grossAmountMinor, platformAmt, creatorAmt, "pending",
                    new DateTimeOffset(DateTime.SpecifyKind(availableAt, DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(entryCreated, DateTimeKind.Utc)));

                return (tx, entry, null);
            }
        }
        catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            await transaction.RollbackAsync(ct);
            // Concurrent insert with same idempotency key — retry read
            return await RecordCapturedPaymentAsync(
                learnerUserId, creatorProfileId, providerKey, providerTransactionId,
                idempotencyKey, currencyCode, grossAmountMinor, productType, countryCode, metadata, ct);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    /// <summary>
    /// Local ledger-only refunds are safe exclusively for the deterministic sandbox adapter.
    /// Live providers must complete a provider-side refund before the ledger can be updated.
    /// </summary>
    public static string BuildProviderTransactionLockKey(string providerKey, string providerTransactionId)
    {
        if (string.IsNullOrWhiteSpace(providerKey) || providerKey.Length > 80)
            throw new ArgumentException("A valid provider key is required.", nameof(providerKey));
        if (string.IsNullOrWhiteSpace(providerTransactionId) || providerTransactionId.Length > 256)
            throw new ArgumentException("A valid provider transaction ID is required.", nameof(providerTransactionId));

        return $"marketplace-provider-tx:{providerKey.Trim().ToLowerInvariant()}:{providerTransactionId.Trim()}";
    }

    public static bool SupportsLocalLedgerRefund(string? providerKey)
        => string.Equals(providerKey?.Trim(), "sandbox", StringComparison.OrdinalIgnoreCase);

    public async Task<(PaymentTransactionRecord? Tx, string? Error)> ApplyRefundAsync(
        Guid transactionId,
        long refundAmountMinor,
        string reason,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (refundAmountMinor <= 0) return (null, "invalid_refund_amount");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            PaymentTransactionRecord? tx = null;
            await using (var lockCmd = new NpgsqlCommand("""
                SELECT id, learner_user_id, creator_profile_id, provider_key, provider_transaction_id,
                       idempotency_key, currency_code, gross_amount_minor, refunded_amount_minor,
                       status, metadata, created_at, updated_at
                FROM marketplace_payment_transactions
                WHERE id = @id
                FOR UPDATE;
                """, connection, transaction))
            {
                lockCmd.Parameters.AddWithValue("id", transactionId);
                await using var reader = await lockCmd.ExecuteReaderAsync(ct);
                if (!await reader.ReadAsync(ct))
                {
                    await reader.CloseAsync();
                    await transaction.RollbackAsync(ct);
                    return (null, "transaction_not_found");
                }
                tx = ReadTransaction(reader);
                await reader.CloseAsync();
            }

            if (tx.Status is "failed" or "cancelled")
            {
                await transaction.RollbackAsync(ct);
                return (null, "transaction_not_refundable");
            }

            // Never mark a live payment as refunded without executing a refund at its provider.
            // A provider-specific refund workflow must be implemented before enabling live refunds.
            if (!SupportsLocalLedgerRefund(tx.ProviderKey))
            {
                await transaction.RollbackAsync(ct);
                return (null, "provider_refund_not_supported");
            }
            if (string.IsNullOrWhiteSpace(tx.ProviderTransactionId)
                || tx.Status is not ("captured" or "partially_refunded"))
            {
                await transaction.RollbackAsync(ct);
                return (null, "transaction_not_refundable");
            }

            var remaining = tx.GrossAmountMinor - tx.RefundedAmountMinor;
            if (refundAmountMinor > remaining)
            {
                await transaction.RollbackAsync(ct);
                return (null, "refund_exceeds_remaining");
            }

            var newRefunded = tx.RefundedAmountMinor + refundAmountMinor;
            var newStatus = newRefunded >= tx.GrossAmountMinor ? "refunded" : "partially_refunded";

            await using (var update = new NpgsqlCommand("""
                UPDATE marketplace_payment_transactions
                SET refunded_amount_minor = @refunded,
                    status = @status,
                    updated_at = now(),
                    metadata = metadata || @meta::jsonb
                WHERE id = @id
                RETURNING updated_at;
                """, connection, transaction))
            {
                update.Parameters.AddWithValue("id", transactionId);
                update.Parameters.AddWithValue("refunded", newRefunded);
                update.Parameters.AddWithValue("status", newStatus);
                var metaPatch = new JsonObject
                {
                    ["last_refund_reason"] = reason,
                    ["last_refund_amount_minor"] = refundAmountMinor,
                    ["last_refund_at"] = DateTimeOffset.UtcNow.ToString("O")
                };
                update.Parameters.AddWithValue("meta", metaPatch.ToJsonString());
                var updatedAt = (DateTime)(await update.ExecuteScalarAsync(ct) ?? DateTime.UtcNow);

                // Reverse commission proportionally on full refund; mark reversed
                if (newStatus == "refunded")
                {
                    await using var reverse = new NpgsqlCommand("""
                        UPDATE marketplace_commission_entries
                        SET status = 'reversed'
                        WHERE transaction_id = @tx_id AND status IN ('pending', 'available', 'held');
                        """, connection, transaction);
                    reverse.Parameters.AddWithValue("tx_id", transactionId);
                    await reverse.ExecuteNonQueryAsync(ct);
                }

                await transaction.CommitAsync(ct);

                return (tx with
                {
                    RefundedAmountMinor = newRefunded,
                    Status = newStatus,
                    UpdatedAt = new DateTimeOffset(DateTime.SpecifyKind(updatedAt, DateTimeKind.Utc))
                }, null);
            }
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<(PaymentTransactionRecord? Tx, string? Error)> MarkFailedOrCancelledAsync(
        Guid transactionId,
        string newStatus,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (newStatus is not ("failed" or "cancelled"))
            return (null, "invalid_status");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            await using var cmd = new NpgsqlCommand("""
                UPDATE marketplace_payment_transactions
                SET status = @status, updated_at = now()
                WHERE id = @id AND status IN ('created', 'pending', 'authorized')
                RETURNING id, learner_user_id, creator_profile_id, provider_key, provider_transaction_id,
                          idempotency_key, currency_code, gross_amount_minor, refunded_amount_minor,
                          status, metadata, created_at, updated_at;
                """, connection, transaction);
            cmd.Parameters.AddWithValue("id", transactionId);
            cmd.Parameters.AddWithValue("status", newStatus);

            await using var reader = await cmd.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct))
            {
                await reader.CloseAsync();
                await transaction.RollbackAsync(ct);
                return (null, "transaction_not_found_or_not_cancellable");
            }
            var tx = ReadTransaction(reader);
            await reader.CloseAsync();
            await transaction.CommitAsync(ct);
            return (tx, null);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public async Task<(CreatorEarningLedgerPage? Page, string? Error)> ListCreatorEarningsAsync(
        Guid creatorProfileId,
        string currencyCode,
        DateTimeOffset? createdFrom,
        DateTimeOffset? createdTo,
        int page,
        int pageSize,
        CancellationToken ct)
    {
        var currency = currencyCode.Trim().ToUpperInvariant();
        if (currency.Length != 3 || !currency.All(char.IsAsciiLetter))
            return (null, "invalid_currency");
        if (createdFrom is not null && createdTo is not null
            && (createdFrom.Value >= createdTo.Value
                || createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366)))
            return (null, "invalid_date_range");
        if (page < 1 || pageSize is < 1 or > 100)
            return (null, "invalid_pagination");
        if (_dataSource is null) return (null, "database_unavailable");

        var offset = (long)(page - 1) * pageSize;
        var fromUtc = createdFrom?.ToUniversalTime();
        var toUtc = createdTo?.ToUniversalTime();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        const string predicate = """
            WHERE creator_profile_id = @creator AND currency_code = @currency
              AND (@created_from IS NULL OR created_at >= @created_from)
              AND (@created_to IS NULL OR created_at < @created_to)
            """;
        long totalCount;
        await using (var count = new NpgsqlCommand(
            $"SELECT COUNT(*) FROM marketplace_commission_entries {predicate};", connection))
        {
            count.Parameters.AddWithValue("creator", creatorProfileId);
            count.Parameters.AddWithValue("currency", currency);
            count.Parameters.Add(new NpgsqlParameter("created_from", NpgsqlDbType.TimestampTz)
                { Value = (object?)fromUtc ?? DBNull.Value });
            count.Parameters.Add(new NpgsqlParameter("created_to", NpgsqlDbType.TimestampTz)
                { Value = (object?)toUtc ?? DBNull.Value });
            totalCount = Convert.ToInt64(await count.ExecuteScalarAsync(ct));
        }

        var items = new List<CreatorEarningLedgerRecord>();
        await using (var command = new NpgsqlCommand($"""
            SELECT id, transaction_id, currency_code, gross_amount_minor,
                   platform_amount_minor, creator_amount_minor, status,
                   available_at, created_at
            FROM marketplace_commission_entries
            {predicate}
            ORDER BY created_at DESC, id DESC
            LIMIT @limit OFFSET @offset;
            """, connection))
        {
            command.Parameters.AddWithValue("creator", creatorProfileId);
            command.Parameters.AddWithValue("currency", currency);
            command.Parameters.Add(new NpgsqlParameter("created_from", NpgsqlDbType.TimestampTz)
                { Value = (object?)fromUtc ?? DBNull.Value });
            command.Parameters.Add(new NpgsqlParameter("created_to", NpgsqlDbType.TimestampTz)
                { Value = (object?)toUtc ?? DBNull.Value });
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.Add(new NpgsqlParameter("offset", NpgsqlDbType.Bigint)
                { Value = offset });
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new CreatorEarningLedgerRecord(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                    reader.GetInt64(3), reader.GetInt64(4), reader.GetInt64(5),
                    reader.GetString(6),
                    reader.IsDBNull(7) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(7), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
            }
        }
        return (new CreatorEarningLedgerPage(items, totalCount, page, pageSize), null);
    }

    public async Task<(BillingReconciliationReport? Report, string? Error)> GetBillingReconciliationReportAsync(
        int issueLimit, CancellationToken ct)
    {
        if (issueLimit is < 1 or > 500) return (null, "invalid_issue_limit");
        if (_dataSource is null) return (null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        const string countsSql = """
            SELECT
              (SELECT COUNT(*) FROM marketplace_payment_transactions t
               WHERE t.status IN ('captured', 'partially_refunded', 'refunded')
                 AND NOT EXISTS (SELECT 1 FROM marketplace_commission_entries c WHERE c.transaction_id = t.id)),
              (SELECT COUNT(*) FROM marketplace_commission_entries c
               WHERE NOT EXISTS (SELECT 1 FROM marketplace_payment_transactions t WHERE t.id = c.transaction_id)),
              (SELECT COUNT(*) FROM (
                 SELECT lower(provider_key), provider_transaction_id
                 FROM marketplace_payment_transactions
                 WHERE provider_transaction_id IS NOT NULL AND btrim(provider_transaction_id) <> ''
                 GROUP BY lower(provider_key), provider_transaction_id HAVING COUNT(*) > 1
               ) duplicates),
              (SELECT COUNT(*) FROM (SELECT transaction_id FROM marketplace_commission_entries
               GROUP BY transaction_id HAVING COUNT(*) > 1) duplicate_commissions),
              (SELECT COUNT(*) FROM marketplace_commission_entries c
               JOIN marketplace_payment_transactions t ON t.id = c.transaction_id
               WHERE c.gross_amount_minor <> t.gross_amount_minor
                  OR c.platform_amount_minor::numeric + c.creator_amount_minor::numeric <> c.gross_amount_minor::numeric),
              (SELECT COUNT(*) FROM marketplace_payment_transactions
               WHERE refunded_amount_minor > gross_amount_minor);
            """;
        long capturedWithoutCommission;
        long commissionWithoutPayment;
        long duplicateProviderTransactions;
        long duplicateCommissionEntries;
        long commissionSplitMismatches;
        long refundOverGross;
        await using (var counts = new NpgsqlCommand(countsSql, connection))
        await using (var reader = await counts.ExecuteReaderAsync(ct))
        {
            if (!await reader.ReadAsync(ct)) throw new InvalidOperationException("billing_reconciliation_counts_missing");
            capturedWithoutCommission = reader.GetInt64(0);
            commissionWithoutPayment = reader.GetInt64(1);
            duplicateProviderTransactions = reader.GetInt64(2);
            duplicateCommissionEntries = reader.GetInt64(3);
            commissionSplitMismatches = reader.GetInt64(4);
            refundOverGross = reader.GetInt64(5);
        }

        var issues = new List<BillingReconciliationIssue>();
        await using (var command = new NpgsqlCommand("""
            SELECT issue_type, transaction_id, provider_key, provider_transaction_id,
                   currency_code, amount_minor, related_count
            FROM (
              SELECT 'captured_without_commission'::text AS issue_type, t.id AS transaction_id,
                     t.provider_key, t.provider_transaction_id, t.currency_code,
                     t.gross_amount_minor AS amount_minor, NULL::bigint AS related_count, t.created_at
              FROM marketplace_payment_transactions t
              WHERE t.status IN ('captured', 'partially_refunded', 'refunded')
                AND NOT EXISTS (SELECT 1 FROM marketplace_commission_entries c WHERE c.transaction_id = t.id)
              UNION ALL
              SELECT 'commission_without_payment', c.transaction_id, NULL::text, NULL::text,
                     c.currency_code, c.creator_amount_minor, NULL::bigint, c.created_at
              FROM marketplace_commission_entries c
              WHERE NOT EXISTS (SELECT 1 FROM marketplace_payment_transactions t WHERE t.id = c.transaction_id)
              UNION ALL
              SELECT 'duplicate_provider_transaction', (array_agg(t.id ORDER BY t.created_at DESC))[1], MIN(t.provider_key),
                     t.provider_transaction_id, MIN(t.currency_code), NULL::bigint,
                     COUNT(*)::bigint, MAX(t.created_at)
              FROM marketplace_payment_transactions t
              WHERE t.provider_transaction_id IS NOT NULL AND btrim(t.provider_transaction_id) <> ''
              GROUP BY lower(t.provider_key), t.provider_transaction_id
              HAVING COUNT(*) > 1
              UNION ALL
              SELECT 'duplicate_commission_entry', c.transaction_id, NULL::text, NULL::text,
                     MIN(c.currency_code), NULL::bigint, COUNT(*)::bigint, MAX(c.created_at)
              FROM marketplace_commission_entries c
              GROUP BY c.transaction_id
              HAVING COUNT(*) > 1
              UNION ALL
              SELECT 'commission_split_mismatch', c.transaction_id, t.provider_key,
                     t.provider_transaction_id, c.currency_code, c.gross_amount_minor, NULL::bigint, c.created_at
              FROM marketplace_commission_entries c
              JOIN marketplace_payment_transactions t ON t.id = c.transaction_id
              WHERE c.gross_amount_minor <> t.gross_amount_minor
                 OR c.platform_amount_minor::numeric + c.creator_amount_minor::numeric <> c.gross_amount_minor::numeric
              UNION ALL
              SELECT 'refund_over_gross', t.id, t.provider_key, t.provider_transaction_id,
                     t.currency_code, t.refunded_amount_minor - t.gross_amount_minor, NULL::bigint, t.updated_at
              FROM marketplace_payment_transactions t
              WHERE t.refunded_amount_minor > t.gross_amount_minor
            ) findings
            ORDER BY created_at DESC, transaction_id
            LIMIT @limit;
            """, connection))
        {
            command.Parameters.AddWithValue("limit", issueLimit + 1);
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                issues.Add(new BillingReconciliationIssue(
                    reader.GetString(0),
                    reader.IsDBNull(1) ? null : reader.GetGuid(1),
                    reader.IsDBNull(2) ? null : reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetString(3),
                    reader.IsDBNull(4) ? null : reader.GetString(4),
                    reader.IsDBNull(5) ? null : reader.GetInt64(5),
                    reader.IsDBNull(6) ? null : reader.GetInt64(6)));
            }
        }
        var truncated = issues.Count > issueLimit;
        if (truncated) issues.RemoveAt(issues.Count - 1);
        return (new BillingReconciliationReport(
            capturedWithoutCommission, commissionWithoutPayment, duplicateProviderTransactions,
            duplicateCommissionEntries, commissionSplitMismatches, refundOverGross, issues, truncated), null);
    }

    public async Task<(AdminPaymentTransactionPage? Page, string? Error)> ListAdminPaymentTransactionsAsync(
        string? status, string? currencyCode, DateTimeOffset? createdFrom,
        DateTimeOffset? createdTo, int page, int pageSize, CancellationToken ct)
    {
        var normalizedStatus = string.IsNullOrWhiteSpace(status) ? null : status.Trim().ToLowerInvariant();
        if (normalizedStatus is not null
            && normalizedStatus is not ("created" or "pending" or "authorized" or "captured"
                or "failed" or "cancelled" or "partially_refunded" or "refunded"))
            return (null, "invalid_status");
        var normalizedCurrency = string.IsNullOrWhiteSpace(currencyCode)
            ? null : currencyCode.Trim().ToUpperInvariant();
        if (normalizedCurrency is not null
            && (normalizedCurrency.Length != 3 || !normalizedCurrency.All(char.IsAsciiLetter)))
            return (null, "invalid_currency");
        if (createdFrom is not null && createdTo is not null
            && (createdFrom.Value >= createdTo.Value
                || createdTo.Value - createdFrom.Value > TimeSpan.FromDays(366)))
            return (null, "invalid_date_range");
        if (page < 1 || pageSize is < 1 or > 100)
            return (null, "invalid_pagination");
        if (_dataSource is null) return (null, "database_unavailable");

        var offset = (long)(page - 1) * pageSize;
        var fromUtc = createdFrom?.ToUniversalTime();
        var toUtc = createdTo?.ToUniversalTime();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        const string predicate = """
            WHERE (@status IS NULL OR t.status = @status)
              AND (@currency IS NULL OR t.currency_code = @currency)
              AND (@created_from IS NULL OR t.created_at >= @created_from)
              AND (@created_to IS NULL OR t.created_at < @created_to)
            """;
        int totalCount;
        await using (var count = new NpgsqlCommand(
            $"SELECT COUNT(*) FROM marketplace_payment_transactions t {predicate};", connection))
        {
            count.Parameters.Add(new NpgsqlParameter("status", NpgsqlDbType.Text)
                { Value = (object?)normalizedStatus ?? DBNull.Value });
            count.Parameters.Add(new NpgsqlParameter("currency", NpgsqlDbType.Text)
                { Value = (object?)normalizedCurrency ?? DBNull.Value });
            count.Parameters.Add(new NpgsqlParameter("created_from", NpgsqlDbType.TimestampTz)
                { Value = (object?)fromUtc ?? DBNull.Value });
            count.Parameters.Add(new NpgsqlParameter("created_to", NpgsqlDbType.TimestampTz)
                { Value = (object?)toUtc ?? DBNull.Value });
            totalCount = (int)Math.Min(
                Convert.ToInt64(await count.ExecuteScalarAsync(ct)), int.MaxValue);
        }

        var items = new List<AdminPaymentTransactionRecord>();
        await using (var command = new NpgsqlCommand($"""
            SELECT t.id, t.learner_user_id, u.email, t.creator_profile_id,
                   t.provider_key, t.provider_transaction_id, t.idempotency_key,
                   t.currency_code, t.gross_amount_minor, t.refunded_amount_minor,
                   t.status, t.metadata::text, t.created_at, t.updated_at
            FROM marketplace_payment_transactions t
            LEFT JOIN academy_users u ON u.id = t.learner_user_id
            {predicate}
            ORDER BY t.created_at DESC, t.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection))
        {
            command.Parameters.Add(new NpgsqlParameter("status", NpgsqlDbType.Text)
                { Value = (object?)normalizedStatus ?? DBNull.Value });
            command.Parameters.Add(new NpgsqlParameter("currency", NpgsqlDbType.Text)
                { Value = (object?)normalizedCurrency ?? DBNull.Value });
            command.Parameters.Add(new NpgsqlParameter("created_from", NpgsqlDbType.TimestampTz)
                { Value = (object?)fromUtc ?? DBNull.Value });
            command.Parameters.Add(new NpgsqlParameter("created_to", NpgsqlDbType.TimestampTz)
                { Value = (object?)toUtc ?? DBNull.Value });
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.Add(new NpgsqlParameter("offset", NpgsqlDbType.Bigint)
                { Value = offset });
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new AdminPaymentTransactionRecord(
                    reader.GetGuid(0),
                    reader.IsDBNull(1) ? null : reader.GetGuid(1),
                    reader.IsDBNull(2) ? null : reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetGuid(3),
                    reader.GetString(4),
                    reader.IsDBNull(5) ? null : reader.GetString(5),
                    reader.GetString(6),
                    reader.GetString(7),
                    reader.GetInt64(8),
                    reader.GetInt64(9),
                    reader.GetString(10),
                    JsonNode.Parse(reader.GetString(11)) as JsonObject ?? new JsonObject(),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))));
            }
        }
        return (new AdminPaymentTransactionPage(items, totalCount, page, pageSize), null);
    }

    // ---------- Payout requests ----------

    public async Task<(PayoutRequestRecord? Request, string? Error)> CreatePayoutRequestAsync(
        Guid creatorProfileId,
        string currencyCode,
        long amountMinor,
        string payoutProvider,
        string destinationReference,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (amountMinor <= 0) return (null, "invalid_amount");

        if (!TryNormalizeCurrencyCode(currencyCode, out var currency) || currency is null)
            return (null, "invalid_currency");

        var provider = payoutProvider?.Trim();
        if (string.IsNullOrWhiteSpace(provider) || provider.Length > 64)
            return (null, "invalid_provider");

        var destination = destinationReference?.Trim();
        if (string.IsNullOrWhiteSpace(destination) || destination.Length > 256)
            return (null, "invalid_destination");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);

        // Serialize reservations for this creator/currency pair. The transaction-scoped
        // advisory lock prevents two concurrent requests from spending the same balance.
        await using (var reservationLock = new NpgsqlCommand("""
            SELECT pg_advisory_xact_lock(hashtextextended(@lock_key, 0));
            """, connection, transaction))
        {
            reservationLock.Parameters.AddWithValue(
                "lock_key", $"{creatorProfileId:N}:{currency}");
            await reservationLock.ExecuteNonQueryAsync(ct);
        }

        long available;
        await using (var balanceCommand = new NpgsqlCommand("""
            SELECT COALESCE(SUM(creator_amount_minor), 0)::bigint
            FROM marketplace_commission_entries
            WHERE creator_profile_id = @creator
              AND currency_code = @currency
              AND status = 'available';
            """, connection, transaction))
        {
            balanceCommand.Parameters.AddWithValue("creator", creatorProfileId);
            balanceCommand.Parameters.AddWithValue("currency", currency);
            available = Convert.ToInt64(await balanceCommand.ExecuteScalarAsync(ct));
        }

        long pending;
        await using (var pendingCommand = new NpgsqlCommand("""
            SELECT COALESCE(SUM(amount_minor), 0)::bigint
            FROM creator_payout_requests
            WHERE creator_profile_id = @creator
              AND currency_code = @currency
              AND status IN ('requested', 'under_review', 'approved', 'processing');
            """, connection, transaction))
        {
            pendingCommand.Parameters.AddWithValue("creator", creatorProfileId);
            pendingCommand.Parameters.AddWithValue("currency", currency);
            pending = Convert.ToInt64(await pendingCommand.ExecuteScalarAsync(ct));
        }

        if (pending >= available || amountMinor > available - pending)
        {
            await transaction.RollbackAsync(ct);
            return (null, "insufficient_available_balance");
        }

        var id = Guid.NewGuid();
        DateTime created;
        DateTime updated;
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO creator_payout_requests (
                id, creator_profile_id, currency_code, amount_minor,
                payout_provider, destination_reference, status, created_at, updated_at)
            VALUES (
                @id, @creator, @currency, @amount,
                @provider, @dest, 'requested', now(), now())
            RETURNING created_at, updated_at;
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("creator", creatorProfileId);
            insert.Parameters.AddWithValue("currency", currency);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("provider", provider);
            insert.Parameters.AddWithValue("dest", destination);

            await using var reader = await insert.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct))
                throw new InvalidOperationException("Payout request insert returned no row.");

            created = reader.GetDateTime(0);
            updated = reader.GetDateTime(1);
        }

        await transaction.CommitAsync(ct);

        return (new PayoutRequestRecord(
            id, creatorProfileId, currency, amountMinor, provider,
            destination, "requested", null, null,
            new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(updated, DateTimeKind.Utc))), null);
    }

    public static bool IsValidAdminPayoutPagination(int page, int pageSize)
        => page >= 1 && pageSize is >= 1 and <= 100;

    public static bool TryNormalizeAdminPayoutStatusFilter(
        string? value, out string? normalized)
    {
        normalized = null;
        var candidate = value?.Trim().ToLowerInvariant();
        if (string.IsNullOrEmpty(candidate) || candidate == "all")
            return true;
        if (candidate is not ("requested" or "under_review" or "approved" or "processing"))
            return false;
        normalized = candidate;
        return true;
    }

    public async Task<(AdminPayoutRequestPage? Page, string? Error)> ListOpenPayoutRequestsWithStatusAsync(
        int page,
        int pageSize,
        string? statusFilter,
        CancellationToken ct)
    {
        if (!IsValidAdminPayoutPagination(page, pageSize))
            return (null, "invalid_pagination");
        if (!TryNormalizeAdminPayoutStatusFilter(statusFilter, out statusFilter))
            return (null, "invalid_status_filter");
        if (_dataSource is null)
            return (null, "database_unavailable");

        try
        {
            var offset = (long)(page - 1) * pageSize;
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            long totalCount;
            await using (var count = new NpgsqlCommand("""
                SELECT COUNT(*)
                FROM creator_payout_requests
                WHERE status IN ('requested', 'under_review', 'approved', 'processing')
                  AND (@status IS NULL OR status = @status);
                """, connection))
            {
                count.Parameters.AddWithValue("status", (object?)statusFilter ?? DBNull.Value);
                totalCount = Convert.ToInt64(await count.ExecuteScalarAsync(ct));
            }

            var requests = new List<PayoutRequestRecord>();
            await using (var cmd = new NpgsqlCommand("""
                SELECT id, creator_profile_id, currency_code, amount_minor, payout_provider,
                       destination_reference, status, reviewed_by, provider_payout_reference,
                       created_at, updated_at
                FROM creator_payout_requests
                WHERE status IN ('requested', 'under_review', 'approved', 'processing')
                  AND (@status IS NULL OR status = @status)
                ORDER BY created_at ASC, id ASC
                LIMIT @limit OFFSET @offset;
                """, connection))
            {
                cmd.Parameters.AddWithValue("status", (object?)statusFilter ?? DBNull.Value);
                cmd.Parameters.AddWithValue("limit", pageSize);
                cmd.Parameters.AddWithValue("offset", offset);
                await using var reader = await cmd.ExecuteReaderAsync(ct);
                while (await reader.ReadAsync(ct))
                {
                    requests.Add(new PayoutRequestRecord(
                        reader.GetGuid(0),
                        reader.GetGuid(1),
                        reader.GetString(2),
                        reader.GetInt64(3),
                        reader.GetString(4),
                        reader.GetString(5),
                        reader.GetString(6),
                        reader.IsDBNull(7) ? null : reader.GetGuid(7),
                        reader.IsDBNull(8) ? null : reader.GetString(8),
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
                        new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc))));
                }
            }

            return (new AdminPayoutRequestPage(requests, totalCount, page, pageSize), null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            _logger.LogError(exception, "Unable to load the administrator payout review queue");
            return (null, "database_unavailable");
        }
    }

    public async Task<(CreatorPayoutRequestPage? Page, string? Error)> ListCreatorPayoutRequestsAsync(
        Guid creatorProfileId,
        int page,
        int pageSize,
        CancellationToken ct)
    {
        if (page < 1 || pageSize is < 1 or > 100)
            return (null, "invalid_pagination");
        if (_dataSource is null) return (null, "database_unavailable");

        var offset = (long)(page - 1) * pageSize;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        long totalCount;
        await using (var count = new NpgsqlCommand("""
            SELECT COUNT(*) FROM creator_payout_requests
            WHERE creator_profile_id = @creator;
            """, connection))
        {
            count.Parameters.AddWithValue("creator", creatorProfileId);
            totalCount = Convert.ToInt64(await count.ExecuteScalarAsync(ct));
        }

        var requests = new List<PayoutRequestRecord>();
        await using (var cmd = new NpgsqlCommand("""
            SELECT id, creator_profile_id, currency_code, amount_minor, payout_provider,
                   destination_reference, status, reviewed_by, provider_payout_reference,
                   created_at, updated_at
            FROM creator_payout_requests
            WHERE creator_profile_id = @creator
            ORDER BY created_at DESC, id DESC
            LIMIT @limit OFFSET @offset;
            """, connection))
        {
            cmd.Parameters.AddWithValue("creator", creatorProfileId);
            cmd.Parameters.AddWithValue("limit", pageSize);
            cmd.Parameters.Add(new NpgsqlParameter("offset", NpgsqlDbType.Bigint)
                { Value = offset });
            await using var reader = await cmd.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                requests.Add(new PayoutRequestRecord(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
                    reader.GetInt64(3), reader.GetString(4), reader.GetString(5),
                    reader.GetString(6),
                    reader.IsDBNull(7) ? null : reader.GetGuid(7),
                    reader.IsDBNull(8) ? null : reader.GetString(8),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc))));
            }
        }
        return (new CreatorPayoutRequestPage(requests, totalCount, page, pageSize), null);
    }

    public async Task<(PayoutRequestRecord? Request, string? Error)> CancelCreatorPayoutRequestAsync(
        Guid requestId,
        Guid creatorProfileId,
        CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var cmd = new NpgsqlCommand("""
            UPDATE creator_payout_requests
            SET status = 'cancelled',
                updated_at = now()
            WHERE id = @id
              AND creator_profile_id = @creator
              AND status IN ('requested', 'under_review', 'approved')
            RETURNING id, creator_profile_id, currency_code, amount_minor, payout_provider,
                      destination_reference, status, reviewed_by, provider_payout_reference,
                      created_at, updated_at;
            """, connection);
        cmd.Parameters.AddWithValue("id", requestId);
        cmd.Parameters.AddWithValue("creator", creatorProfileId);

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct))
            return (null, "request_not_found_or_not_cancellable");

        var record = new PayoutRequestRecord(
            reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2),
            reader.GetInt64(3), reader.GetString(4), reader.GetString(5),
            reader.GetString(6),
            reader.IsDBNull(7) ? null : reader.GetGuid(7),
            reader.IsDBNull(8) ? null : reader.GetString(8),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc)));
        return (record, null);
    }

    public static string? ValidatePayoutTransferReference(string status, string? providerPayoutReference)
    {
        var reference = providerPayoutReference?.Trim();
        if (string.Equals(status, "paid", StringComparison.Ordinal)
            && string.IsNullOrWhiteSpace(reference))
            return "provider_payout_reference_required";

        if (reference is { Length: > 256 })
            return "invalid_provider_payout_reference";

        return null;
    }

    public static bool CanTransitionPayoutStatus(string? currentStatus, string? newStatus)
    {
        var current = currentStatus?.Trim().ToLowerInvariant();
        var next = newStatus?.Trim().ToLowerInvariant();
        return (current, next) switch
        {
            ("requested", "under_review" or "approved" or "rejected" or "cancelled") => true,
            ("under_review", "under_review" or "approved" or "rejected" or "cancelled") => true,
            ("approved", "processing" or "rejected" or "cancelled") => true,
            ("processing", "failed") => true,
            _ => false
        };
    }

    public async Task<(PayoutRequestRecord? Request, string? Error)> ReviewPayoutRequestAsync(
        Guid requestId,
        Guid reviewerUserId,
        string newStatus,
        string? providerPayoutReference,
        CancellationToken ct)
    {
        newStatus = newStatus?.Trim().ToLowerInvariant() ?? "";
        if (newStatus is not ("under_review" or "approved" or "processing" or "rejected" or "failed" or "cancelled"))
            return (null, "invalid_status");
        if (_dataSource is null) return (null, "database_unavailable");

        var referenceError = ValidatePayoutTransferReference(newStatus, providerPayoutReference);
        if (referenceError is not null) return (null, referenceError);
        var normalizedReference = string.IsNullOrWhiteSpace(providerPayoutReference)
            ? null
            : providerPayoutReference.Trim();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            string? currentStatus;
            await using (var current = new NpgsqlCommand("""
                SELECT status
                FROM creator_payout_requests
                WHERE id = @id
                FOR UPDATE;
                """, connection, transaction))
            {
                current.Parameters.AddWithValue("id", requestId);
                currentStatus = (string?)await current.ExecuteScalarAsync(ct);
            }

            if (currentStatus is null || !CanTransitionPayoutStatus(currentStatus, newStatus))
            {
                await transaction.RollbackAsync(ct);
                return (null, "request_not_found_or_invalid_transition");
            }

            await using var cmd = new NpgsqlCommand("""
                UPDATE creator_payout_requests
                SET status = @status,
                    reviewed_by = @reviewer,
                    provider_payout_reference = COALESCE(@ref, provider_payout_reference),
                    updated_at = now()
                WHERE id = @id AND status = @current_status
                RETURNING id, creator_profile_id, currency_code, amount_minor, payout_provider,
                          destination_reference, status, reviewed_by, provider_payout_reference,
                          created_at, updated_at;
                """, connection, transaction);
            cmd.Parameters.AddWithValue("id", requestId);
            cmd.Parameters.AddWithValue("current_status", currentStatus);
            cmd.Parameters.AddWithValue("status", newStatus);
            cmd.Parameters.AddWithValue("reviewer", reviewerUserId);
            cmd.Parameters.AddWithValue("ref", (object?)normalizedReference ?? DBNull.Value);

            await using var reader = await cmd.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct))
            {
                await reader.CloseAsync();
                await transaction.RollbackAsync(ct);
                return (null, "request_not_found_or_invalid_transition");
            }

            var record = new PayoutRequestRecord(
                reader.GetGuid(0),
                reader.GetGuid(1),
                reader.GetString(2),
                reader.GetInt64(3),
                reader.GetString(4),
                reader.GetString(5),
                reader.GetString(6),
                reader.IsDBNull(7) ? null : reader.GetGuid(7),
                reader.IsDBNull(8) ? null : reader.GetString(8),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
                new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc)));
            await reader.CloseAsync();

            await transaction.CommitAsync(ct);
            return (record, null);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    public static long ClampMinorAmount(decimal amountMinor)
        => amountMinor <= 0m ? 0L
            : amountMinor >= long.MaxValue ? long.MaxValue
            : decimal.ToInt64(decimal.Truncate(amountMinor));

    public static long CalculateSpendableBalance(decimal availableEarningsMinor, decimal activeReservationsMinor)
        => ClampMinorAmount(availableEarningsMinor - activeReservationsMinor);

    public async Task<CreatorEarningsSummaryRecord> GetCreatorEarningsSummaryAsync(
        Guid creatorProfileId, string currencyCode, CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        if (!TryNormalizeCurrencyCode(currencyCode, out var currency) || currency is null)
            throw new ArgumentException("invalid_currency", nameof(currencyCode));

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var cmd = new NpgsqlCommand("""
            SELECT
                COALESCE((SELECT SUM(creator_amount_minor)::numeric
                    FROM marketplace_commission_entries
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status = 'pending'), 0::numeric),
                COALESCE((SELECT SUM(creator_amount_minor)::numeric
                    FROM marketplace_commission_entries
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status = 'held'), 0::numeric),
                COALESCE((SELECT SUM(creator_amount_minor)::numeric
                    FROM marketplace_commission_entries
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status = 'available'), 0::numeric),
                COALESCE((SELECT SUM(creator_amount_minor)::numeric
                    FROM marketplace_commission_entries
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status = 'reversed'), 0::numeric),
                COALESCE((SELECT SUM(amount_minor)::numeric
                    FROM creator_payout_requests
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status IN ('requested', 'under_review', 'approved', 'processing')), 0::numeric),
                COALESCE((SELECT SUM(amount_minor)::numeric
                    FROM creator_payout_requests
                    WHERE creator_profile_id = @creator AND currency_code = @currency
                      AND status = 'paid'), 0::numeric);
            """, connection);
        cmd.Parameters.AddWithValue("creator", creatorProfileId);
        cmd.Parameters.AddWithValue("currency", currency);
        await using var reader = await cmd.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct))
            throw new InvalidOperationException("earnings_summary_unavailable");

        var pending = reader.GetDecimal(0);
        var held = reader.GetDecimal(1);
        var available = reader.GetDecimal(2);
        var reversed = reader.GetDecimal(3);
        var reserved = reader.GetDecimal(4);
        var paidOut = reader.GetDecimal(5);
        return new CreatorEarningsSummaryRecord(
            currency,
            ClampMinorAmount(pending),
            ClampMinorAmount(held),
            ClampMinorAmount(available),
            ClampMinorAmount(reversed),
            ClampMinorAmount(reserved),
            CalculateSpendableBalance(available, reserved),
            ClampMinorAmount(paidOut));
    }

    // ---------- Provider configs (eligibility by country) ----------

    public async Task<(ProviderConfigRecord? Config, string? Error)> UpsertProviderConfigAsync(
        string providerKey,
        string? countryCode,
        string? currencyCode,
        string environment,
        string status,
        string? credentialsSecretReference,
        JsonObject? capabilities,
        CancellationToken ct)
    {
        if (!TryNormalizeProviderKey(providerKey, out var normalizedProviderKey))
            return (null, "invalid_provider_key");
        if (_dataSource is null) return (null, "database_unavailable");
        if (environment is not ("sandbox" or "production"))
            return (null, "invalid_environment");
        if (status is not ("disabled" or "pending_setup" or "testing" or "active" or "suspended"))
            return (null, "invalid_status");

        if (!TryNormalizeCountryCode(countryCode, out var country))
            return (null, "invalid_country_code");
        if (!TryNormalizeCurrencyCode(currencyCode, out var currency))
            return (null, "invalid_currency");
        var caps = capabilities ?? new JsonObject();
        var id = Guid.NewGuid();

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        try
        {
            await using var cmd = new NpgsqlCommand("""
                INSERT INTO payment_provider_configs (
                    id, provider_key, country_code, currency_code, environment,
                    status, credentials_secret_reference, capabilities, created_at)
                VALUES (
                    @id, @key, @country, @currency, @env,
                    @status, @secret_ref, @caps::jsonb, now())
                ON CONFLICT (provider_key, country_code, currency_code, environment)
                DO UPDATE SET
                    status = EXCLUDED.status,
                    credentials_secret_reference = COALESCE(EXCLUDED.credentials_secret_reference, payment_provider_configs.credentials_secret_reference),
                    capabilities = EXCLUDED.capabilities
                RETURNING id, created_at;
                """, connection);
            cmd.Parameters.AddWithValue("id", id);
            cmd.Parameters.AddWithValue("key", normalizedProviderKey);
            cmd.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
            cmd.Parameters.AddWithValue("currency", (object?)currency ?? DBNull.Value);
            cmd.Parameters.AddWithValue("env", environment);
            cmd.Parameters.AddWithValue("status", status);
            cmd.Parameters.AddWithValue("secret_ref", (object?)credentialsSecretReference ?? DBNull.Value);
            cmd.Parameters.AddWithValue("caps", caps.ToJsonString());

            await using var reader = await cmd.ExecuteReaderAsync(ct);
            await reader.ReadAsync(ct);
            var returnedId = reader.GetGuid(0);
            var created = reader.GetDateTime(1);

            return (new ProviderConfigRecord(
                returnedId, normalizedProviderKey, country, currency,
                environment, status, credentialsSecretReference, caps,
                new DateTimeOffset(DateTime.SpecifyKind(created, DateTimeKind.Utc))), null);
        }
        catch (PostgresException)
        {
            return (null, "provider_config_conflict");
        }
    }


    public async Task<(IReadOnlyList<ProviderConfigRecord>? Items, long TotalCount, string? Error)> ListProviderConfigsAsync(
        string? providerKey, string? countryCode, string? currencyCode,
        string? environment, string? status, int page, int pageSize, CancellationToken ct)
    {
        if (page < 1 || page > 1_000_000 || pageSize is < 1 or > 100)
            return (null, 0, "invalid_pagination");
        if (environment is not null && environment is not ("sandbox" or "production"))
            return (null, 0, "invalid_environment");
        if (status is not null && status is not ("disabled" or "pending_setup" or "testing" or "active" or "suspended"))
            return (null, 0, "invalid_status");

        string? key = null;
        if (!string.IsNullOrWhiteSpace(providerKey))
        {
            if (!TryNormalizeProviderKey(providerKey, out var normalizedKey))
                return (null, 0, "invalid_provider_key");
            key = normalizedKey;
        }
        if (!TryNormalizeCountryCode(countryCode, out var country))
            return (null, 0, "invalid_country_code");
        if (!TryNormalizeCurrencyCode(currencyCode, out var currency))
            return (null, 0, "invalid_currency");
        if (_dataSource is null) return (null, 0, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        const string predicate = """
            WHERE (@key IS NULL OR provider_key = @key)
              AND (@country IS NULL OR country_code::text = @country)
              AND (@currency IS NULL OR currency_code::text = @currency)
              AND (@environment IS NULL OR environment = @environment)
              AND (@status IS NULL OR status = @status)
            """;
        long total;
        await using (var count = new NpgsqlCommand($"SELECT count(*) FROM payment_provider_configs {predicate};", connection))
        {
            count.Parameters.Add("key", NpgsqlDbType.Text).Value = (object?)key ?? DBNull.Value;
            count.Parameters.Add("country", NpgsqlDbType.Text).Value = (object?)country ?? DBNull.Value;
            count.Parameters.Add("currency", NpgsqlDbType.Text).Value = (object?)currency ?? DBNull.Value;
            count.Parameters.Add("environment", NpgsqlDbType.Text).Value = (object?)environment ?? DBNull.Value;
            count.Parameters.Add("status", NpgsqlDbType.Text).Value = (object?)status ?? DBNull.Value;
            total = (long)(await count.ExecuteScalarAsync(ct) ?? 0L);
        }

        var items = new List<ProviderConfigRecord>();
        await using (var command = new NpgsqlCommand($"""
            SELECT id, provider_key, country_code, currency_code, environment,
                   status, credentials_secret_reference, capabilities, created_at
            FROM payment_provider_configs
            {predicate}
            ORDER BY country_code NULLS LAST, currency_code NULLS LAST, provider_key, environment
            LIMIT @limit OFFSET @offset;
            """, connection))
        {
            command.Parameters.Add("key", NpgsqlDbType.Text).Value = (object?)key ?? DBNull.Value;
            command.Parameters.Add("country", NpgsqlDbType.Text).Value = (object?)country ?? DBNull.Value;
            command.Parameters.Add("currency", NpgsqlDbType.Text).Value = (object?)currency ?? DBNull.Value;
            command.Parameters.Add("environment", NpgsqlDbType.Text).Value = (object?)environment ?? DBNull.Value;
            command.Parameters.Add("status", NpgsqlDbType.Text).Value = (object?)status ?? DBNull.Value;
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.AddWithValue("offset", (long)(page - 1) * pageSize);
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new ProviderConfigRecord(
                    reader.GetGuid(0), reader.GetString(1),
                    reader.IsDBNull(2) ? null : reader.GetString(2),
                    reader.IsDBNull(3) ? null : reader.GetString(3),
                    reader.GetString(4), reader.GetString(5),
                    reader.IsDBNull(6) ? null : reader.GetString(6),
                    JsonNode.Parse(reader.GetString(7)) as JsonObject ?? new JsonObject(),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc))));
            }
        }
        return (items, total, null);
    }

    public async Task<ProviderConfigRecord?> FindActiveProviderAsync(
        string? countryCode,
        string? currencyCode,
        string environment,
        CancellationToken ct)
    {
        if (!TryNormalizeCountryCode(countryCode, out var country) ||
            !TryNormalizeCurrencyCode(currencyCode, out var currency) ||
            environment is not ("sandbox" or "production"))
            return null;
        if (_dataSource is null) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var cmd = new NpgsqlCommand("""
            SELECT id, provider_key, country_code, currency_code, environment,
                   status, credentials_secret_reference, capabilities, created_at
            FROM payment_provider_configs
            WHERE environment = @env
              AND status = 'active'
              AND (
                    (country_code = @country AND currency_code = @currency)
                 OR (country_code = @country AND currency_code IS NULL)
                 OR (country_code IS NULL AND currency_code = @currency)
                 OR (country_code IS NULL AND currency_code IS NULL)
              )
            ORDER BY
              CASE
                WHEN country_code IS NOT NULL AND currency_code IS NOT NULL THEN 0
                WHEN country_code IS NOT NULL THEN 1
                WHEN currency_code IS NOT NULL THEN 2
                ELSE 3
              END
            LIMIT 1;
            """, connection);
        cmd.Parameters.AddWithValue("env", environment);
        cmd.Parameters.AddWithValue("country", (object?)country ?? DBNull.Value);
        cmd.Parameters.AddWithValue("currency", (object?)currency ?? DBNull.Value);

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        if (!await reader.ReadAsync(ct)) return null;

        var caps = JsonNode.Parse(reader.GetString(7)) as JsonObject ?? new JsonObject();
        return new ProviderConfigRecord(
            reader.GetGuid(0),
            reader.GetString(1),
            reader.IsDBNull(2) ? null : reader.GetString(2),
            reader.IsDBNull(3) ? null : reader.GetString(3),
            reader.GetString(4),
            reader.GetString(5),
            reader.IsDBNull(6) ? null : reader.GetString(6),
            caps,
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc)));
    }

    // Provider keys are stable machine identifiers, not display names or secrets.
    public static bool TryNormalizeProviderKey(string? value, out string normalized)
    {
        normalized = "";
        var candidate = value?.Trim();
        if (string.IsNullOrEmpty(candidate) || candidate.Length > 64 ||
            !candidate.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
            return false;

        normalized = candidate.ToLowerInvariant();
        return true;
    }

    // ---------- Helpers ----------

    private static PaymentTransactionRecord ReadTransaction(NpgsqlDataReader reader)
    {
        var meta = JsonNode.Parse(reader.GetString(10)) as JsonObject ?? new JsonObject();
        return new PaymentTransactionRecord(
            reader.GetGuid(0),
            reader.IsDBNull(1) ? null : reader.GetGuid(1),
            reader.IsDBNull(2) ? null : reader.GetGuid(2),
            reader.GetString(3),
            reader.IsDBNull(4) ? null : reader.GetString(4),
            reader.GetString(5),
            reader.GetString(6),
            reader.GetInt64(7),
            reader.GetInt64(8),
            reader.GetString(9),
            meta,
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(11), DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(12), DateTimeKind.Utc)));
    }

    private static CommissionEntryRecord ReadCommissionEntry(NpgsqlDataReader reader)
    {
        return new CommissionEntryRecord(
            reader.GetGuid(0),
            reader.GetGuid(1),
            reader.GetGuid(2),
            reader.IsDBNull(3) ? null : reader.GetGuid(3),
            reader.GetString(4),
            reader.GetInt64(5),
            reader.GetInt64(6),
            reader.GetInt64(7),
            reader.GetString(8),
            reader.IsDBNull(9) ? null : new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc)),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(10), DateTimeKind.Utc)));
    }
}
