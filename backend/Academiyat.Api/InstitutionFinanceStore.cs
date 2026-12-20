using System.Text.RegularExpressions;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed record InstitutionFinanceLedgerEntry(
    Guid Id,
    Guid AccountId,
    string AccountKey,
    string AccountName,
    string? AcademyId,
    Guid? SourceOrderId,
    string EntryType,
    string Direction,
    string CurrencyCode,
    long AmountMinor,
    string Description,
    string? ExternalReference,
    Guid? ActorUserId,
    string Status,
    Guid? ReversalOfEntryId,
    DateTimeOffset CreatedAt);

public sealed record InstitutionFinanceLedgerPage(
    Guid InstitutionId,
    int Page,
    int PageSize,
    long TotalEntries,
    IReadOnlyList<object> CurrencyBalances,
    IReadOnlyList<InstitutionFinanceLedgerEntry> Entries);

public sealed class InstitutionFinanceStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public InstitutionFinanceStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<InstitutionFinanceLedgerPage?> GetLedgerAsync(
        Guid actorUserId, Guid institutionId, string? currencyCode,
        DateTimeOffset? fromUtc, DateTimeOffset? toUtc,
        int page, int pageSize, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        if (page < 1 || pageSize is < 1 or > 100 || page > int.MaxValue / pageSize) return null;
        currencyCode = string.IsNullOrWhiteSpace(currencyCode)
            ? null : currencyCode.Trim().ToUpperInvariant();
        if (currencyCode is not null && !Regex.IsMatch(currencyCode, "^[A-Z]{3}$"))
            return null;
        if (fromUtc.HasValue && toUtc.HasValue && toUtc.Value <= fromUtc.Value)
            return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        if (!await HasFinanceAccessAsync(
            connection, transaction, actorUserId, institutionId, cancellationToken))
        {
            await transaction.RollbackAsync(cancellationToken);
            return null;
        }

        var balances = new List<object>();
        await using (var totals = new NpgsqlCommand("""
            SELECT currency_code,
                   COALESCE(sum(CASE WHEN direction = 'credit' THEN amount_minor ELSE -amount_minor END), 0)::bigint
            FROM public.institution_finance_ledger_entries
            WHERE institution_id = @institution_id
              AND (@from_utc IS NULL OR created_at >= @from_utc)
              AND (@to_utc IS NULL OR created_at < @to_utc)
            GROUP BY currency_code
            ORDER BY currency_code;
            """, connection, transaction))
        {
            totals.Parameters.AddWithValue("institution_id", institutionId);
            totals.Parameters.Add("from_utc", NpgsqlDbType.TimestampTz).Value = (object?)fromUtc ?? DBNull.Value;
            totals.Parameters.Add("to_utc", NpgsqlDbType.TimestampTz).Value = (object?)toUtc ?? DBNull.Value;
            await using var reader = await totals.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
                balances.Add(new { currencyCode = reader.GetString(0).Trim(), balanceMinor = reader.GetInt64(1) });
        }

        var entries = new List<InstitutionFinanceLedgerEntry>();
        long totalEntries;
        await using (var list = new NpgsqlCommand("""
            SELECT e.id, e.account_id, a.account_key, a.account_name,
                   e.academy_id, e.source_order_id, e.entry_type, e.direction,
                   e.currency_code, e.amount_minor, e.description, e.external_reference,
                   e.actor_user_id, e.created_at, e.status, e.reversal_of_entry_id
            FROM public.institution_finance_ledger_entries_with_status e
            JOIN public.institution_finance_accounts a
              ON a.institution_id = e.institution_id AND a.id = e.account_id
            WHERE e.institution_id = @institution_id
              AND (@currency IS NULL OR e.currency_code = @currency)
              AND (@from_utc IS NULL OR e.created_at >= @from_utc)
              AND (@to_utc IS NULL OR e.created_at < @to_utc)
            ORDER BY e.created_at DESC, e.id DESC
            LIMIT @limit OFFSET @offset;
            """, connection, transaction))
        {
            list.Parameters.AddWithValue("institution_id", institutionId);
            list.Parameters.Add("currency", NpgsqlDbType.Text).Value = (object?)currencyCode ?? DBNull.Value;
            list.Parameters.Add("from_utc", NpgsqlDbType.TimestampTz).Value = (object?)fromUtc ?? DBNull.Value;
            list.Parameters.Add("to_utc", NpgsqlDbType.TimestampTz).Value = (object?)toUtc ?? DBNull.Value;
            list.Parameters.AddWithValue("limit", pageSize);
            list.Parameters.AddWithValue("offset", checked((page - 1) * pageSize));
            await using var reader = await list.ExecuteReaderAsync(cancellationToken);
            totalEntries = 0;
            while (await reader.ReadAsync(cancellationToken))
            {
                entries.Add(new InstitutionFinanceLedgerEntry(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
                    reader.IsDBNull(4) ? null : reader.GetString(4),
                    reader.IsDBNull(5) ? null : reader.GetGuid(5),
                    reader.GetString(6), reader.GetString(7), reader.GetString(8).Trim(),
                    reader.GetInt64(9), reader.GetString(10),
                    reader.IsDBNull(11) ? null : reader.GetString(11),
                    reader.IsDBNull(12) ? null : reader.GetGuid(12),
                    reader.GetString(14),
                    reader.IsDBNull(15) ? null : reader.GetGuid(15),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))));
            }
        }

        await using (var count = new NpgsqlCommand("""
            SELECT count(*) FROM public.institution_finance_ledger_entries
            WHERE institution_id = @institution_id
              AND (@currency IS NULL OR currency_code = @currency)
              AND (@from_utc IS NULL OR created_at >= @from_utc)
              AND (@to_utc IS NULL OR created_at < @to_utc);
            """, connection, transaction))
        {
            count.Parameters.AddWithValue("institution_id", institutionId);
            count.Parameters.Add("currency", NpgsqlDbType.Text).Value = (object?)currencyCode ?? DBNull.Value;
            count.Parameters.Add("from_utc", NpgsqlDbType.TimestampTz).Value = (object?)fromUtc ?? DBNull.Value;
            count.Parameters.Add("to_utc", NpgsqlDbType.TimestampTz).Value = (object?)toUtc ?? DBNull.Value;
            totalEntries = Convert.ToInt64(await count.ExecuteScalarAsync(cancellationToken));
        }

        await transaction.CommitAsync(cancellationToken);
        return new InstitutionFinanceLedgerPage(
            institutionId, page, pageSize, totalEntries, balances, entries);
    }

    public async Task<(IReadOnlyList<InstitutionFinanceLedgerEntry>? Entries, string? Error)> ExportLedgerAsync(
        Guid actorUserId, Guid institutionId, string? currencyCode,
        DateTimeOffset? fromUtc, DateTimeOffset? toUtc,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        currencyCode = string.IsNullOrWhiteSpace(currencyCode)
            ? null : currencyCode.Trim().ToUpperInvariant();
        if (currencyCode is not null && !Regex.IsMatch(currencyCode, "^[A-Z]{3}$"))
            return (null, "invalid_currency_code");
        if (fromUtc.HasValue && toUtc.HasValue && toUtc.Value <= fromUtc.Value)
            return (null, "invalid_date_range");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        if (!await HasFinanceAccessAsync(
            connection, transaction, actorUserId, institutionId, cancellationToken))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "institution_finance_forbidden");
        }

        var entries = new List<InstitutionFinanceLedgerEntry>();
        await using (var command = new NpgsqlCommand("""
            SELECT e.id, e.account_id, a.account_key, a.account_name,
                   e.academy_id, e.source_order_id, e.entry_type, e.direction,
                   e.currency_code, e.amount_minor, e.description, e.external_reference,
                   e.actor_user_id, e.created_at, e.status, e.reversal_of_entry_id
            FROM public.institution_finance_ledger_entries_with_status e
            JOIN public.institution_finance_accounts a
              ON a.institution_id = e.institution_id AND a.id = e.account_id
            WHERE e.institution_id = @institution_id
              AND (@currency IS NULL OR e.currency_code = @currency)
              AND (@from_utc IS NULL OR e.created_at >= @from_utc)
              AND (@to_utc IS NULL OR e.created_at < @to_utc)
            ORDER BY e.created_at DESC, e.id DESC
            LIMIT 10001;
            """, connection, transaction))
        {
            command.Parameters.AddWithValue("institution_id", institutionId);
            command.Parameters.Add("currency", NpgsqlDbType.Text).Value = (object?)currencyCode ?? DBNull.Value;
            command.Parameters.Add("from_utc", NpgsqlDbType.TimestampTz).Value = (object?)fromUtc ?? DBNull.Value;
            command.Parameters.Add("to_utc", NpgsqlDbType.TimestampTz).Value = (object?)toUtc ?? DBNull.Value;
            await using var reader = await command.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                entries.Add(new InstitutionFinanceLedgerEntry(
                    reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
                    reader.IsDBNull(4) ? null : reader.GetString(4),
                    reader.IsDBNull(5) ? null : reader.GetGuid(5),
                    reader.GetString(6), reader.GetString(7), reader.GetString(8).Trim(),
                    reader.GetInt64(9), reader.GetString(10),
                    reader.IsDBNull(11) ? null : reader.GetString(11),
                    reader.IsDBNull(12) ? null : reader.GetGuid(12),
                    reader.GetString(14),
                    reader.IsDBNull(15) ? null : reader.GetGuid(15),
                    new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc))));
            }
        }

        if (entries.Count > 10000)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "export_limit_exceeded");
        }

        await transaction.CommitAsync(cancellationToken);
        return (entries, null);
    }

    public async Task<(Guid? EntryId, string? Error)> CreateManualEntryAsync(
        Guid actorUserId, Guid institutionId, string entryType, string direction,
        string currencyCode, long amountMinor, string idempotencyKey,
        string description, string? externalReference, string? academyId,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        entryType = (entryType ?? string.Empty).Trim().ToLowerInvariant();
        direction = (direction ?? string.Empty).Trim().ToLowerInvariant();
        currencyCode = (currencyCode ?? string.Empty).Trim().ToUpperInvariant();
        idempotencyKey = (idempotencyKey ?? string.Empty).Trim();
        description = (description ?? string.Empty).Trim();
        externalReference = string.IsNullOrWhiteSpace(externalReference)
            ? null : externalReference.Trim();
        academyId = string.IsNullOrWhiteSpace(academyId) ? null : academyId.Trim();

        if (entryType is not ("expense" or "payout" or "adjustment"))
            return (null, "invalid_finance_entry_type");
        if (direction is not ("credit" or "debit")
            || (entryType is "expense" or "payout" && direction != "debit"))
            return (null, "invalid_finance_entry_direction");
        if (!Regex.IsMatch(currencyCode, "^[A-Z]{3}$"))
            return (null, "invalid_currency_code");
        if (amountMinor <= 0) return (null, "invalid_amount");
        if (idempotencyKey.Length is < 8 or > 128)
            return (null, "invalid_idempotency_key");
        if (description.Length is < 2 or > 500)
            return (null, "invalid_description");
        if (externalReference is { Length: > 200 })
            return (null, "invalid_external_reference");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        if (!await HasFinanceAccessAsync(connection, transaction, actorUserId,
            institutionId, cancellationToken))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "institution_finance_forbidden");
        }

        if (academyId is not null)
        {
            await using var academy = new NpgsqlCommand("""
                SELECT 1 FROM public.institution_academies
                WHERE institution_id = @institution_id AND academy_id = @academy_id;
                """, connection, transaction);
            academy.Parameters.AddWithValue("institution_id", institutionId);
            academy.Parameters.AddWithValue("academy_id", academyId);
            if (await academy.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "academy_not_linked_to_institution");
            }
        }

        await AcquireIdempotencyLockAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        var existing = await FindIdempotentEntryAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        if (existing is not null)
        {
            var matches = existing.EntryType == entryType && existing.Direction == direction
                && existing.CurrencyCode == currencyCode && existing.AmountMinor == amountMinor
                && existing.Description == description && existing.AcademyId == academyId
                && existing.ExternalReference == externalReference;
            await transaction.RollbackAsync(cancellationToken);
            return matches ? (existing.Id, null) : (null, "idempotency_key_conflict");
        }

        var accountId = await EnsureAccountAsync(
            connection, transaction, institutionId, entryType, currencyCode, cancellationToken);
        var entryId = Guid.NewGuid();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.institution_finance_ledger_entries
                (id, institution_id, academy_id, account_id, entry_type, direction, currency_code,
                 amount_minor, idempotency_key, description, external_reference,
                 actor_user_id, metadata)
            VALUES (@id, @institution_id, @academy_id, @account_id, @entry_type, @direction,
                    @currency, @amount, @key, @description, @reference, @actor,
                    jsonb_build_object('source', 'institution_finance_api'));
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", entryId);
            insert.Parameters.AddWithValue("institution_id", institutionId);
            insert.Parameters.AddWithValue("academy_id", (object?)academyId ?? DBNull.Value);
            insert.Parameters.AddWithValue("account_id", accountId);
            insert.Parameters.AddWithValue("entry_type", entryType);
            insert.Parameters.AddWithValue("direction", direction);
            insert.Parameters.AddWithValue("currency", currencyCode);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            insert.Parameters.AddWithValue("description", description);
            insert.Parameters.AddWithValue("reference", (object?)externalReference ?? DBNull.Value);
            insert.Parameters.AddWithValue("actor", actorUserId);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.finance.entry_created", entryId, new
            {
                entryType, direction, currencyCode, amountMinor, academyId, externalReference
            }, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return (entryId, null);
    }

    public async Task<(Guid? EntryId, string? Error)> RecordRefundAsync(
        Guid actorUserId, Guid institutionId, Guid orderId, string currencyCode,
        long amountMinor, string idempotencyKey, string description,
        string externalReference, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        currencyCode = (currencyCode ?? string.Empty).Trim().ToUpperInvariant();
        idempotencyKey = (idempotencyKey ?? string.Empty).Trim();
        description = (description ?? string.Empty).Trim();
        externalReference = (externalReference ?? string.Empty).Trim();
        if (orderId == Guid.Empty) return (null, "invalid_order_id");
        if (!Regex.IsMatch(currencyCode, "^[A-Z]{3}$")) return (null, "invalid_currency_code");
        if (amountMinor <= 0) return (null, "invalid_amount");
        if (idempotencyKey.Length is < 8 or > 128) return (null, "invalid_idempotency_key");
        if (description.Length is < 2 or > 500) return (null, "invalid_description");
        if (externalReference.Length is < 2 or > 200) return (null, "external_refund_reference_required");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        if (!await HasFinanceAccessAsync(connection, transaction, actorUserId,
            institutionId, cancellationToken))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "institution_finance_forbidden");
        }

        await AcquireIdempotencyLockAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        var existing = await FindIdempotentEntryAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        if (existing is not null)
        {
            var matches = existing.EntryType == "refund" && existing.Direction == "debit"
                && existing.SourceOrderId == orderId && existing.CurrencyCode == currencyCode
                && existing.AmountMinor == amountMinor && existing.Description == description
                && existing.ExternalReference == externalReference;
            await transaction.RollbackAsync(cancellationToken);
            return matches ? (existing.Id, null) : (null, "idempotency_key_conflict");
        }

        string academyId = string.Empty;
        long orderTotal = 0;
        long recognizedRevenue = 0;
        string orderCurrency = string.Empty;
        bool orderFound;
        await using (var order = new NpgsqlCommand("""
            SELECT o.academy_id, o.total_minor, o.currency_code, revenue.amount_minor
            FROM public.marketplace_course_orders o
            JOIN public.institution_finance_ledger_entries revenue
              ON revenue.source_order_id = o.id
             AND revenue.institution_id = @institution_id
             AND revenue.entry_type = 'course_revenue'
             AND revenue.direction = 'credit'
            WHERE o.id = @order_id
              AND o.status IN ('paid', 'partially_refunded')
            FOR UPDATE OF o, revenue;
            """, connection, transaction))
        {
            order.Parameters.AddWithValue("institution_id", institutionId);
            order.Parameters.AddWithValue("order_id", orderId);
            await using var reader = await order.ExecuteReaderAsync(cancellationToken);
            orderFound = await reader.ReadAsync(cancellationToken);
            if (orderFound)
            {
                academyId = reader.GetString(0);
                orderTotal = reader.GetInt64(1);
                orderCurrency = reader.GetString(2).Trim();
                recognizedRevenue = reader.GetInt64(3);
            }
        }

        // Npgsql does not permit transaction rollback while its data reader is active.
        if (!orderFound)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "paid_institution_order_not_found");
        }

        if (orderCurrency != currencyCode)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "refund_currency_mismatch");
        }

        long alreadyRefunded;
        await using (var refunds = new NpgsqlCommand("""
            SELECT COALESCE(sum(amount_minor), 0)::bigint
            FROM public.institution_finance_ledger_entries
            WHERE institution_id = @institution_id AND source_order_id = @order_id
              AND entry_type = 'refund' AND direction = 'debit';
            """, connection, transaction))
        {
            refunds.Parameters.AddWithValue("institution_id", institutionId);
            refunds.Parameters.AddWithValue("order_id", orderId);
            alreadyRefunded = Convert.ToInt64(await refunds.ExecuteScalarAsync(cancellationToken));
        }

        if (recognizedRevenue != orderTotal || amountMinor > recognizedRevenue - alreadyRefunded)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "refund_exceeds_paid_amount");
        }

        var refundAccountId = await EnsureAccountAsync(
            connection, transaction, institutionId, "refund", currencyCode, cancellationToken);
        var entryId = Guid.NewGuid();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.institution_finance_ledger_entries
                (id, institution_id, academy_id, account_id, source_order_id, entry_type, direction,
                 currency_code, amount_minor, idempotency_key, description,
                 external_reference, actor_user_id, metadata)
            VALUES (@id, @institution_id, @academy_id, @account_id, @order_id, 'refund', 'debit',
                    @currency, @amount, @key, @description, @reference, @actor,
                    jsonb_build_object('source', 'institution_finance_api',
                                       'externalRefundConfirmed', true));
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", entryId);
            insert.Parameters.AddWithValue("institution_id", institutionId);
            insert.Parameters.AddWithValue("academy_id", academyId);
            insert.Parameters.AddWithValue("account_id", refundAccountId);
            insert.Parameters.AddWithValue("order_id", orderId);
            insert.Parameters.AddWithValue("currency", currencyCode);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            insert.Parameters.AddWithValue("description", description);
            insert.Parameters.AddWithValue("reference", externalReference);
            insert.Parameters.AddWithValue("actor", actorUserId);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        var totalRefunded = alreadyRefunded + amountMinor;
        var nextStatus = totalRefunded == recognizedRevenue ? "refunded" : "partially_refunded";
        await using (var updateOrder = new NpgsqlCommand("""
            UPDATE public.marketplace_course_orders
            SET status = @status, updated_at = now()
            WHERE id = @order_id AND status IN ('paid', 'partially_refunded');
            """, connection, transaction))
        {
            updateOrder.Parameters.AddWithValue("status", nextStatus);
            updateOrder.Parameters.AddWithValue("order_id", orderId);
            if (await updateOrder.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "refund_order_state_conflict");
            }
        }

        await using (var updateAttempts = new NpgsqlCommand("""
            UPDATE public.marketplace_course_payment_attempts
            SET status = @status, updated_at = now()
            WHERE order_id = @order_id AND status IN ('captured', 'partially_refunded');
            """, connection, transaction))
        {
            updateAttempts.Parameters.AddWithValue("status", nextStatus);
            updateAttempts.Parameters.AddWithValue("order_id", orderId);
            await updateAttempts.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var paymentEvent = new NpgsqlCommand("""
            INSERT INTO public.marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES (@id, @order_id, @actor, 'refund_recorded', 'finance_admin', @details::jsonb);
            """, connection, transaction))
        {
            paymentEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            paymentEvent.Parameters.AddWithValue("order_id", orderId);
            paymentEvent.Parameters.AddWithValue("actor", actorUserId);
            paymentEvent.Parameters.AddWithValue("details", System.Text.Json.JsonSerializer.Serialize(new
            {
                amountMinor, currencyCode, externalReference, totalRefundedMinor = totalRefunded,
                orderStatus = nextStatus
            }));
            await paymentEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.finance.refund_recorded", entryId, new
            {
                orderId, academyId, amountMinor, currencyCode, externalReference, orderStatus = nextStatus
            }, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return (entryId, null);
    }

    public async Task<(Guid? EntryId, string? Error)> ReverseEntryAsync(
        Guid actorUserId, Guid institutionId, Guid entryId, string idempotencyKey,
        string description, string? externalReference, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        if (entryId == Guid.Empty) return (null, "invalid_entry_id");
        idempotencyKey = (idempotencyKey ?? string.Empty).Trim();
        description = (description ?? string.Empty).Trim();
        externalReference = string.IsNullOrWhiteSpace(externalReference)
            ? null : externalReference.Trim();
        if (idempotencyKey.Length is < 8 or > 128) return (null, "invalid_idempotency_key");
        if (description.Length is < 2 or > 500) return (null, "invalid_description");
        if (externalReference is { Length: > 200 }) return (null, "invalid_external_reference");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        if (!await HasFinanceAccessAsync(connection, transaction, actorUserId,
            institutionId, cancellationToken))
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "institution_finance_forbidden");
        }

        string? academyId;
        string originalType;
        string originalDirection;
        string currencyCode;
        long amountMinor;
        Guid accountId;
        Guid? existingReversal;
        await using (var original = new NpgsqlCommand("""
            SELECT academy_id, entry_type, direction, currency_code,
                   amount_minor, account_id, reversal_of_entry_id
            FROM public.institution_finance_ledger_entries
            WHERE institution_id = @institution_id AND id = @entry_id
            FOR UPDATE;
            """, connection, transaction))
        {
            original.Parameters.AddWithValue("institution_id", institutionId);
            original.Parameters.AddWithValue("entry_id", entryId);
            await using var reader = await original.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "ledger_entry_not_found");
            }
            academyId = reader.IsDBNull(0) ? null : reader.GetString(0);
            originalType = reader.GetString(1);
            originalDirection = reader.GetString(2);
            currencyCode = reader.GetString(3).Trim();
            amountMinor = reader.GetInt64(4);
            accountId = reader.GetGuid(5);
            existingReversal = reader.IsDBNull(6) ? null : reader.GetGuid(6);
        }

        if (originalType is not ("expense" or "payout" or "adjustment")
            || existingReversal is not null)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, "ledger_entry_not_reversible");
        }

        var reversalDirection = originalDirection == "credit" ? "debit" : "credit";
        await AcquireIdempotencyLockAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        var existing = await FindIdempotentEntryAsync(
            connection, transaction, institutionId, idempotencyKey, cancellationToken);
        if (existing is not null)
        {
            var matches = existing.EntryType == "adjustment"
                && existing.Direction == reversalDirection
                && existing.CurrencyCode == currencyCode
                && existing.AmountMinor == amountMinor
                && existing.Description == description
                && existing.ExternalReference == externalReference
                && existing.AcademyId == academyId
                && existing.ReversalOfEntryId == entryId;
            await transaction.RollbackAsync(cancellationToken);
            return matches ? (existing.Id, null) : (null, "idempotency_key_conflict");
        }

        await using (var alreadyReversed = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM public.institution_finance_ledger_entries
                WHERE institution_id = @institution_id AND reversal_of_entry_id = @entry_id
            );
            """, connection, transaction))
        {
            alreadyReversed.Parameters.AddWithValue("institution_id", institutionId);
            alreadyReversed.Parameters.AddWithValue("entry_id", entryId);
            if ((bool)(await alreadyReversed.ExecuteScalarAsync(cancellationToken) ?? false))
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, "ledger_entry_already_reversed");
            }
        }

        var reversalId = Guid.NewGuid();
        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.institution_finance_ledger_entries
                (id, institution_id, academy_id, account_id, entry_type, direction, currency_code,
                 amount_minor, idempotency_key, description, external_reference,
                 actor_user_id, reversal_of_entry_id, metadata)
            VALUES (@id, @institution_id, @academy_id, @account_id, 'adjustment', @direction,
                    @currency, @amount, @key, @description, @reference, @actor,
                    @reversal_of, jsonb_build_object('source', 'institution_finance_reversal'));
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", reversalId);
            insert.Parameters.AddWithValue("institution_id", institutionId);
            insert.Parameters.AddWithValue("academy_id", (object?)academyId ?? DBNull.Value);
            insert.Parameters.AddWithValue("account_id", accountId);
            insert.Parameters.AddWithValue("direction", reversalDirection);
            insert.Parameters.AddWithValue("currency", currencyCode);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            insert.Parameters.AddWithValue("description", description);
            insert.Parameters.AddWithValue("reference", (object?)externalReference ?? DBNull.Value);
            insert.Parameters.AddWithValue("actor", actorUserId);
            insert.Parameters.AddWithValue("reversal_of", entryId);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await RecordAuditAsync(connection, transaction, institutionId, actorUserId,
            "institution.finance.entry_reversed", reversalId, new
            {
                originalEntryId = entryId, reversalDirection, currencyCode, amountMinor
            }, cancellationToken);
        await transaction.CommitAsync(cancellationToken);
        return (reversalId, null);
    }

    private static async Task<Guid> EnsureAccountAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid institutionId, string accountKey, string currencyCode,
        CancellationToken cancellationToken)
    {
        var (name, type) = accountKey switch
        {
            "course_revenue" => ("Course revenue", "revenue"),
            "refund" => ("Course refunds", "contra_revenue"),
            "expense" => ("Institution expenses", "expense"),
            "payout" => ("Institution payouts", "payout"),
            "adjustment" => ("Finance adjustments", "adjustment"),
            _ => throw new ArgumentOutOfRangeException(nameof(accountKey))
        };
        await using var command = new NpgsqlCommand("""
            INSERT INTO public.institution_finance_accounts
                (id, institution_id, account_key, account_name, account_type, currency_code)
            VALUES (@id, @institution_id, @key, @name, @type, @currency)
            ON CONFLICT (institution_id, account_key, currency_code)
            DO UPDATE SET account_name = EXCLUDED.account_name
            RETURNING id;
            """, connection, transaction);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("institution_id", institutionId);
        command.Parameters.AddWithValue("key", accountKey);
        command.Parameters.AddWithValue("name", name);
        command.Parameters.AddWithValue("type", type);
        command.Parameters.AddWithValue("currency", currencyCode);
        return (Guid)(await command.ExecuteScalarAsync(cancellationToken)
            ?? throw new InvalidOperationException("Unable to create institution finance account."));
    }

    private static async Task AcquireIdempotencyLockAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid institutionId, string idempotencyKey, CancellationToken cancellationToken)
    {
        // Serialize concurrent requests that reuse the same tenant-scoped key,
        // including the case where the ledger row does not exist yet.
        await using var command = new NpgsqlCommand(
            "SELECT pg_advisory_xact_lock(hashtextextended(@lock_key, 0));",
            connection, transaction);
        command.Parameters.AddWithValue("lock_key", $"{institutionId:D}:{idempotencyKey}");
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static async Task<InstitutionFinanceLedgerEntry?> FindIdempotentEntryAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, Guid institutionId,
        string idempotencyKey, CancellationToken cancellationToken)
    {
        await using var command = new NpgsqlCommand("""
            SELECT e.id, e.account_id, a.account_key, a.account_name,
                   e.academy_id, e.source_order_id, e.entry_type, e.direction,
                   e.currency_code, e.amount_minor, e.description, e.external_reference,
                   e.actor_user_id, e.created_at,
                   CASE WHEN EXISTS (
                       SELECT 1 FROM public.institution_finance_ledger_entries reversal
                       WHERE reversal.reversal_of_entry_id = e.id
                   ) THEN 'reversed' ELSE 'posted' END AS status,
                   e.reversal_of_entry_id
            FROM public.institution_finance_ledger_entries e
            JOIN public.institution_finance_accounts a
              ON a.institution_id = e.institution_id AND a.id = e.account_id
            WHERE e.institution_id = @institution_id AND e.idempotency_key = @key
            FOR UPDATE OF e;
            """, connection, transaction);
        command.Parameters.AddWithValue("institution_id", institutionId);
        command.Parameters.AddWithValue("key", idempotencyKey);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new InstitutionFinanceLedgerEntry(
            reader.GetGuid(0), reader.GetGuid(1), reader.GetString(2), reader.GetString(3),
            reader.IsDBNull(4) ? null : reader.GetString(4),
            reader.IsDBNull(5) ? null : reader.GetGuid(5),
            reader.GetString(6), reader.GetString(7), reader.GetString(8).Trim(),
            reader.GetInt64(9), reader.GetString(10),
            reader.IsDBNull(11) ? null : reader.GetString(11),
            reader.IsDBNull(12) ? null : reader.GetGuid(12),
            reader.GetString(14),
            reader.IsDBNull(15) ? null : reader.GetGuid(15),
            new DateTimeOffset(DateTime.SpecifyKind(reader.GetDateTime(13), DateTimeKind.Utc)));
    }

    private static async Task<bool> HasFinanceAccessAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid actorUserId, Guid institutionId, CancellationToken cancellationToken)
    {
        await using var command = new NpgsqlCommand("""
            SELECT i.id
            FROM public.institutions i
            JOIN public.institution_memberships m ON m.institution_id = i.id
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            WHERE i.id = @institution_id AND i.status = 'active'
              AND m.user_id = @actor_id AND m.status = 'active'
              AND m.role IN ('institution_owner', 'institution_admin', 'institution_finance')
            LIMIT 1
            FOR UPDATE OF i, m, u;
            """, connection, transaction);
        command.Parameters.AddWithValue("institution_id", institutionId);
        command.Parameters.AddWithValue("actor_id", actorUserId);
        return await command.ExecuteScalarAsync(cancellationToken) is Guid;
    }

    private static async Task RecordAuditAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction,
        Guid institutionId, Guid actorUserId, string action, Guid resourceId,
        object metadata, CancellationToken cancellationToken)
    {
        await using var command = new NpgsqlCommand("""
            INSERT INTO public.institution_audit_events
                (id, institution_id, actor_user_id, action, resource_type, resource_id, metadata)
            VALUES (@id, @institution_id, @actor, @action, 'finance_ledger_entry',
                    @resource_id, @metadata::jsonb);
            """, connection, transaction);
        command.Parameters.AddWithValue("id", Guid.NewGuid());
        command.Parameters.AddWithValue("institution_id", institutionId);
        command.Parameters.AddWithValue("actor", actorUserId);
        command.Parameters.AddWithValue("action", action);
        command.Parameters.AddWithValue("resource_id", resourceId.ToString("D"));
        command.Parameters.AddWithValue("metadata", System.Text.Json.JsonSerializer.Serialize(metadata));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    public ValueTask DisposeAsync() => _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}
