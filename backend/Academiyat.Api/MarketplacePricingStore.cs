using Npgsql;

namespace Academiyat.Api;

public sealed record CoursePriceRecord(
    Guid Id,
    string AcademyId,
    string CourseId,
    string CurrencyCode,
    long AmountMinor,
    string? CountryCode,
    DateTimeOffset EffectiveFrom);

public sealed class MarketplacePricingStore(IConfiguration configuration) : IAsyncDisposable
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

    public async Task<CoursePriceRecord?> GetCurrentPriceAsync(
        string academyId, string courseId, string currencyCode, string? countryCode,
        CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        const string sql = """
            SELECT id, academy_id, course_id, currency_code, amount_minor,
                   country_code, effective_from
            FROM marketplace_course_prices
            WHERE academy_id = @academy
              AND course_id = @course
              AND currency_code = @currency
              AND (country_code = @country OR country_code IS NULL)
              AND effective_from <= now()
              AND (effective_until IS NULL OR effective_until > now())
            ORDER BY (country_code IS NOT NULL) DESC, effective_from DESC
            LIMIT 1;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("currency", currencyCode);
        command.Parameters.AddWithValue("country", (object?)countryCode ?? DBNull.Value);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        return new CoursePriceRecord(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
            reader.GetString(3).Trim(), reader.GetInt64(4),
            reader.IsDBNull(5) ? null : reader.GetString(5),
            reader.GetFieldValue<DateTimeOffset>(6));
    }

    public async Task<CoursePriceRecord> SetCurrentPriceAsync(
        string academyId, string courseId, string currencyCode, long amountMinor,
        string? countryCode, Guid actorUserId, string reason, CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await using (var advisoryLock = new NpgsqlCommand(
            "SELECT pg_advisory_xact_lock(hashtext(@lock_key));", connection, transaction))
        {
            advisoryLock.Parameters.AddWithValue("lock_key", $"{academyId}|{courseId}|{currencyCode}|{countryCode ?? string.Empty}");
            await advisoryLock.ExecuteNonQueryAsync(cancellationToken);
        }

        const string previousSql = """
            SELECT amount_minor
            FROM marketplace_course_prices
            WHERE academy_id = @academy AND course_id = @course
              AND currency_code = @currency
              AND country_code IS NOT DISTINCT FROM @country
              AND effective_from <= now()
              AND (effective_until IS NULL OR effective_until > now())
            ORDER BY effective_from DESC
            LIMIT 1;
            """;
        long? previousAmount;
        await using (var previous = new NpgsqlCommand(previousSql, connection, transaction))
        {
            AddPriceScope(previous, academyId, courseId, currencyCode, countryCode);
            var previousResult = await previous.ExecuteScalarAsync(cancellationToken);
            previousAmount = previousResult is null or DBNull ? null : Convert.ToInt64(previousResult);
        }

        const string closeSql = """
            UPDATE marketplace_course_prices
            SET effective_until = now()
            WHERE academy_id = @academy AND course_id = @course
              AND currency_code = @currency
              AND country_code IS NOT DISTINCT FROM @country
              AND effective_until IS NULL;
            """;
        await using (var close = new NpgsqlCommand(closeSql, connection, transaction))
        {
            AddPriceScope(close, academyId, courseId, currencyCode, countryCode);
            await close.ExecuteNonQueryAsync(cancellationToken);
        }

        var id = Guid.NewGuid();
        const string insertSql = """
            INSERT INTO marketplace_course_prices
                (id, academy_id, course_id, currency_code, amount_minor, country_code,
                 effective_from, created_by, change_reason)
            VALUES (@id, @academy, @course, @currency, @amount, @country,
                    now(), @actor, @reason)
            RETURNING effective_from;
            """;
        DateTimeOffset effectiveFrom;
        await using (var insert = new NpgsqlCommand(insertSql, connection, transaction))
        {
            AddPriceScope(insert, academyId, courseId, currencyCode, countryCode);
            insert.Parameters.AddWithValue("id", id);
            insert.Parameters.AddWithValue("amount", amountMinor);
            insert.Parameters.AddWithValue("actor", actorUserId);
            insert.Parameters.AddWithValue("reason", reason);
            effectiveFrom = (DateTimeOffset)(await insert.ExecuteScalarAsync(cancellationToken)
                ?? throw new InvalidOperationException("price_insert_failed"));
        }

        const string auditSql = """
            INSERT INTO marketplace_course_price_audit
                (id, price_id, actor_user_id, previous_amount_minor, new_amount_minor,
                 currency_code, reason)
            VALUES (@id, @price, @actor, @previous, @amount, @currency, @reason);
            """;
        await using (var audit = new NpgsqlCommand(auditSql, connection, transaction))
        {
            audit.Parameters.AddWithValue("id", Guid.NewGuid());
            audit.Parameters.AddWithValue("price", id);
            audit.Parameters.AddWithValue("actor", actorUserId);
            audit.Parameters.AddWithValue("previous", (object?)previousAmount ?? DBNull.Value);
            audit.Parameters.AddWithValue("amount", amountMinor);
            audit.Parameters.AddWithValue("currency", currencyCode);
            audit.Parameters.AddWithValue("reason", reason);
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        await transaction.CommitAsync(cancellationToken);
        return new CoursePriceRecord(id, academyId, courseId, currencyCode, amountMinor,
            countryCode, effectiveFrom);
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }

    private static void AddPriceScope(
        NpgsqlCommand command, string academyId, string courseId,
        string currencyCode, string? countryCode)
    {
        command.Parameters.AddWithValue("academy", academyId);
        command.Parameters.AddWithValue("course", courseId);
        command.Parameters.AddWithValue("currency", currencyCode);
        command.Parameters.AddWithValue("country", (object?)countryCode ?? DBNull.Value);
    }
}
