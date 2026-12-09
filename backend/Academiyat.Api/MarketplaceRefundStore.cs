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

    public async Task<(MarketplaceRefundResult? Result, string? Error)> RecordRefundAsync(
        Guid paymentId, long amountMinor, string providerReference, string reason,
        string idempotencyKey, Guid reviewerId, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (amountMinor <= 0) return (null, "invalid_refund_amount");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);

        long gross;
        long alreadyRefunded;
        string currency;
        string paymentStatus;
        await using (var payment = new NpgsqlCommand("""
            SELECT gross_amount_minor, refunded_amount_minor, currency_code, status
            FROM marketplace_payment_transactions
            WHERE id=@id FOR UPDATE;
            """, connection, transaction))
        {
            payment.Parameters.AddWithValue("id", paymentId);
            await using var reader = await payment.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "payment_not_found");
            gross = reader.GetInt64(0);
            alreadyRefunded = reader.GetInt64(1);
            currency = reader.GetString(2).Trim();
            paymentStatus = reader.GetString(3);
        }

        if (paymentStatus is not ("captured" or "partially_refunded"))
            return (null, "payment_not_refundable");
        if (amountMinor > gross - alreadyRefunded)
            return (null, "refund_exceeds_remaining_amount");

        Guid? commissionEntryId = null;
        long creatorShare = 0;
        long priorCreatorRefund = 0;
        await using (var commission = new NpgsqlCommand("""
            SELECT e.id, e.creator_amount_minor,
                   COALESCE((SELECT SUM(a.creator_refund_amount_minor)
                             FROM marketplace_commission_refund_adjustments a
                             WHERE a.commission_entry_id=e.id),0)::bigint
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
                creatorShare = reader.GetInt64(1);
                priorCreatorRefund = reader.GetInt64(2);
                if (await reader.ReadAsync(ct))
                    return (null, "multiple_commission_entries_require_manual_settlement");
            }
        }

        if (commissionEntryId is not null)
        {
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
        var targetCreatorRefund = commissionEntryId is null ? 0
            : fullyRefunded ? creatorShare
            : (long)Math.Floor((decimal)newRefunded * creatorShare / gross);
        var creatorRefund = targetCreatorRefund - priorCreatorRefund;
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

        await transaction.CommitAsync(ct);
        return (new MarketplaceRefundResult(refundId, paymentId, amountMinor,
            newRefunded, currency, fullyRefunded), null);
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
