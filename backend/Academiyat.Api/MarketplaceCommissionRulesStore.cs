using Npgsql;

namespace Academiyat.Api;

public sealed record CommissionRuleRecord(
    Guid Id, Guid? CreatorProfileId, string? CountryCode, string ProductType,
    int CommissionBasisPoints, DateTimeOffset EffectiveFrom,
    DateTimeOffset? EffectiveUntil, Guid CreatedBy, DateTimeOffset CreatedAt);

public sealed class MarketplaceCommissionRulesStore(IConfiguration configuration) : IAsyncDisposable
{
    private readonly NpgsqlDataSource? _dataSource = CreateDataSource(configuration);

    private static NpgsqlDataSource? CreateDataSource(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("Academiyat")
            ?? configuration["Database:ConnectionString"];
        return string.IsNullOrWhiteSpace(connectionString) ? null : NpgsqlDataSource.Create(connectionString);
    }

    public bool IsAvailable => _dataSource is not null;

    public async Task<IReadOnlyList<CommissionRuleRecord>> ListAsync(CancellationToken ct)
    {
        if (_dataSource is null) throw new InvalidOperationException("database_unavailable");
        const string sql = """
            SELECT id, creator_profile_id, country_code, product_type, commission_basis_points,
                   effective_from, effective_until, created_by, created_at
            FROM marketplace_commission_rules
            ORDER BY effective_from DESC, created_at DESC, id
            LIMIT 500;
            """;
        var rows = new List<CommissionRuleRecord>();
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
            rows.Add(ReadRule(reader));
        return rows;
    }

    public async Task<(CommissionRuleRecord? Rule, string? Error)> CreateAsync(
        Guid? creatorProfileId, string? countryCode, string productType,
        int basisPoints, DateTimeOffset effectiveFrom, Guid actorId, CancellationToken ct)
    {
        if (_dataSource is null) return (null, "database_unavailable");
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        var scope = $"{creatorProfileId?.ToString("D") ?? "*"}|{countryCode ?? "*"}|{productType}";
        await using (var advisory = new NpgsqlCommand(
            "SELECT pg_advisory_xact_lock(hashtext(@scope));", connection, transaction))
        {
            advisory.Parameters.AddWithValue("scope", scope);
            await advisory.ExecuteNonQueryAsync(ct);
        }

        if (creatorProfileId is not null)
        {
            await using var creatorCheck = new NpgsqlCommand("""
                SELECT EXISTS (
                    SELECT 1 FROM creator_workspaces
                    WHERE id=@creator AND status='active'
                );
                """, connection, transaction);
            creatorCheck.Parameters.AddWithValue("creator", creatorProfileId.Value);
            if (await creatorCheck.ExecuteScalarAsync(ct) is not true)
                return (null, "creator_profile_not_active");
        }

        await using (var future = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1 FROM marketplace_commission_rules
                WHERE creator_profile_id IS NOT DISTINCT FROM @creator
                  AND country_code IS NOT DISTINCT FROM @country
                  AND product_type=@product
                  AND effective_until IS NULL
                  AND effective_from >= @effective
            );
            """, connection, transaction))
        {
            AddScope(future, creatorProfileId, countryCode, productType);
            future.Parameters.AddWithValue("effective", effectiveFrom);
            if (await future.ExecuteScalarAsync(ct) is true)
                return (null, "future_rule_conflict");
        }

        await using (var close = new NpgsqlCommand("""
            UPDATE marketplace_commission_rules
            SET effective_until=@effective
            WHERE creator_profile_id IS NOT DISTINCT FROM @creator
              AND country_code IS NOT DISTINCT FROM @country
              AND product_type=@product
              AND effective_until IS NULL
              AND effective_from < @effective;
            """, connection, transaction))
        {
            AddScope(close, creatorProfileId, countryCode, productType);
            close.Parameters.AddWithValue("effective", effectiveFrom);
            await close.ExecuteNonQueryAsync(ct);
        }

        var id = Guid.NewGuid();
        const string insertSql = """
            INSERT INTO marketplace_commission_rules
                (id, creator_profile_id, country_code, product_type,
                 commission_basis_points, effective_from, created_by)
            VALUES (@id, @creator, @country, @product, @basis, @effective, @actor)
            RETURNING id, creator_profile_id, country_code, product_type,
                      commission_basis_points, effective_from, effective_until, created_by, created_at;
            """;
        CommissionRuleRecord result;
        await using (var insert = new NpgsqlCommand(insertSql, connection, transaction))
        {
            insert.Parameters.AddWithValue("id", id);
            AddScope(insert, creatorProfileId, countryCode, productType);
            insert.Parameters.AddWithValue("basis", basisPoints);
            insert.Parameters.AddWithValue("effective", effectiveFrom);
            insert.Parameters.AddWithValue("actor", actorId);
            await using var reader = await insert.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return (null, "rule_insert_failed");
            result = ReadRule(reader);
        }
        await transaction.CommitAsync(ct);
        return (result, null);
    }

    public async Task<string?> DeactivateAsync(Guid ruleId, CancellationToken ct)
    {
        if (_dataSource is null) return "database_unavailable";
        const string sql = """
            UPDATE marketplace_commission_rules
            SET effective_until = CASE
                WHEN effective_from >= now() THEN effective_from + interval '1 microsecond'
                ELSE now()
            END
            WHERE id=@id AND effective_until IS NULL
            RETURNING id;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(ct);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("id", ruleId);
        return await command.ExecuteScalarAsync(ct) is Guid ? null : "rule_not_active";
    }

    private static void AddScope(
        NpgsqlCommand command, Guid? creatorProfileId, string? countryCode, string productType)
    {
        command.Parameters.AddWithValue("creator", (object?)creatorProfileId ?? DBNull.Value);
        command.Parameters.AddWithValue("country", (object?)countryCode ?? DBNull.Value);
        command.Parameters.AddWithValue("product", productType);
    }

    private static CommissionRuleRecord ReadRule(NpgsqlDataReader reader) => new(
        reader.GetGuid(0),
        reader.IsDBNull(1) ? null : reader.GetGuid(1),
        reader.IsDBNull(2) ? null : reader.GetString(2).Trim(),
        reader.GetString(3),
        reader.GetInt32(4),
        reader.GetFieldValue<DateTimeOffset>(5),
        reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6),
        reader.GetGuid(7),
        reader.GetFieldValue<DateTimeOffset>(8));

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
