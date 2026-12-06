using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AdminPaymentTransactionLedgerTests
{
    private static MarketplaceBillingStore CreateStore() =>
        new(new ConfigurationBuilder().Build(), NullLogger<MarketplaceBillingStore>.Instance);

    [Theory]
    [InlineData("unknown", null, "invalid_status")]
    [InlineData(null, "US", "invalid_currency")]
    [InlineData(null, "USDD", "invalid_currency")]
    public async Task Ledger_rejects_invalid_status_and_currency_before_database_access(
        string? status, string? currency, string expectedError)
    {
        await using var store = CreateStore();

        var result = await store.ListAdminPaymentTransactionsAsync(
            status, currency, null, null, 1, 25, CancellationToken.None);

        Assert.Null(result.Page);
        Assert.Equal(expectedError, result.Error);
    }

    [Fact]
    public async Task Ledger_rejects_reversed_date_range()
    {
        await using var store = CreateStore();

        var result = await store.ListAdminPaymentTransactionsAsync(
            null, null,
            DateTimeOffset.Parse("2026-02-01T00:00:00Z"),
            DateTimeOffset.Parse("2026-01-01T00:00:00Z"),
            1, 25, CancellationToken.None);

        Assert.Equal("invalid_date_range", result.Error);
    }

    [Fact]
    public async Task Ledger_rejects_date_ranges_longer_than_one_year()
    {
        await using var store = CreateStore();

        var result = await store.ListAdminPaymentTransactionsAsync(
            null, null,
            DateTimeOffset.Parse("2024-01-01T00:00:00Z"),
            DateTimeOffset.Parse("2025-01-02T00:00:00Z"),
            1, 25, CancellationToken.None);

        Assert.Equal("invalid_date_range", result.Error);
    }

    [Theory]
    [InlineData(0, 25)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    public async Task Ledger_rejects_invalid_pagination(int page, int pageSize)
    {
        await using var store = CreateStore();

        var result = await store.ListAdminPaymentTransactionsAsync(
            null, null, null, null, page, pageSize, CancellationToken.None);

        Assert.Equal("invalid_pagination", result.Error);
    }

    [Fact]
    public async Task Valid_query_reports_database_unavailable_without_a_connection()
    {
        await using var store = CreateStore();

        var result = await store.ListAdminPaymentTransactionsAsync(
            "captured", "USD", null, null, 1, 25, CancellationToken.None);

        Assert.Equal("database_unavailable", result.Error);
    }
}
