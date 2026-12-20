using System.Text.Json;
using Npgsql;
using NpgsqlTypes;

namespace Academiyat.Api;

public sealed class StudentWalletStore : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource;

    public StudentWalletStore(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        if (!string.IsNullOrWhiteSpace(connectionString))
            _dataSource = NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<object?> GetSnapshotAsync(
        Guid userId, CancellationToken cancellationToken)
    {
        if (_dataSource is null || userId == Guid.Empty) return null;

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        var balances = new List<object>();
        await using (var accounts = new NpgsqlCommand("""
            SELECT currency_code, balance_minor, updated_at
            FROM public.student_wallet_accounts
            WHERE user_id = @user
            ORDER BY currency_code;
            """, connection))
        {
            accounts.Parameters.AddWithValue("user", userId);
            await using var reader = await accounts.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                balances.Add(new
                {
                    currencyCode = reader.GetString(0).Trim(),
                    balanceMinor = reader.GetInt64(1),
                    updatedAt = new DateTimeOffset(
                        DateTime.SpecifyKind(reader.GetDateTime(2), DateTimeKind.Utc))
                });
            }
        }

        var transactions = new List<object>();
        await using (var entries = new NpgsqlCommand("""
            SELECT id, currency_code, entry_type, source, amount_minor,
                   balance_after_minor, note, external_reference,
                   related_order_id, created_at
            FROM public.student_wallet_transactions
            WHERE user_id = @user
            ORDER BY created_at DESC, id DESC
            LIMIT 50;
            """, connection))
        {
            entries.Parameters.AddWithValue("user", userId);
            await using var reader = await entries.ExecuteReaderAsync(cancellationToken);
            while (await reader.ReadAsync(cancellationToken))
            {
                transactions.Add(new
                {
                    id = reader.GetGuid(0),
                    currencyCode = reader.GetString(1).Trim(),
                    entryType = reader.GetString(2),
                    source = reader.GetString(3),
                    amountMinor = reader.GetInt64(4),
                    balanceAfterMinor = reader.GetInt64(5),
                    note = reader.GetString(6),
                    externalReference = reader.IsDBNull(7) ? null : reader.GetString(7),
                    relatedOrderId = reader.IsDBNull(8) ? (Guid?)null : reader.GetGuid(8),
                    createdAt = new DateTimeOffset(
                        DateTime.SpecifyKind(reader.GetDateTime(9), DateTimeKind.Utc))
                });
            }
        }

        return new { balances, transactions };
    }

    public async Task<(Guid? TransactionId, long? BalanceMinor, bool Replayed, string? Error)>
        CreditAsync(
            Guid actorUserId,
            Guid targetUserId,
            string currencyCode,
            long amountMinor,
            string idempotencyKey,
            string note,
            string? externalReference,
            CancellationToken cancellationToken)
    {
        currencyCode = (currencyCode ?? string.Empty).Trim().ToUpperInvariant();
        idempotencyKey = (idempotencyKey ?? string.Empty).Trim();
        note = (note ?? string.Empty).Trim();
        externalReference = string.IsNullOrWhiteSpace(externalReference)
            ? null : externalReference.Trim();

        if (!StudentWalletPolicy.IsValidAdminCredit(
            actorUserId, targetUserId, currencyCode, amountMinor,
            idempotencyKey, note, externalReference))
            return (null, null, false, "invalid_wallet_credit");

        if (_dataSource is null)
            return (null, null, false, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Lock an active student membership before crediting, even when a wallet
        // account already exists. This prevents credits to suspended or inactive users.
        await using (var eligibility = new NpgsqlCommand("""
            SELECT m.user_id
            FROM public.academy_memberships m
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN public.academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.user_id = @user
              AND m.role = 'student'
              AND m.status = 'active'
            FOR UPDATE OF m, u, a;
            """, connection, transaction))
        {
            eligibility.Parameters.AddWithValue("user", targetUserId);
            if (await eligibility.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "active_student_not_found");
            }
        }

        await using (var createAccount = new NpgsqlCommand("""
            INSERT INTO public.student_wallet_accounts
                (id, user_id, currency_code, balance_minor)
            SELECT @id, u.id, @currency, 0
            FROM public.academy_users u
            WHERE u.id = @user
              AND u.is_active = true
              AND EXISTS (
                  SELECT 1
                  FROM public.academy_memberships m
                  WHERE m.user_id = u.id
                    AND m.role = 'student'
                    AND m.status = 'active'
              )
            ON CONFLICT (user_id, currency_code) DO NOTHING;
            """, connection, transaction))
        {
            createAccount.Parameters.AddWithValue("id", Guid.NewGuid());
            createAccount.Parameters.AddWithValue("user", targetUserId);
            createAccount.Parameters.AddWithValue("currency", currencyCode);
            await createAccount.ExecuteNonQueryAsync(cancellationToken);
        }

        Guid accountId;
        long currentBalance;
        await using (var account = new NpgsqlCommand("""
            SELECT id, balance_minor
            FROM public.student_wallet_accounts
            WHERE user_id = @user AND currency_code = @currency
            FOR UPDATE;
            """, connection, transaction))
        {
            account.Parameters.AddWithValue("user", targetUserId);
            account.Parameters.AddWithValue("currency", currencyCode);
            await using var reader = await account.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "active_student_not_found");
            }
            accountId = reader.GetGuid(0);
            currentBalance = reader.GetInt64(1);
        }

        await using (var existing = new NpgsqlCommand("""
            SELECT id, account_id, currency_code, entry_type, source,
                   amount_minor, balance_after_minor, note, external_reference,
                   actor_user_id
            FROM public.student_wallet_transactions
            WHERE user_id = @user AND source = 'admin_credit' AND idempotency_key = @key;
            """, connection, transaction))
        {
            existing.Parameters.AddWithValue("user", targetUserId);
            existing.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                var transactionId = reader.GetGuid(0);
                var sameRequest = reader.GetGuid(1) == accountId
                    && reader.GetString(2).Trim() == currencyCode
                    && reader.GetString(3) == "credit"
                    && reader.GetString(4) == "admin_credit"
                    && reader.GetInt64(5) == amountMinor
                    && reader.GetString(7) == note
                    && (reader.IsDBNull(8) ? null : reader.GetString(8)) == externalReference
                    && reader.GetGuid(9) == actorUserId;
                var balanceAfter = reader.GetInt64(6);
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return sameRequest
                    ? (transactionId, (long?)balanceAfter, true, (string?)null)
                    : (null, null, false, "idempotency_key_conflict");
            }
        }

        if (currentBalance > long.MaxValue - amountMinor)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, false, "wallet_balance_limit_exceeded");
        }

        var newBalance = currentBalance + amountMinor;
        var transactionIdNew = Guid.NewGuid();

        await using (var update = new NpgsqlCommand("""
            UPDATE public.student_wallet_accounts
            SET balance_minor = @balance, updated_at = now()
            WHERE id = @account AND balance_minor = @current;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("balance", newBalance);
            update.Parameters.AddWithValue("account", accountId);
            update.Parameters.AddWithValue("current", currentBalance);
            if (await update.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, "wallet_balance_conflict");
            }
        }

        await using (var insert = new NpgsqlCommand("""
            INSERT INTO public.student_wallet_transactions
                (id, account_id, user_id, currency_code, entry_type, source,
                 amount_minor, balance_after_minor, idempotency_key, related_order_id,
                 note, external_reference, actor_user_id)
            VALUES
                (@id, @account, @user, @currency, 'credit', 'admin_credit',
                 @amount, @balance, @key, NULL, @note, @reference, @actor);
            """, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", transactionIdNew);
            insert.Parameters.AddWithValue("account", accountId);
            insert.Parameters.AddWithValue("user", targetUserId);
            insert.Parameters.AddWithValue("currency", currencyCode);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("balance", newBalance);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            insert.Parameters.AddWithValue("note", note);
            insert.Parameters.AddWithValue("reference", (object?)externalReference ?? DBNull.Value);
            insert.Parameters.AddWithValue("actor", actorUserId);
            await insert.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO public.academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, NULL, 'student.wallet.admin_credit',
                 'student_wallet_transaction', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", actorUserId);
            audit.Parameters.AddWithValue("resource", transactionIdNew.ToString("D"));
            audit.Parameters.AddWithValue("metadata", JsonSerializer.Serialize(new
            {
                targetUserId,
                currencyCode,
                amountMinor,
                balanceAfterMinor = newBalance,
                externalReference
            }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (transactionIdNew, newBalance, false, null);
    }

    public async Task<(Guid? OrderId, string? Status, bool Replayed, long? BalanceMinor, Guid? EnrollmentId, string? Error)>
        CheckoutCourseAsync(
            Guid learnerId,
            string academyId,
            string courseId,
            string idempotencyKey,
            CourseCheckoutPrice price,
            CancellationToken cancellationToken)
    {
        idempotencyKey = (idempotencyKey ?? string.Empty).Trim();
        if (!StudentWalletPolicy.IsValidWalletCheckout(
            learnerId, academyId, courseId, idempotencyKey, price))
            return (null, null, false, null, null, "invalid_checkout_request");

        if (_dataSource is null)
            return (null, null, false, null, null, "database_unavailable");

        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await using (var eligibilityLock = new NpgsqlCommand("""
            SELECT m.user_id
            FROM public.academy_memberships m
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN public.academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy AND m.user_id = @learner
              AND m.status = 'active' AND m.role = 'student'
            FOR UPDATE OF m, u, a;
            """, connection, transaction))
        {
            eligibilityLock.Parameters.AddWithValue("academy", academyId);
            eligibilityLock.Parameters.AddWithValue("learner", learnerId);
            if (await eligibilityLock.ExecuteScalarAsync(cancellationToken) is null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "active_student_membership_required");
            }
        }

        await using (var existing = new NpgsqlCommand("""
            SELECT o.id, o.status, o.academy_id, o.payment_method, o.currency_code,
                   o.subtotal_minor, o.discount_minor, o.total_minor,
                   o.course_snapshot::text,
                   (SELECT i.course_title::text
                    FROM public.marketplace_course_order_items i
                    WHERE i.order_id = o.id
                    ORDER BY i.id
                    LIMIT 1),
                   (SELECT e.id FROM public.course_enrollments e
                    WHERE e.academy_id = o.academy_id
                      AND e.course_id = o.course_snapshot->>'courseId'
                      AND e.user_id = o.learner_user_id
                    LIMIT 1)
            FROM public.marketplace_course_orders o
            WHERE o.learner_user_id = @learner
              AND o.idempotency_key = @key;
            """, connection, transaction))
        {
            existing.Parameters.AddWithValue("learner", learnerId);
            existing.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                var orderId = reader.GetGuid(0);
                var status = reader.GetString(1);
                var replayedEnrollmentId = reader.IsDBNull(10) ? (Guid?)null : reader.GetGuid(10);
                var sameRequest = reader.GetString(2) == academyId
                    && reader.GetString(3) == "wallet"
                    && reader.GetString(4).Trim() == price.CurrencyCode
                    && reader.GetInt64(5) == price.AmountMinor
                    && reader.GetInt64(6) == price.DiscountMinor
                    && reader.GetInt64(7) == price.TotalMinor
                    && ManualCourseOrderPersistencePolicy.AreReplayPayloadsEquivalent(
                        reader.IsDBNull(8) ? null : reader.GetString(8),
                        reader.IsDBNull(9) ? null : reader.GetString(9),
                        price.SnapshotJson,
                        price.TitleJson);
                await reader.CloseAsync();
                if (!sameRequest)
                {
                    await transaction.RollbackAsync(cancellationToken);
                    return (null, null, false, null, null, "idempotency_key_conflict");
                }

                var balanceAfterReplay = await ReadBalanceAsync(
                    connection, transaction, learnerId, price.CurrencyCode, cancellationToken);
                await transaction.CommitAsync(cancellationToken);
                return (orderId, status, true, balanceAfterReplay, replayedEnrollmentId, null);
            }
        }

        await using (var enrollment = new NpgsqlCommand("""
            SELECT status
            FROM public.course_enrollments
            WHERE academy_id = @academy AND course_id = @course AND user_id = @learner;
            """, connection, transaction))
        {
            enrollment.Parameters.AddWithValue("academy", academyId);
            enrollment.Parameters.AddWithValue("course", courseId);
            enrollment.Parameters.AddWithValue("learner", learnerId);
            var status = await enrollment.ExecuteScalarAsync(cancellationToken) as string;
            if (status is not null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return status is "active" or "completed"
                    ? (null, null, false, null, null, "course_enrollment_exists")
                    : (null, null, false, null, null, "enrollment_state_conflict");
            }
        }

        await using (var pending = new NpgsqlCommand("""
            SELECT 1
            FROM public.marketplace_course_orders o
            WHERE o.learner_user_id = @learner
              AND o.academy_id = @academy
              AND o.status IN ('pending_manual_review', 'pending_payment')
              AND o.course_snapshot->>'courseId' = @course
            LIMIT 1;
            """, connection, transaction))
        {
            pending.Parameters.AddWithValue("learner", learnerId);
            pending.Parameters.AddWithValue("academy", academyId);
            pending.Parameters.AddWithValue("course", courseId);
            if (await pending.ExecuteScalarAsync(cancellationToken) is not null)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "checkout_order_pending");
            }
        }

        Guid accountId;
        long currentBalance;
        await using (var account = new NpgsqlCommand("""
            SELECT id, balance_minor
            FROM public.student_wallet_accounts
            WHERE user_id = @learner AND currency_code = @currency
            FOR UPDATE;
            """, connection, transaction))
        {
            account.Parameters.AddWithValue("learner", learnerId);
            account.Parameters.AddWithValue("currency", price.CurrencyCode);
            await using var reader = await account.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
            {
                await reader.CloseAsync();
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "insufficient_wallet_balance");
            }
            accountId = reader.GetGuid(0);
            currentBalance = reader.GetInt64(1);
        }

        if (currentBalance < price.TotalMinor)
        {
            await transaction.RollbackAsync(cancellationToken);
            return (null, null, false, currentBalance, null, "insufficient_wallet_balance");
        }

        var newBalance = currentBalance - price.TotalMinor;
        var orderIdNew = Guid.NewGuid();
        var orderItemId = Guid.NewGuid();
        var walletTransactionId = Guid.NewGuid();

        await using (var createOrder = new NpgsqlCommand("""
            INSERT INTO public.marketplace_course_orders
                (id, learner_user_id, academy_id, idempotency_key, currency_code,
                 subtotal_minor, discount_minor, total_minor, status, payment_method,
                 course_snapshot)
            VALUES
                (@id, @learner, @academy, @key, @currency,
                 @subtotal, @discount, @total, 'pending_payment', 'wallet',
                 @snapshot::jsonb);
            """, connection, transaction))
        {
            createOrder.Parameters.AddWithValue("id", orderIdNew);
            createOrder.Parameters.AddWithValue("learner", learnerId);
            createOrder.Parameters.AddWithValue("academy", academyId);
            createOrder.Parameters.AddWithValue("key", idempotencyKey);
            createOrder.Parameters.AddWithValue("currency", price.CurrencyCode);
            createOrder.Parameters.AddWithValue("subtotal", price.AmountMinor);
            createOrder.Parameters.AddWithValue("discount", price.DiscountMinor);
            createOrder.Parameters.AddWithValue("total", price.TotalMinor);
            createOrder.Parameters.Add("snapshot", NpgsqlDbType.Jsonb).Value = price.SnapshotJson;
            await createOrder.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var item = new NpgsqlCommand("""
            INSERT INTO public.marketplace_course_order_items
                (id, order_id, course_id, course_title, unit_amount_minor,
                 discount_amount_minor, line_total_minor)
            VALUES
                (@id, @order, @course, @title::jsonb, @subtotal, @discount, @total);
            """, connection, transaction))
        {
            item.Parameters.AddWithValue("id", orderItemId);
            item.Parameters.AddWithValue("order", orderIdNew);
            item.Parameters.AddWithValue("course", courseId);
            item.Parameters.Add("title", NpgsqlDbType.Jsonb).Value = price.TitleJson;
            item.Parameters.AddWithValue("subtotal", price.AmountMinor);
            item.Parameters.AddWithValue("discount", price.DiscountMinor);
            item.Parameters.AddWithValue("total", price.TotalMinor);
            await item.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var updateWallet = new NpgsqlCommand("""
            UPDATE public.student_wallet_accounts
            SET balance_minor = @balance, updated_at = now()
            WHERE id = @account AND balance_minor = @current;
            """, connection, transaction))
        {
            updateWallet.Parameters.AddWithValue("balance", newBalance);
            updateWallet.Parameters.AddWithValue("account", accountId);
            updateWallet.Parameters.AddWithValue("current", currentBalance);
            if (await updateWallet.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "wallet_balance_conflict");
            }
        }

        await using (var walletEntry = new NpgsqlCommand("""
            INSERT INTO public.student_wallet_transactions
                (id, account_id, user_id, currency_code, entry_type, source,
                 amount_minor, balance_after_minor, idempotency_key, related_order_id,
                 note, external_reference, actor_user_id)
            VALUES
                (@id, @account, @user, @currency, 'debit', 'course_purchase',
                 @amount, @balance, @key, @order, @note, NULL, @actor);
            """, connection, transaction))
        {
            walletEntry.Parameters.AddWithValue("id", walletTransactionId);
            walletEntry.Parameters.AddWithValue("account", accountId);
            walletEntry.Parameters.AddWithValue("user", learnerId);
            walletEntry.Parameters.AddWithValue("currency", price.CurrencyCode);
            walletEntry.Parameters.AddWithValue("amount", price.TotalMinor);
            walletEntry.Parameters.AddWithValue("balance", newBalance);
            walletEntry.Parameters.AddWithValue("key", idempotencyKey);
            walletEntry.Parameters.AddWithValue("order", orderIdNew);
            walletEntry.Parameters.AddWithValue("note", "Course purchase: " + courseId);
            walletEntry.Parameters.AddWithValue("actor", learnerId);
            await walletEntry.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var createdEvent = new NpgsqlCommand("""
            INSERT INTO public.marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES
                (@id, @order, @actor, 'order_created', 'system', @details::jsonb);
            """, connection, transaction))
        {
            createdEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            createdEvent.Parameters.AddWithValue("order", orderIdNew);
            createdEvent.Parameters.AddWithValue("actor", learnerId);
            createdEvent.Parameters.AddWithValue("details", JsonSerializer.Serialize(new
            {
                paymentMethod = "wallet",
                courseId,
                currencyCode = price.CurrencyCode,
                amountMinor = price.TotalMinor
            }));
            await createdEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var settleOrder = new NpgsqlCommand("""
            UPDATE public.marketplace_course_orders
            SET status = 'paid', paid_at = now(), updated_at = now()
            WHERE id = @order AND status = 'pending_payment';
            """, connection, transaction))
        {
            settleOrder.Parameters.AddWithValue("order", orderIdNew);
            if (await settleOrder.ExecuteNonQueryAsync(cancellationToken) != 1)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "wallet_settlement_conflict");
            }
        }

        Guid enrollmentId;
        await using (var createEnrollment = new NpgsqlCommand("""
            INSERT INTO public.course_enrollments
                (id, academy_id, course_id, user_id, status)
            SELECT @id, m.academy_id, @course, m.user_id, 'active'
            FROM public.academy_memberships m
            JOIN public.academy_users u ON u.id = m.user_id AND u.is_active = true
            JOIN public.academies a ON a.id = m.academy_id AND a.status = 'active'
            WHERE m.academy_id = @academy
              AND m.user_id = @learner
              AND m.role = 'student'
              AND m.status = 'active'
            ON CONFLICT (academy_id, course_id, user_id) DO NOTHING
            RETURNING id;
            """, connection, transaction))
        {
            createEnrollment.Parameters.AddWithValue("id", Guid.NewGuid());
            createEnrollment.Parameters.AddWithValue("academy", academyId);
            createEnrollment.Parameters.AddWithValue("course", courseId);
            createEnrollment.Parameters.AddWithValue("learner", learnerId);
            var value = await createEnrollment.ExecuteScalarAsync(cancellationToken);
            if (value is not Guid id)
            {
                await transaction.RollbackAsync(cancellationToken);
                return (null, null, false, null, null, "enrollment_state_conflict");
            }
            enrollmentId = id;
        }

        await using (var link = new NpgsqlCommand("""
            INSERT INTO public.course_enrollment_payment_links
                (enrollment_id, order_item_id)
            VALUES (@enrollment, @item);
            """, connection, transaction))
        {
            link.Parameters.AddWithValue("enrollment", enrollmentId);
            link.Parameters.AddWithValue("item", orderItemId);
            await link.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var capturedEvent = new NpgsqlCommand("""
            INSERT INTO public.marketplace_course_payment_events
                (id, order_id, actor_user_id, event_type, source, details)
            VALUES
                (@id, @order, @actor, 'payment_captured', 'system', @details::jsonb);
            """, connection, transaction))
        {
            capturedEvent.Parameters.AddWithValue("id", Guid.NewGuid());
            capturedEvent.Parameters.AddWithValue("order", orderIdNew);
            capturedEvent.Parameters.AddWithValue("actor", learnerId);
            capturedEvent.Parameters.AddWithValue("details", JsonSerializer.Serialize(new
            {
                paymentMethod = "wallet",
                walletTransactionId,
                enrollmentId,
                balanceAfterMinor = newBalance
            }));
            await capturedEvent.ExecuteNonQueryAsync(cancellationToken);
        }

        await using (var audit = new NpgsqlCommand("""
            INSERT INTO public.academy_audit_events
                (id, actor_user_id, academy_id, action, resource_type, resource_id, metadata)
            VALUES
                (@id, @actor, @academy, 'course.checkout.wallet_paid',
                 'course_order', @resource, @metadata::jsonb);
            """, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("actor", learnerId);
            audit.Parameters.AddWithValue("academy", academyId);
            audit.Parameters.AddWithValue("resource", orderIdNew.ToString("D"));
            audit.Parameters.AddWithValue("metadata", JsonSerializer.Serialize(new
            {
                courseId,
                currencyCode = price.CurrencyCode,
                amountMinor = price.TotalMinor,
                walletTransactionId,
                enrollmentId,
                balanceAfterMinor = newBalance
            }));
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return (orderIdNew, "paid", false, newBalance, enrollmentId, null);
    }

    private static async Task<long?> ReadBalanceAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        Guid userId,
        string currencyCode,
        CancellationToken cancellationToken)
    {
        await using var command = new NpgsqlCommand("""
            SELECT balance_minor
            FROM public.student_wallet_accounts
            WHERE user_id = @user AND currency_code = @currency;
            """, connection, transaction);
        command.Parameters.AddWithValue("user", userId);
        command.Parameters.AddWithValue("currency", currencyCode);
        var value = await command.ExecuteScalarAsync(cancellationToken);
        return value is long balance ? balance : null;
    }

    public ValueTask DisposeAsync() =>
        _dataSource?.DisposeAsync() ?? ValueTask.CompletedTask;
}
