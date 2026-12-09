using Npgsql;

namespace Academiyat.Api;

public sealed record CreatorEarningsSummary(
    string CurrencyCode, long GrossMinor, long PlatformCommissionMinor,
    long CreatorNetMinor, long PendingMinor, long AvailableMinor,
    long HeldMinor, long PaidMinor);

public sealed class MarketplaceCreatorEarningsStore(IConfiguration configuration) : IAsyncDisposable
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

    public async Task<IReadOnlyList<CreatorEarningsSummary>> GetSummaryAsync(
        Guid creatorUserId, CancellationToken cancellationToken)
    {
        if (_dataSource is null) throw new InvalidOperationException("Database unavailable.");

        const string sql = """
            SELECT e.currency_code,
                   COALESCE(SUM(e.gross_amount_minor),0)::bigint,
                   COALESCE(SUM(e.platform_amount_minor),0)::bigint,
                   COALESCE(SUM(e.creator_amount_minor),0)::bigint,
                   COALESCE(SUM(e.creator_amount_minor) FILTER (
                       WHERE e.status='pending' AND (e.available_at IS NULL OR e.available_at > now())
                   ),0)::bigint,
                   COALESCE(SUM(e.creator_amount_minor) FILTER (
                       WHERE e.status='available'
                          OR (e.status='pending' AND e.available_at <= now())
                   ),0)::bigint,
                   COALESCE(SUM(e.creator_amount_minor) FILTER (WHERE e.status='held'),0)::bigint,
                   COALESCE(SUM(e.creator_amount_minor) FILTER (WHERE e.status='paid'),0)::bigint
            FROM creator_workspaces w
            JOIN marketplace_commission_entries e ON e.creator_profile_id=w.id
            WHERE w.user_id=@user AND w.status='active'
              AND e.status <> 'reversed'
            GROUP BY e.currency_code
            ORDER BY e.currency_code;
            """;
        await using var connection = await _dataSource.OpenConnectionAsync(cancellationToken);
        await using var command = new NpgsqlCommand(sql, connection);
        command.Parameters.AddWithValue("user", creatorUserId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var results = new List<CreatorEarningsSummary>();
        while (await reader.ReadAsync(cancellationToken))
        {
            results.Add(new CreatorEarningsSummary(
                reader.GetString(0).Trim(), reader.GetInt64(1), reader.GetInt64(2),
                reader.GetInt64(3), reader.GetInt64(4), reader.GetInt64(5),
                reader.GetInt64(6), reader.GetInt64(7)));
        }
        return results;
    }

    public async ValueTask DisposeAsync()
    {
        if (_dataSource is not null) await _dataSource.DisposeAsync();
    }
}
