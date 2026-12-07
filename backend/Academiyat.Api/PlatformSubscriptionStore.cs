using Npgsql;
using System.Text.Json.Nodes;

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

public sealed record PlatformSubscriptionHistoryRecord(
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
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record PlatformSubscriptionCaptureResult(
    Guid? SubscriptionId,
    bool AlreadyProcessed,
    string? Error);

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

    public async Task<(IReadOnlyList<PlatformSubscriptionHistoryRecord> Items, string? Error)>
        GetHistoryForUserAsync(Guid userId, int page, int pageSize, CancellationToken ct)
    {
        if (userId == Guid.Empty)
            return (Array.Empty<PlatformSubscriptionHistoryRecord>(), "invalid_user_id");
        if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100)
            return (Array.Empty<PlatformSubscriptionHistoryRecord>(), "invalid_pagination");
        if (_dataSource is null)
            return (Array.Empty<PlatformSubscriptionHistoryRecord>(), "database_unavailable");

        try
        {
            var items = new List<PlatformSubscriptionHistoryRecord>();
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                SELECT s.id, s.plan_id, p.plan_key, s.status, s.provider,
                       s.currency_code, s.amount_minor, s.current_period_start,
                       s.current_period_end, s.cancel_at_period_end,
                       s.created_at, s.updated_at
                FROM platform_user_subscriptions s
                JOIN platform_subscription_plans p ON p.id = s.plan_id
                WHERE s.user_id = @user_id
                ORDER BY s.created_at DESC, s.id DESC
                LIMIT @limit OFFSET @offset;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("limit", pageSize);
            command.Parameters.AddWithValue("offset", (page - 1) * pageSize);

            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                items.Add(new PlatformSubscriptionHistoryRecord(
                    reader.GetGuid(0),
                    reader.GetGuid(1),
                    reader.GetString(2),
                    reader.GetString(3),
                    reader.GetString(4),
                    reader.GetString(5).Trim(),
                    reader.GetInt64(6),
                    reader.IsDBNull(7) ? null : reader.GetFieldValue<DateTimeOffset>(7),
                    reader.IsDBNull(8) ? null : reader.GetFieldValue<DateTimeOffset>(8),
                    reader.GetBoolean(9),
                    reader.GetFieldValue<DateTimeOffset>(10),
                    reader.GetFieldValue<DateTimeOffset>(11)));
            }
            return (items, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (Array.Empty<PlatformSubscriptionHistoryRecord>(), "database_unavailable");
        }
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

    public async Task<(bool Allowed, string? Error)> ConsumeEntitlementQuotaAsync(
        Guid userId,
        string? entitlementKey,
        long units,
        CancellationToken ct)
    {
        if (userId == Guid.Empty) return (false, "invalid_user_id");
        if (!PlatformSubscriptionAdminStore.TryNormalizeEntitlementKey(entitlementKey, out var key))
            return (false, "invalid_entitlement_key");
        if (units <= 0) return (false, "invalid_requested_units");
        if (_dataSource is null) return (false, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var transaction = await connection.BeginTransactionAsync(ct);

            // Lock the subscription and entitlement rows so concurrent requests
            // cannot both pass the same remaining-quota check.
            await using var entitlementCommand = new NpgsqlCommand("""
                SELECT s.id, s.current_period_start, s.current_period_end, e.quota_value
                FROM platform_user_subscriptions s
                JOIN platform_subscription_entitlements e ON e.plan_id = s.plan_id
                WHERE s.user_id = @user_id
                  AND s.status IN ('trialing','active')
                  AND (s.current_period_start IS NULL OR s.current_period_start <= now())
                  AND (s.current_period_end IS NULL OR s.current_period_end > now())
                  AND e.entitlement_key = @key
                  AND e.enabled = true
                ORDER BY s.created_at DESC, s.id DESC
                LIMIT 1
                FOR UPDATE OF s, e;
                """, connection, transaction);
            entitlementCommand.Parameters.AddWithValue("user_id", userId);
            entitlementCommand.Parameters.AddWithValue("key", key!);

            Guid subscriptionId;
            DateTimeOffset? periodStart;
            DateTimeOffset? periodEnd;
            long? quota;
            await using (var reader = await entitlementCommand.ExecuteReaderAsync(ct))
            {
                if (!await reader.ReadAsync(ct))
                    return (false, "entitlement_not_available");

                subscriptionId = reader.GetGuid(0);
                periodStart = reader.IsDBNull(1) ? null : reader.GetFieldValue<DateTimeOffset>(1);
                periodEnd = reader.IsDBNull(2) ? null : reader.GetFieldValue<DateTimeOffset>(2);
                quota = reader.IsDBNull(3) ? null : reader.GetInt64(3);
            }

            if (quota is null)
            {
                await transaction.CommitAsync(ct);
                return (true, null);
            }

            if (periodStart is null || periodEnd is null || periodEnd <= periodStart)
                return (false, "entitlement_period_unavailable");

            await using var usageCommand = new NpgsqlCommand("""
                SELECT used_units
                FROM platform_subscription_entitlement_usage
                WHERE subscription_id = @subscription_id
                  AND entitlement_key = @key
                  AND period_start = @period_start
                  AND period_end = @period_end
                FOR UPDATE;
                """, connection, transaction);
            usageCommand.Parameters.AddWithValue("subscription_id", subscriptionId);
            usageCommand.Parameters.AddWithValue("key", key!);
            usageCommand.Parameters.AddWithValue("period_start", periodStart.Value);
            usageCommand.Parameters.AddWithValue("period_end", periodEnd.Value);
            var existing = await usageCommand.ExecuteScalarAsync(ct);
            var used = existing is null or DBNull ? 0L : Convert.ToInt64(existing);
            if (used > quota.Value - units)
                return (false, "entitlement_quota_exceeded");

            if (existing is null or DBNull)
            {
                await using var insert = new NpgsqlCommand("""
                    INSERT INTO platform_subscription_entitlement_usage
                        (id, subscription_id, entitlement_key, period_start, period_end,
                         used_units, created_at, updated_at)
                    VALUES
                        (@id, @subscription_id, @key, @period_start, @period_end,
                         @units, now(), now());
                    """, connection, transaction);
                insert.Parameters.AddWithValue("id", Guid.NewGuid());
                insert.Parameters.AddWithValue("subscription_id", subscriptionId);
                insert.Parameters.AddWithValue("key", key!);
                insert.Parameters.AddWithValue("period_start", periodStart.Value);
                insert.Parameters.AddWithValue("period_end", periodEnd.Value);
                insert.Parameters.AddWithValue("units", units);
                await insert.ExecuteNonQueryAsync(ct);
            }
            else
            {
                await using var update = new NpgsqlCommand("""
                    UPDATE platform_subscription_entitlement_usage
                    SET used_units = used_units + @units, updated_at = now()
                    WHERE subscription_id = @subscription_id
                      AND entitlement_key = @key
                      AND period_start = @period_start
                      AND period_end = @period_end;
                    """, connection, transaction);
                update.Parameters.AddWithValue("subscription_id", subscriptionId);
                update.Parameters.AddWithValue("key", key!);
                update.Parameters.AddWithValue("period_start", periodStart.Value);
                update.Parameters.AddWithValue("period_end", periodEnd.Value);
                update.Parameters.AddWithValue("units", units);
                await update.ExecuteNonQueryAsync(ct);
            }

            await transaction.CommitAsync(ct);
            return (true, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (false, "database_unavailable");
        }
    }

    public async Task ReleaseEntitlementQuotaAsync(
        Guid userId,
        string entitlementKey,
        long units,
        CancellationToken ct)
    {
        if (userId == Guid.Empty || units <= 0
            || !PlatformSubscriptionAdminStore.TryNormalizeEntitlementKey(entitlementKey, out var key)
            || _dataSource is null)
            return;

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var transaction = await connection.BeginTransactionAsync(ct);
            await using var command = new NpgsqlCommand("""
                WITH current_subscription AS (
                    SELECT s.id, s.current_period_start, s.current_period_end
                    FROM platform_user_subscriptions s
                    WHERE s.user_id = @user_id
                      AND s.status IN ('trialing','active')
                      AND (s.current_period_start IS NULL OR s.current_period_start <= now())
                      AND (s.current_period_end IS NULL OR s.current_period_end > now())
                    ORDER BY s.created_at DESC, s.id DESC
                    LIMIT 1
                    FOR UPDATE
                )
                UPDATE platform_subscription_entitlement_usage u
                SET used_units = GREATEST(0, u.used_units - @units),
                    updated_at = now()
                FROM current_subscription s
                WHERE u.subscription_id = s.id
                  AND u.entitlement_key = @key
                  AND u.period_start = s.current_period_start
                  AND u.period_end = s.current_period_end;
                """, connection, transaction);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("key", key!);
            command.Parameters.AddWithValue("units", units);
            await command.ExecuteNonQueryAsync(ct);
            await transaction.CommitAsync(ct);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            // A failed compensation must not hide the original endpoint result.
        }
    }

    public async Task<(bool Updated, string? Error)> SetCancelAtPeriodEndAsync(
        Guid userId, bool cancelAtPeriodEnd, CancellationToken ct)
    {
        if (userId == Guid.Empty) return (false, "invalid_user_id");
        if (_dataSource is null) return (false, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var command = new NpgsqlCommand("""
                UPDATE platform_user_subscriptions
                SET cancel_at_period_end = @cancel,
                    updated_at = now()
                WHERE id = (
                    SELECT id
                    FROM platform_user_subscriptions
                    WHERE user_id = @user_id
                      AND status IN ('trialing','active','past_due')
                      AND current_period_end IS NOT NULL AND current_period_end > now()
                    ORDER BY created_at DESC, id DESC
                    LIMIT 1
                    FOR UPDATE
                )
                AND cancel_at_period_end IS DISTINCT FROM @cancel
                RETURNING id;
                """, connection);
            command.Parameters.AddWithValue("user_id", userId);
            command.Parameters.AddWithValue("cancel", cancelAtPeriodEnd);
            var updated = await command.ExecuteScalarAsync(ct);
            if (updated is not null) return (true, null);

            await using var check = new NpgsqlCommand("""
                SELECT cancel_at_period_end
                FROM platform_user_subscriptions
                WHERE user_id = @user_id
                  AND status IN ('trialing','active','past_due')
                  AND current_period_end IS NOT NULL AND current_period_end > now()
                ORDER BY created_at DESC, id DESC
                LIMIT 1;
                """, connection);
            check.Parameters.AddWithValue("user_id", userId);
            var current = await check.ExecuteScalarAsync(ct);
            if (current is bool currentValue && currentValue == cancelAtPeriodEnd)
                return (true, null);
            return (false, "active_subscription_not_found");
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (false, "database_unavailable");
        }
    }


    public async Task<PlatformSubscriptionCaptureResult> ActivateFromVerifiedCheckoutAsync(
        Guid expectedIntentId,
        Guid expectedUserId,
        Guid expectedPlanId,
        Guid expectedPriceId,
        string idempotencyKey,
        string providerEventId,
        string eventType,
        string providerTransactionId,
        long amountMinor,
        string currencyCode,
        string payloadHash,
        CancellationToken ct)
    {
        if (expectedIntentId == Guid.Empty || expectedUserId == Guid.Empty
            || expectedPlanId == Guid.Empty || expectedPriceId == Guid.Empty
            || string.IsNullOrWhiteSpace(idempotencyKey) || idempotencyKey.Length > 128)
            return new(null, false, "invalid_checkout_identity");
        if (string.IsNullOrWhiteSpace(providerEventId) || providerEventId.Length > 256
            || string.IsNullOrWhiteSpace(providerTransactionId) || providerTransactionId.Length > 256)
            return new(null, false, "invalid_provider_event");
        if (amountMinor <= 0 || currencyCode.Length != 3
            || !currencyCode.All(char.IsAsciiLetter))
            return new(null, false, "invalid_payment_amount_or_currency");
        if (payloadHash.Length != 64 || !payloadHash.All(Uri.IsHexDigit))
            return new(null, false, "invalid_payload_hash");
        if (_dataSource is null)
            return new(null, false, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var transaction = await connection.BeginTransactionAsync(ct);

            await using (var receiptInsert = new NpgsqlCommand("""
                INSERT INTO platform_subscription_event_receipts (
                    id, provider, provider_event_id, event_type, payload_hash, received_at)
                VALUES (@id, 'web', @event_id, @event_type, @payload_hash, now())
                ON CONFLICT (provider, provider_event_id) DO NOTHING;
                """, connection, transaction))
            {
                receiptInsert.Parameters.AddWithValue("id", Guid.NewGuid());
                receiptInsert.Parameters.AddWithValue("event_id", providerEventId.Trim());
                receiptInsert.Parameters.AddWithValue("event_type", eventType);
                receiptInsert.Parameters.AddWithValue("payload_hash", payloadHash.ToLowerInvariant());
                await receiptInsert.ExecuteNonQueryAsync(ct);
            }

            string? storedPayloadHash = null;
            var receiptAlreadyProcessed = false;
            await using (var receiptRead = new NpgsqlCommand("""
                SELECT payload_hash, processed_at
                FROM platform_subscription_event_receipts
                WHERE provider = 'web' AND provider_event_id = @event_id
                FOR UPDATE;
                """, connection, transaction))
            {
                receiptRead.Parameters.AddWithValue("event_id", providerEventId.Trim());
                await using var reader = await receiptRead.ExecuteReaderAsync(ct);
                if (await reader.ReadAsync(ct))
                {
                    storedPayloadHash = reader.GetString(0).Trim();
                    receiptAlreadyProcessed = !reader.IsDBNull(1);
                }
                await reader.CloseAsync();
            }
            if (storedPayloadHash is null)
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "event_receipt_unavailable");
            }
            if (!string.Equals(storedPayloadHash, payloadHash, StringComparison.OrdinalIgnoreCase))
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "provider_event_id_payload_conflict");
            }
            if (receiptAlreadyProcessed)
            {
                await transaction.CommitAsync(ct);
                return new(null, true, null);
            }

            Guid? foundIntentId = null;
            Guid userId = Guid.Empty;
            Guid planId = Guid.Empty;
            var interval = "";
            var currency = "";
            long expectedAmount = 0;
            var intentStatus = "";
            string? existingTransactionId = null;
            await using (var intentRead = new NpgsqlCommand("""
                SELECT i.id, i.user_id, i.plan_id, i.price_id, p.billing_interval,
                       i.currency_code, i.amount_minor, i.status, i.provider_transaction_id
                FROM platform_subscription_checkout_intents i
                JOIN platform_subscription_plans p ON p.id = i.plan_id
                WHERE i.idempotency_key = @key
                FOR UPDATE OF i;
                """, connection, transaction))
            {
                intentRead.Parameters.AddWithValue("key", idempotencyKey.Trim());
                await using var reader = await intentRead.ExecuteReaderAsync(ct);
                if (await reader.ReadAsync(ct))
                {
                    foundIntentId = reader.GetGuid(0);
                    userId = reader.GetGuid(1);
                    planId = reader.GetGuid(2);
                    var storedPriceId = reader.GetGuid(3);
                    interval = reader.GetString(4);
                    currency = reader.GetString(5).Trim();
                    expectedAmount = reader.GetInt64(6);
                    intentStatus = reader.GetString(7);
                    existingTransactionId = reader.IsDBNull(8) ? null : reader.GetString(8);
                    if (userId != expectedUserId || planId != expectedPlanId
                        || storedPriceId != expectedPriceId)
                        foundIntentId = Guid.Empty;
                }
                await reader.CloseAsync();
            }
            if (foundIntentId is null)
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "subscription_checkout_intent_not_found");
            }
            if (foundIntentId.Value == Guid.Empty || foundIntentId.Value != expectedIntentId)
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "subscription_checkout_intent_mismatch");
            }

            if (intentStatus != "created")
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "subscription_checkout_intent_not_pending");
            }
            if (expectedAmount != amountMinor
                || !string.Equals(currency, currencyCode.Trim().ToUpperInvariant(), StringComparison.Ordinal)
                || (existingTransactionId is not null
                    && !string.Equals(existingTransactionId, providerTransactionId, StringComparison.Ordinal)))
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "subscription_payment_mismatch");
            }
            if (interval is not ("monthly" or "yearly"))
            {
                await transaction.RollbackAsync(ct);
                return new(null, false, "unsupported_billing_interval");
            }

            await using (var userLock = new NpgsqlCommand(
                "SELECT pg_advisory_xact_lock(hashtextextended(@user_id::text, 0));",
                connection, transaction))
            {
                userLock.Parameters.AddWithValue("user_id", userId);
                await userLock.ExecuteNonQueryAsync(ct);
            }

            await using (var existing = new NpgsqlCommand("""
                SELECT id
                FROM platform_user_subscriptions
                WHERE user_id = @user_id AND status IN ('trialing','active','past_due')
                LIMIT 1
                FOR UPDATE;
                """, connection, transaction))
            {
                existing.Parameters.AddWithValue("user_id", userId);
                if (await existing.ExecuteScalarAsync(ct) is not null)
                {
                    await transaction.RollbackAsync(ct);
                    return new(null, false, "active_subscription_already_exists");
                }
            }

            var now = DateTimeOffset.UtcNow;
            var periodEnd = interval == "monthly" ? now.AddMonths(1) : now.AddYears(1);
            var subscriptionId = Guid.NewGuid();
            var metadata = new JsonObject
            {
                ["checkoutIntentId"] = expectedIntentId.ToString(),
                ["providerEventId"] = providerEventId.Trim(),
                ["providerTransactionId"] = providerTransactionId.Trim()
            };
            await using (var insertSubscription = new NpgsqlCommand("""
                INSERT INTO platform_user_subscriptions (
                    id, user_id, plan_id, provider, status, currency_code, amount_minor,
                    current_period_start, current_period_end, metadata, created_at, updated_at)
                VALUES (
                    @id, @user_id, @plan_id, 'web', 'active', @currency, @amount,
                    @period_start, @period_end, @metadata::jsonb, now(), now());
                """, connection, transaction))
            {
                insertSubscription.Parameters.AddWithValue("id", subscriptionId);
                insertSubscription.Parameters.AddWithValue("user_id", userId);
                insertSubscription.Parameters.AddWithValue("plan_id", planId);
                insertSubscription.Parameters.AddWithValue("currency", currency);
                insertSubscription.Parameters.AddWithValue("amount", amountMinor);
                insertSubscription.Parameters.AddWithValue("period_start", now);
                insertSubscription.Parameters.AddWithValue("period_end", periodEnd);
                insertSubscription.Parameters.AddWithValue("metadata", metadata.ToJsonString());
                await insertSubscription.ExecuteNonQueryAsync(ct);
            }

            await using (var updateIntent = new NpgsqlCommand("""
                UPDATE platform_subscription_checkout_intents
                SET status = 'captured', provider_transaction_id = @provider_tx, updated_at = now()
                WHERE id = @id AND status = 'created'
                  AND (provider_transaction_id IS NULL OR provider_transaction_id = @provider_tx);
                """, connection, transaction))
            {
                updateIntent.Parameters.AddWithValue("id", expectedIntentId);
                updateIntent.Parameters.AddWithValue("provider_tx", providerTransactionId.Trim());
                if (await updateIntent.ExecuteNonQueryAsync(ct) != 1)
                {
                    await transaction.RollbackAsync(ct);
                    return new(null, false, "subscription_checkout_capture_conflict");
                }
            }

            await using (var updateReceipt = new NpgsqlCommand("""
                UPDATE platform_subscription_event_receipts
                SET subscription_id = @subscription_id, processed_at = now(),
                    processing_error_code = NULL
                WHERE provider = 'web' AND provider_event_id = @event_id
                  AND payload_hash = @payload_hash AND processed_at IS NULL;
                """, connection, transaction))
            {
                updateReceipt.Parameters.AddWithValue("subscription_id", subscriptionId);
                updateReceipt.Parameters.AddWithValue("event_id", providerEventId.Trim());
                updateReceipt.Parameters.AddWithValue("payload_hash", payloadHash.ToLowerInvariant());
                if (await updateReceipt.ExecuteNonQueryAsync(ct) != 1)
                {
                    await transaction.RollbackAsync(ct);
                    return new(null, false, "event_receipt_update_conflict");
                }
            }

            await transaction.CommitAsync(ct);
            return new(subscriptionId, false, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return new(null, false, "database_unavailable");
        }
    }


    public async Task<(int ExpiredSubscriptions, int ExpiredCheckoutIntents, string? Error)>
        ExpireDueAsync(int batchSize, CancellationToken ct)
    {
        if (batchSize is < 1 or > 500)
            return (0, 0, "invalid_batch_size");
        if (_dataSource is null)
            return (0, 0, "database_unavailable");

        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(ct);
            await using var transaction = await connection.BeginTransactionAsync(ct);

            int expiredSubscriptions;
            await using (var expireSubscriptions = new NpgsqlCommand("""
                WITH due AS (
                    SELECT id
                    FROM platform_user_subscriptions
                    WHERE status IN ('trialing','active','past_due')
                      AND current_period_end IS NOT NULL
                      AND current_period_end <= now()
                    ORDER BY current_period_end, id
                    LIMIT @batch_size
                    FOR UPDATE SKIP LOCKED
                )
                UPDATE platform_user_subscriptions AS subscription
                SET status = 'expired',
                    cancel_at_period_end = false,
                    cancelled_at = CASE
                        WHEN subscription.cancel_at_period_end
                            THEN COALESCE(subscription.cancelled_at, now())
                        ELSE subscription.cancelled_at
                    END,
                    ended_at = COALESCE(subscription.ended_at, now()),
                    updated_at = now()
                FROM due
                WHERE subscription.id = due.id;
                """, connection, transaction))
            {
                expireSubscriptions.Parameters.AddWithValue("batch_size", batchSize);
                expiredSubscriptions = await expireSubscriptions.ExecuteNonQueryAsync(ct);
            }

            int expiredCheckoutIntents;
            await using (var expireIntents = new NpgsqlCommand("""
                WITH stale AS (
                    SELECT id
                    FROM platform_subscription_checkout_intents
                    WHERE status = 'created'
                      AND created_at <= now() - interval '30 minutes'
                    ORDER BY created_at, id
                    LIMIT @batch_size
                    FOR UPDATE SKIP LOCKED
                )
                UPDATE platform_subscription_checkout_intents AS intent
                SET status = 'expired', updated_at = now()
                FROM stale
                WHERE intent.id = stale.id;
                """, connection, transaction))
            {
                expireIntents.Parameters.AddWithValue("batch_size", batchSize);
                expiredCheckoutIntents = await expireIntents.ExecuteNonQueryAsync(ct);
            }

            await transaction.CommitAsync(ct);
            return (expiredSubscriptions, expiredCheckoutIntents, null);
        }
        catch (Exception exception) when (exception is NpgsqlException or TimeoutException)
        {
            return (0, 0, "database_unavailable");
        }
    }

}
