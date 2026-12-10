using Npgsql;

namespace Academiyat.Api;

public sealed record MarketplaceRefundResult(
    Guid RefundId, Guid PaymentTransactionId, long AmountMinor,
    long CumulativeRefundedMinor, string CurrencyCode, bool FullyRefunded);

public sealed class MarketplaceRefundStore(IConfiguration configuration) : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource = CreateDataSource(configuration);

    private static NpgsqlDataSource? CreateDataSource(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        return string.IsNullOrWhiteSpace(connectionString) ? null : NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<IReadOnlyList<object>> ListRecentPaymentsAsync(CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("Database unavailable.");
        const string sql = """
            SELECT p.id, p.provider_key, p.gross_amount_minor, p.refunded_amount_minor,
                   p.currency_code, p.status, p.created_at,
                   o.academy_id, o.course_id
            FROM marketplace_payment_transactions p
            LEFT JOIN marketplace_course_orders o ON o.id=p.course_order_id
            ORDER BY p.created_at DESC
            LIMIT 100;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var rows = new List<object>();
        while (await reader.ReadAsync(ct))
        {
            rows.Add(new
            {
                paymentTransactionId = reader.GetGuid(0),
                providerKey = reader.GetString(1),
                grossAmountMinor = reader.GetInt64(2),
                refundedAmountMinor = reader.GetInt64(3),
                currencyCode = reader.GetString(4).Trim(),
                status = reader.GetString(5),
                createdAt = reader.GetDateTime(6),
                academyId = reader.IsDBNull(7) ? null : reader.GetString(7),
                courseId = reader.IsDBNull(8) ? null : reader.GetString(8)
            });
        }
        return rows;
    }

    public async Task<(MarketplaceRefundResult? Result, string? Error)> RecordRefundAsync(
        Guid paymentId, long amountMinor, string providerReference, string reason,
        string idempotencyKey, Guid reviewerId, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (amountMinor <= 0) return (null, "invalid_refund_amount");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);

        // An idempotent retry returns the original refund instead of creating a second
        // ledger entry. Reusing the key for different request data is rejected.
        await using (var existing = new NpgsqlCommand("""
            SELECT r.id, r.payment_transaction_id, r.amount_minor,
                   r.provider_refund_reference, r.reason, p.refunded_amount_minor,
                   r.currency_code, p.status
            FROM marketplace_refund_records r
            JOIN marketplace_payment_transactions p ON p.id=r.payment_transaction_id
            WHERE r.idempotency_key=@key;
            """, connection, transaction))
        {
            existing.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await existing.ExecuteReaderAsync(ct);
            if (await reader.ReadAsync(ct))
            {
                var existingRefundId = reader.GetGuid(0);
                var existingPaymentId = reader.GetGuid(1);
                var existingAmount = reader.GetInt64(2);
                var existingProviderReference = reader.GetString(3);
                var existingReason = reader.GetString(4);
                var currentRefunded = reader.GetInt64(5);
                var existingCurrency = reader.GetString(6).Trim();
                var currentStatus = reader.GetString(7);
                if (existingPaymentId != paymentId || existingAmount != amountMinor
                    || !string.Equals(existingProviderReference, providerReference, StringComparison.Ordinal)
                    || !string.Equals(existingReason, reason, StringComparison.Ordinal))
                    return (null, "refund_idempotency_key_reused");
                return (new MarketplaceRefundResult(existingRefundId, paymentId, existingAmount,
                    currentRefunded, existingCurrency, currentStatus == "refunded"), null);
            }
        }

        long gross;
        long alreadyRefunded;
        string currency;
        string paymentStatus;
        string? academyId;
        await using (var payment = new NpgsqlCommand("""
            SELECT p.gross_amount_minor, p.refunded_amount_minor, p.currency_code, p.status,
                   o.academy_id
            FROM marketplace_payment_transactions p
            LEFT JOIN marketplace_course_orders o ON o.id=p.course_order_id
            WHERE p.id=@id FOR UPDATE OF p;
            """, connection, transaction))
        {
            payment.Parameters.AddWithValue("id", paymentId);
            await using var reader = await payment.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "payment_not_found");
            gross = reader.GetInt64(0);
            alreadyRefunded = reader.GetInt64(1);
            currency = reader.GetString(2).Trim();
            paymentStatus = reader.GetString(3);
            academyId = reader.IsDBNull(4) ? null : reader.GetString(4);
        }

        // A concurrent request with the same key may have committed while this
        // request waited for the payment row lock. Re-check after acquiring the lock
        // so that concurrent retries replay the committed result instead of surfacing
        // a misleading unique-key conflict.
        await using (var concurrentRetry = new NpgsqlCommand("""
            SELECT r.id, r.payment_transaction_id, r.amount_minor,
                   r.provider_refund_reference, r.reason, p.refunded_amount_minor,
                   r.currency_code, p.status
            FROM marketplace_refund_records r
            JOIN marketplace_payment_transactions p ON p.id=r.payment_transaction_id
            WHERE r.idempotency_key=@key;
            """, connection, transaction))
        {
            concurrentRetry.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await concurrentRetry.ExecuteReaderAsync(ct);
            if (await reader.ReadAsync(ct))
            {
                var existingRefundId = reader.GetGuid(0);
                var existingPaymentId = reader.GetGuid(1);
                var existingAmount = reader.GetInt64(2);
                var existingProviderReference = reader.GetString(3);
                var existingReason = reader.GetString(4);
                var currentRefunded = reader.GetInt64(5);
                var existingCurrency = reader.GetString(6).Trim();
                var currentStatus = reader.GetString(7);
                if (existingPaymentId != paymentId || existingAmount != amountMinor
                    || !string.Equals(existingProviderReference, providerReference, StringComparison.Ordinal)
                    || !string.Equals(existingReason, reason, StringComparison.Ordinal))
                    return (null, "refund_idempotency_key_reused");
                return (new MarketplaceRefundResult(existingRefundId, paymentId, existingAmount,
                    currentRefunded, existingCurrency, currentStatus == "refunded"), null);
            }
        }

        if (paymentStatus is not ("captured" or "partially_refunded"))
            return (null, "payment_not_refundable");
        if (amountMinor > gross - alreadyRefunded)
            return (null, "refund_exceeds_remaining_amount");

        Guid? commissionEntryId = null;
        Guid? creatorProfileId = null;
        long creatorShare = 0;
        await using (var commission = new NpgsqlCommand("""
            SELECT e.id, e.creator_profile_id, e.creator_amount_minor
            FROM marketplace_commission_entries e
            WHERE e.transaction_id=@payment
            FOR UPDATE;
            """, connection, transaction))
        {
            commission.Parameters.AddWithValue("payment", paymentId);
            await using var reader = await commission.ExecuteReaderAsync(ct);
            if (await reader.ReadAsync(ct))
            {
                commissionEntryId = reader.GetGuid(0);
                creatorProfileId = reader.GetGuid(1);
                creatorShare = reader.GetInt64(2);
                if (await reader.ReadAsync(ct))
                    return (null, "multiple_commission_entries_require_manual_settlement");
            }
        }

        if (commissionEntryId is not null && creatorProfileId is not null)
        {
            // Serialize refund processing with payout allocation, which locks this same
            // creator workspace before reserving any commission balance.
            await using (var workspace = new NpgsqlCommand("""
                SELECT id FROM creator_workspaces WHERE id=@creator FOR UPDATE;
                """, connection, transaction))
            {
                workspace.Parameters.AddWithValue("creator", creatorProfileId.Value);
                if (await workspace.ExecuteScalarAsync(ct) is not Guid)
                    return (null, "creator_workspace_not_found");
            }

            await using var allocated = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM creator_payout_allocations a
                    JOIN creator_payout_requests p ON p.id=a.payout_request_id
                    WHERE a.commission_entry_id=@entry
                      AND p.status NOT IN ('rejected','failed','cancelled')
                );
                """, connection, transaction);
            allocated.Parameters.AddWithValue("entry", commissionEntryId.Value);
            if (await allocated.ExecuteScalarAsync(ct) is true)
                return (null, "creator_payout_allocation_requires_manual_settlement");
        }

        var newRefunded = checked(alreadyRefunded + amountMinor);
        var fullyRefunded = newRefunded == gross;
        var creatorRefund = commissionEntryId is null ? 0
            : MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
                gross, creatorShare, alreadyRefunded, amountMinor);
        if (creatorRefund < 0 || creatorRefund > amountMinor)
            return (null, "commission_refund_invariant_failed");
        var platformRefund = amountMinor - creatorRefund;

        var refundId = Guid.NewGuid();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO marketplace_refund_records
                (id, payment_transaction_id, amount_minor, currency_code,
                 provider_refund_reference, reason, idempotency_key, refunded_by)
            VALUES (@id, @payment, @amount, @currency, @provider, @reason, @key, @actor);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", refundId);
            insert.Parameters.AddWithValue("payment", paymentId);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("currency", currency);
            insert.Parameters.AddWithValue("provider", providerReference);
            insert.Parameters.AddWithValue("reason", reason);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            insert.Parameters.AddWithValue("actor", reviewerId);
            try { await insert.ExecuteNonQueryAsync(ct); }
            catch (PostgresException ex) when (ex.SqlState == "23505")
            { return (null, "refund_reference_or_idempotency_conflict"); }
        }

        if (commissionEntryId is not null)
        {
            await using var adjustment = new NpgsqlCommand("""
                INSERT INTO marketplace_commission_refund_adjustments
                    (id, refund_record_id, commission_entry_id,
                     creator_refund_amount_minor, platform_refund_amount_minor)
                VALUES (@id, @refund, @entry, @creator, @platform);
                """, connection, transaction);
            adjustment.Parameters.AddWithValue("id", Guid.NewGuid());
            adjustment.Parameters.AddWithValue("refund", refundId);
            adjustment.Parameters.AddWithValue("entry", commissionEntryId.Value);
            adjustment.Parameters.AddWithValue("creator", creatorRefund);
            adjustment.Parameters.AddWithValue("platform", platformRefund);
            await adjustment.ExecuteNonQueryAsync(ct);

            if (fullyRefunded)
            {
                await using var reverse = new NpgsqlCommand("""
                    UPDATE marketplace_commission_entries SET status='reversed'
                    WHERE id=@entry AND status <> 'paid';
                    """, connection, transaction);
                reverse.Parameters.AddWithValue("entry", commissionEntryId.Value);
                await reverse.ExecuteNonQueryAsync(ct);
            }
        }

        await using (var update = new NpgsqlCommand("""
            UPDATE marketplace_payment_transactions
            SET refunded_amount_minor=@refunded,
                status=CASE WHEN @refunded=@gross THEN 'refunded' ELSE 'partially_refunded' END,
                updated_at=now()
            WHERE id=@payment;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("refunded", newRefunded);
            update.Parameters.AddWithValue("gross", gross);
            update.Parameters.AddWithValue("payment", paymentId);
            await update.ExecuteNonQueryAsync(ct);
        }

        if (fullyRefunded)
        {
            await using var order = new NpgsqlCommand("""
                UPDATE marketplace_course_orders SET status='refunded', updated_at=now()
                WHERE id=(SELECT course_order_id FROM marketplace_payment_transactions WHERE id=@payment)
                  AND status='paid';
                """, connection, transaction);
            order.Parameters.AddWithValue("payment", paymentId);
            await order.ExecuteNonQueryAsync(ct);

            await using var cancelEnrollment = new NpgsqlCommand("""
                UPDATE course_enrollments e
                SET status='cancelled'
                WHERE (e.academy_id, e.course_id, e.user_id) = (
                    SELECT o.academy_id, o.course_id, o.learner_user_id
                    FROM marketplace_course_orders o
                    JOIN marketplace_payment_transactions p ON p.course_order_id=o.id
                    WHERE p.id=@payment
                )
                AND e.status IN ('pending','active','completed');
                """, connection, transaction);
            cancelEnrollment.Parameters.AddWithValue("payment", paymentId);
            await cancelEnrollment.ExecuteNonQueryAsync(ct);
        }

        // Keep the immutable refund ledger and its audit event atomic.
        await using (var audit = new NpgsqlCommand("""
            INSERT INTO academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @actor, @academy, 'marketplace.payment.refund_recorded',
                    'payment_transaction', @resource, @metadata);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", reviewerId);
            audit.Parameters.AddWithValue("academy", (object?)academyId ?? DBNull.Value);
            audit.Parameters.AddWithValue("resource", paymentId.ToString("D"));
            audit.Parameters.Add("metadata", NpgsqlTypes.NpgsqlDbType.Jsonb).Value =
                System.Text.Json.JsonSerializer.Serialize(new
                {
                    refundId = refundId.ToString("D"),
                    amountMinor,
                    cumulativeRefundedMinor = newRefunded,
                    currencyCode = currency,
                    fullyRefunded
                });
            await audit.ExecuteNonQueryAsync(ct);
        }

        await transaction.CommitAsync(ct);
        return (new MarketplaceRefundResult(refundId, paymentId, amountMinor,
            newRefunded, currency, fullyRefunded), null);
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
