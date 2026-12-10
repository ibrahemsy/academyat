using Npgsql;

namespace Academiyat.Api;

public sealed record CourseOrderRecord(
    Guid Id, string AcademyId, string CourseId, Guid LearnerUserId,
    string CurrencyCode, long ListAmountMinor, long DiscountAmountMinor,
    long TotalAmountMinor, string Status, string IdempotencyKey);

public sealed partial class MarketplaceCheckoutStore(IConfiguration configuration) : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource = CreateDataSource(configuration);

    private static NpgsqlDataSource? CreateDataSource(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        return string.IsNullOrWhiteSpace(connectionString)
            ? null
            : NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<(CourseOrderRecord? Order, string? Error)> CreateOrderAsync(
        Guid learnerUserId, string academyId, string courseId, string currencyCode,
        long listAmountMinor, string idempotencyKey, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Serialize checkout attempts for one learner/course pair. This prevents two
        // concurrent requests with different idempotency keys from creating parallel orders.
        var lockKey = $"{learnerUserId:N}:{academyId}:{courseId}";
        await using (var courseLock = new NpgsqlCommand(
            "SELECT pg_advisory_xact_lock(hashtextextended(@lock_key, 0));",
            connection, transaction))
        {
            courseLock.Parameters.AddWithValue("lock_key", lockKey);
            await courseLock.ExecuteNonQueryAsync(cancellationToken);
        }

        // Idempotent retries must return the original order before duplicate-open-order
        // guards run. Otherwise a network retry with the same key would be rejected.
        await using (var idempotencyCheck = new NpgsqlCommand("""
            SELECT id, academy_id, course_id, learner_user_id, currency_code,
                   list_amount_minor, discount_amount_minor, total_amount_minor,
                   status, idempotency_key
            FROM marketplace_course_orders
            WHERE idempotency_key=@key
            FOR UPDATE;
            """, connection, transaction))
        {
            idempotencyCheck.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await idempotencyCheck.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                var existingOrder = ReadOrder(reader);
                if (existingOrder.LearnerUserId != learnerUserId
                    || existingOrder.AcademyId != academyId
                    || existingOrder.CourseId != courseId
                    || existingOrder.CurrencyCode != currencyCode)
                    return (null, "idempotency_key_reused");
                await reader.CloseAsync();
                await transaction.CommitAsync(cancellationToken);
                return (existingOrder, null);
            }
        }

        await using (var enrollmentCheck = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM course_enrollments
                WHERE user_id=@learner AND academy_id=@academy AND course_id=@course
                  AND status IN ('active','completed')
            );
            """, connection, transaction))
        {
            enrollmentCheck.Parameters.AddWithValue("learner", learnerUserId);
            enrollmentCheck.Parameters.AddWithValue("academy", academyId);
            enrollmentCheck.Parameters.AddWithValue("course", courseId);
            if (await enrollmentCheck.ExecuteScalarAsync(cancellationToken) is true)
                return (null, "already_enrolled");
        }

        await using (var openOrderCheck = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM marketplace_course_orders
                WHERE learner_user_id=@learner AND academy_id=@academy AND course_id=@course
                  AND (
                      status = 'payment_review'
                      OR (status = 'pending_payment'
                          AND (expires_at IS NULL OR expires_at > now()))
                  )
            );
            """, connection, transaction))
        {
            openOrderCheck.Parameters.AddWithValue("learner", learnerUserId);
            openOrderCheck.Parameters.AddWithValue("academy", academyId);
            openOrderCheck.Parameters.AddWithValue("course", courseId);
            if (await openOrderCheck.ExecuteScalarAsync(cancellationToken) is true)
                return (null, "checkout_already_open");
        }

        const string insertSql = """
            INSERT INTO marketplace_course_orders
                (id, learner_user_id, academy_id, course_id, creator_profile_id, currency_code,
                 list_amount_minor, discount_amount_minor, total_amount_minor,
                 status, idempotency_key, expires_at)
            SELECT @id, @learner, @academy, @course,
                   (SELECT cw.id
                    FROM academy_course_instructors ci
                    JOIN creator_workspaces cw ON cw.user_id=ci.user_id AND cw.status='active'
                    WHERE ci.academy_id=@academy AND ci.course_id=@course
                      AND ci.responsibility='lead_instructor'
                    ORDER BY ci.assigned_at ASC
                    LIMIT 1),
                   @currency, @amount, 0, @amount, 'pending_payment', @key,
                   now() + interval '24 hours'
            ON CONFLICT (idempotency_key) DO NOTHING
            RETURNING id, academy_id, course_id, learner_user_id, currency_code,
                      list_amount_minor, discount_amount_minor, total_amount_minor,
                      status, idempotency_key;
            """;
        CourseOrderRecord? order;
        await using (var insert = new NpgsqlCommand(insertSql, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", Guid.NewGuid());
            insert.Parameters.AddWithValue("learner", learnerUserId);
            insert.Parameters.AddWithValue("academy", academyId);
            insert.Parameters.AddWithValue("course", courseId);
            insert.Parameters.AddWithValue("currency", currencyCode);
            insert.Parameters.AddWithValue("amount", listAmountMinor);
            insert.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await insert.ExecuteReaderAsync(cancellationToken);
            order = await reader.ReadAsync(cancellationToken) ? ReadOrder(reader) : null;
        }

        if (order is null)
        {
            const string existingSql = """
                SELECT id, academy_id, course_id, learner_user_id, currency_code,
                       list_amount_minor, discount_amount_minor, total_amount_minor,
                       status, idempotency_key
                FROM marketplace_course_orders
                WHERE idempotency_key = @key
                FOR UPDATE;
                """;
            await using var existing = new NpgsqlCommand(existingSql, connection, transaction);
            existing.Parameters.AddWithValue("key", idempotencyKey);
            await using var reader = await existing.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return (null, "idempotency_conflict");
            order = ReadOrder(reader);
            if (order.LearnerUserId != learnerUserId
                || order.AcademyId != academyId
                || order.CourseId != courseId
                || order.CurrencyCode != currencyCode)
                return (null, "idempotency_key_reused");
        }

        await transaction.CommitAsync(cancellationToken);
        return (order, null);
    }

    public async Task<CourseOrderRecord?> GetOrderAsync(
        Guid orderId, Guid learnerUserId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) return null;
        const string sql = """
            SELECT id, academy_id, course_id, learner_user_id, currency_code,
                   list_amount_minor, discount_amount_minor, total_amount_minor,
                   status, idempotency_key
            FROM marketplace_course_orders
            WHERE id=@order AND learner_user_id=@learner;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("order", orderId);
        command.Parameters.AddWithValue("learner", learnerUserId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        return await reader.ReadAsync(cancellationToken) ? ReadOrder(reader) : null;
    }

    private static CourseOrderRecord ReadOrder(NpgsqlDataReader reader) => new(
        reader.GetGuid(0), reader.GetString(1), reader.GetString(2), reader.GetGuid(3),
        reader.GetString(4).Trim(), reader.GetInt64(5), reader.GetInt64(6),
        reader.GetInt64(7), reader.GetString(8), reader.GetString(9));

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
