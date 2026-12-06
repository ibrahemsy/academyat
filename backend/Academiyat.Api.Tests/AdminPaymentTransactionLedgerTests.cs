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
    [InlineData(-10, 0)]
    [InlineData(0, 0)]
    [InlineData(12.9, 12)]
    [InlineData(12.1, 12)]
    [InlineData(9223372036854775807, 9223372036854775807)]
    public void Minor_amounts_are_clamped_to_non_negative_long_range(
        decimal amount, long expected)
    {
        Assert.Equal(expected, MarketplaceBillingStore.ClampMinorAmount(amount));
    }

    [Theory]
    [InlineData(1000, 0, 1000)]
    [InlineData(1000, 250, 750)]
    [InlineData(1000, 1000, 0)]
    [InlineData(1000, 1200, 0)]
    [InlineData(0, 100, 0)]
    [InlineData(500, 125.9, 374)]
    public void Spendable_balance_subtracts_active_reservations_without_going_negative(
        decimal availableEarnings, decimal reservations, long expected)
    {
        Assert.Equal(
            expected,
            MarketplaceBillingStore.CalculateSpendableBalance(availableEarnings, reservations));
    }

    [Fact]
    public void Spendable_balance_saturates_at_long_max_value()
    {
        Assert.Equal(
            long.MaxValue,
            MarketplaceBillingStore.CalculateSpendableBalance(decimal.MaxValue, 0));
    }

    [Theory]
    [InlineData(0, 25)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    public async Task Creator_payout_history_validates_pagination_before_database_access(
        int page, int pageSize)
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorPayoutRequestsAsync(
            Guid.NewGuid(), page, pageSize, CancellationToken.None);
        Assert.Null(result.Page);
        Assert.Equal("invalid_pagination", result.Error);
    }

    [Fact]
    public async Task Creator_payout_history_reports_database_unavailable_for_valid_request()
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorPayoutRequestsAsync(
            Guid.NewGuid(), 1, 25, CancellationToken.None);
        Assert.Null(result.Page);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Theory]
    [InlineData("US", 1, 25, "invalid_currency")]
    [InlineData("USDD", 1, 25, "invalid_currency")]
    [InlineData("USD", 0, 25, "invalid_pagination")]
    [InlineData("USD", 1, 0, "invalid_pagination")]
    [InlineData("USD", 1, 101, "invalid_pagination")]
    public async Task Creator_earnings_ledger_validates_currency_and_pagination_before_database_access(
        string currency, int page, int pageSize, string expectedError)
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorEarningsAsync(
            Guid.NewGuid(), currency, null, null, page, pageSize, CancellationToken.None);
        Assert.Null(result.Page);
        Assert.Equal(expectedError, result.Error);
    }

    [Fact]
    public async Task Creator_earnings_ledger_rejects_reversed_date_range()
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorEarningsAsync(
            Guid.NewGuid(), "USD",
            DateTimeOffset.Parse("2026-12-02T00:00:00Z"),
            DateTimeOffset.Parse("2026-12-01T00:00:00Z"),
            1, 25, CancellationToken.None);
        Assert.Equal("invalid_date_range", result.Error);
    }

    [Fact]
    public async Task Creator_earnings_ledger_rejects_date_ranges_over_366_days()
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorEarningsAsync(
            Guid.NewGuid(), "USD",
            DateTimeOffset.Parse("2025-01-01T00:00:00Z"),
            DateTimeOffset.Parse("2026-01-03T00:00:00Z"),
            1, 25, CancellationToken.None);
        Assert.Equal("invalid_date_range", result.Error);
    }

    [Fact]
    public async Task Creator_earnings_ledger_reports_database_unavailable_after_validating_request()
    {
        await using var store = CreateStore();
        var result = await store.ListCreatorEarningsAsync(
            Guid.NewGuid(), "USD", null, null, 1, 25, CancellationToken.None);
        Assert.Null(result.Page);
        Assert.Equal("database_unavailable", result.Error);
    }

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
    [InlineData(0)]
    [InlineData(501)]
    public async Task Reconciliation_rejects_out_of_range_issue_limit_before_database_access(int limit)
    {
        await using var store = CreateStore();
        var result = await store.GetBillingReconciliationReportAsync(limit, CancellationToken.None);
        Assert.Null(result.Report);
        Assert.Equal("invalid_issue_limit", result.Error);
    }

    [Fact]
    public async Task Reconciliation_reports_database_unavailable_without_a_connection()
    {
        await using var store = CreateStore();
        var result = await store.GetBillingReconciliationReportAsync(100, CancellationToken.None);
        Assert.Null(result.Report);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Fact]
    public async Task Reconciliation_validation_runs_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.GetBillingReconciliationReportAsync(501, CancellationToken.None);
        Assert.Equal("invalid_issue_limit", result.Error);
        Assert.Null(result.Report);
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
    [Fact]
    public async Task Webhook_body_reader_accepts_payload_at_limit()
    {
        var payload = new string('a', 16);
        await using var stream = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(payload));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            stream, null, 16, CancellationToken.None);

        Assert.Equal(payload, result);
    }

    [Fact]
    public async Task Webhook_body_reader_rejects_oversized_stream_without_content_length()
    {
        await using var stream = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(new string('a', 17)));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            stream, null, 16, CancellationToken.None);

        Assert.Null(result);
    }

    [Fact]
    public async Task Webhook_body_reader_rejects_oversized_declared_content_length_before_reading()
    {
        await using var stream = new MemoryStream(System.Text.Encoding.UTF8.GetBytes("small"));

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            stream, 17, 16, CancellationToken.None);

        Assert.Null(result);
        Assert.Equal(0, stream.Position);
    }

    [Fact]
    public async Task Webhook_body_reader_rejects_invalid_utf8()
    {
        await using var stream = new MemoryStream(new byte[] { 0xC3, 0x28 });

        var result = await MarketplaceBillingEndpoints.ReadBoundedWebhookBodyAsync(
            stream, 2, 16, CancellationToken.None);

        Assert.Null(result);
    }

    [Fact]
    public void Provider_transaction_lock_key_normalizes_provider_and_trims_identifiers()
    {
        var key = MarketplaceBillingStore.BuildProviderTransactionLockKey("  Stripe ", "  txn_123  ");

        Assert.Equal("marketplace-provider-tx:stripe:txn_123", key);
    }

    [Theory]
    [InlineData("", "txn_123")]
    [InlineData("stripe", "")]
    [InlineData("stripe", "   ")]
    public void Provider_transaction_lock_key_rejects_missing_identity(string provider, string transactionId)
    {
        Assert.Throws<ArgumentException>(() =>
            MarketplaceBillingStore.BuildProviderTransactionLockKey(provider, transactionId));
    }

    [Theory]
    [InlineData("sandbox", true)]
    [InlineData("SANDBOX", true)]
    [InlineData("stripe", false)]
    [InlineData("adyen", false)]
    [InlineData(null, false)]
    [InlineData("", false)]
    public void Local_ledger_refunds_are_restricted_to_sandbox_provider(
        string? providerKey, bool expected)
    {
        Assert.Equal(expected, MarketplaceBillingStore.SupportsLocalLedgerRefund(providerKey));
    }

    [Fact]
    public async Task Creator_payout_cancellation_reports_database_unavailable_without_connection()
    {
        await using var store = CreateStore();

        var result = await store.CancelCreatorPayoutRequestAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.Null(result.Request);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Fact]
    public async Task Payout_cannot_be_marked_paid_without_provider_transfer_support()
    {
        await using var store = CreateStore();

        var result = await store.ReviewPayoutRequestAsync(
            Guid.NewGuid(), Guid.NewGuid(), "paid", "operator-entered-reference",
            CancellationToken.None);

        Assert.Null(result.Request);
        Assert.Equal("provider_payout_not_supported", result.Error);
    }

    [Theory]
    [InlineData("paid", null, "provider_payout_reference_required")]
    [InlineData("paid", "   ", "provider_payout_reference_required")]
    [InlineData("processing", null, null)]
    [InlineData("failed", "provider-ref-123", null)]
    public void Payout_transfer_reference_validation_requires_reference_only_for_paid_status(
        string status, string? reference, string? expectedError)
    {
        Assert.Equal(
            expectedError,
            MarketplaceBillingStore.ValidatePayoutTransferReference(status, reference));
    }

    [Fact]
    public void Payout_transfer_reference_validation_rejects_oversized_reference()
    {
        var result = MarketplaceBillingStore.ValidatePayoutTransferReference(
            "processing", new string('x', 257));

        Assert.Equal("invalid_provider_payout_reference", result);
    }

    [Fact]
    public async Task Payout_review_rejects_unknown_status_before_database_access()
    {
        await using var store = CreateStore();

        var result = await store.ReviewPayoutRequestAsync(
            Guid.NewGuid(), Guid.NewGuid(), "settled", null, CancellationToken.None);

        Assert.Null(result.Request);
        Assert.Equal("invalid_status", result.Error);
    }


    [Theory]
    [InlineData(0, 25, "invalid_pagination")]
    [InlineData(1, 0, "invalid_pagination")]
    [InlineData(1, 101, "invalid_pagination")]
    public async Task Provider_directory_validates_pagination_before_database_access(
        int page, int pageSize, string expectedError)
    {
        await using var store = CreateStore();
        var result = await store.ListProviderConfigsAsync(
            null, null, null, null, null, page, pageSize, CancellationToken.None);
        Assert.Null(result.Items);
        Assert.Equal(expectedError, result.Error);
    }

    [Theory]
    [InlineData("USA", null, null, "invalid_country_code")]
    [InlineData(null, "USDD", null, "invalid_currency")]
    [InlineData(null, null, "live", "invalid_environment")]
    public async Task Provider_directory_validates_market_and_environment_filters(
        string? country, string? currency, string? environment, string expectedError)
    {
        await using var store = CreateStore();
        var result = await store.ListProviderConfigsAsync(
            null, country, currency, environment, null, 1, 25, CancellationToken.None);
        Assert.Equal(expectedError, result.Error);
    }

    [Fact]
    public async Task Provider_directory_validates_status_before_database_access()
    {
        await using var store = CreateStore();
        var result = await store.ListProviderConfigsAsync(
            null, null, null, null, "ready", 1, 25, CancellationToken.None);
        Assert.Equal("invalid_status", result.Error);
    }

    [Fact]
    public async Task Provider_directory_reports_database_unavailable_for_valid_query()
    {
        await using var store = CreateStore();
        var result = await store.ListProviderConfigsAsync(
            "stripe", "US", "USD", "sandbox", "active", 1, 25, CancellationToken.None);
        Assert.Null(result.Items);
        Assert.Equal("database_unavailable", result.Error);
    }


    [Theory]
    [InlineData("", "US", "USD", "invalid_provider_key")]
    [InlineData("sandbox", "USA", "USD", "invalid_country_code")]
    [InlineData("sandbox", "US", "USDD", "invalid_currency")]
    public async Task Provider_configuration_upsert_validates_identity_and_market_codes_before_database_access(
        string providerKey, string? country, string? currency, string expectedError)
    {
        await using var store = CreateStore();
        var result = await store.UpsertProviderConfigAsync(
            providerKey, country, currency, "sandbox", "disabled", null, null,
            CancellationToken.None);
        Assert.Null(result.Config);
        Assert.Equal(expectedError, result.Error);
    }


}
