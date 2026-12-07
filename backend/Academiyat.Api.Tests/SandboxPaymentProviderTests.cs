using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class SandboxPaymentProviderTests
{
    private static SandboxPaymentProvider CreateProvider(string? secret = null)
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Payments:Sandbox:WebhookSecret"] = secret ?? "test-webhook-secret"
            })
            .Build();
        return new SandboxPaymentProvider(config, NullLogger<SandboxPaymentProvider>.Instance);
    }

    [Fact]
    public async Task CreateCheckoutSession_IsDeterministicForSameIdempotencyKey()
    {
        var provider = CreateProvider();
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), "idem-123", "USD", 5000,
            "course", "SA", "Test", "https://ok", "https://cancel", null);

        var a = await provider.CreateCheckoutSessionAsync(request, CancellationToken.None);
        var b = await provider.CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.True(a.Success);
        Assert.Equal(a.ProviderSessionId, b.ProviderSessionId);
        Assert.Contains("sandbox_sess_", a.ProviderSessionId);
    }

    [Theory]
    [InlineData("http://academy.example/return", "https://academy.example/cancel")]
    [InlineData("/return", "https://academy.example/cancel")]
    [InlineData("https://user:pass@academy.example/return", "https://academy.example/cancel")]
    [InlineData("https://academy.example/return", "javascript:alert(1)")]
    [InlineData("https://academy.example/return", "file:///tmp/cancel")]
    public async Task CreateCheckoutSession_RejectsUnsafeReturnUrls(string successUrl, string cancelUrl)
    {
        var provider = CreateProvider();
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), "idem-unsafe-return", "USD", 5000,
            "course", "SA", "Test", successUrl, cancelUrl, null);

        var result = await provider.CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_return_url", result.ErrorCode);
        Assert.Null(result.CheckoutUrl);
    }

    [Fact]
    public async Task CreateCheckoutSession_RejectsOversizedReturnUrl()
    {
        var provider = CreateProvider();
        var oversizedUrl = "https://academy.example/" + new string('a', 2048);
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), "idem-oversized-return", "USD", 5000,
            "course", "SA", "Test", oversizedUrl, "https://academy.example/cancel", null);

        var result = await provider.CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("invalid_return_url", result.ErrorCode);
    }

    [Fact]
    public async Task CreateCheckoutSession_PreservesExistingReturnUrlQueryAndFragment()
    {
        var provider = CreateProvider();
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), "idem-query", "USD", 5000,
            "course", "SA", "Test",
            "https://ok.example/return?source=app#completed",
            "https://ok.example/cancel", null);

        var result = await provider.CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.True(result.Success);
        var uri = new Uri(result.CheckoutUrl!);
        Assert.Contains("source=app", uri.Query);
        Assert.Contains("sandbox_session=", uri.Query);
        Assert.Contains("status=simulated_success", uri.Query);
        Assert.Equal("#completed", uri.Fragment);
    }

    [Fact]
    public async Task ProcessWebhook_RejectsMissingSignature()
    {
        var provider = CreateProvider();
        var result = await provider.ProcessWebhookAsync(
            "{}", new Dictionary<string, string>(), CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("missing_signature", result.ErrorCode);
    }

    [Fact]
    public async Task ProcessWebhook_RejectsInvalidSignature()
    {
        var provider = CreateProvider();
        var result = await provider.ProcessWebhookAsync(
            "{}",
            new Dictionary<string, string> { ["X-Sandbox-Signature"] = "deadbeef" },
            CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("invalid_signature", result.ErrorCode);
    }

    [Fact]
    public async Task ProcessWebhook_AcceptsValidSignature()
    {
        const string secret = "test-webhook-secret";
        var provider = CreateProvider(secret);
        var body = new JsonObject
        {
            ["event_type"] = "payment.captured",
            ["event_id"] = "sandbox_event_1",
            ["provider_transaction_id"] = "sandbox_tx_1",
            ["idempotency_key"] = "idem-abc",
            ["status"] = "captured",
            ["amount_minor"] = 2500,
            ["currency_code"] = "usd"
        }.ToJsonString();

        var signature = Convert.ToHexString(
            HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes(body)))
            .ToLowerInvariant();

        var result = await provider.ProcessWebhookAsync(
            body,
            new Dictionary<string, string> { ["X-Sandbox-Signature"] = signature },
            CancellationToken.None);

        Assert.True(result.Accepted);
        Assert.Equal("captured", result.Status);
        Assert.Equal(2500, result.AmountMinor);
        Assert.Equal("USD", result.CurrencyCode);
        Assert.Equal("idem-abc", result.IdempotencyKey);
        Assert.Equal("sandbox_event_1", result.ProviderEventId);
    }

    [Fact]
    public async Task ProcessWebhook_RejectsMalformedCurrencyOnNonCaptureEvent()
    {
        const string secret = "test-webhook-secret";
        var provider = CreateProvider(secret);
        var body = new JsonObject
        {
            ["event_type"] = "payment.failed",
            ["status"] = "failed",
            ["provider_transaction_id"] = "sandbox_tx_failed",
            ["currency_code"] = "US1"
        }.ToJsonString();
        var signature = Convert.ToHexString(
            HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes(body)))
            .ToLowerInvariant();

        var result = await provider.ProcessWebhookAsync(
            body,
            new Dictionary<string, string> { ["X-Sandbox-Signature"] = signature },
            CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("invalid_payload", result.ErrorCode);
    }

    [Theory]
    [InlineData("", "invalid_currency")]
    [InlineData("US", "invalid_currency")]
    [InlineData("USDD", "invalid_currency")]
    [InlineData("1SD", "invalid_currency")]
    [InlineData("€UR", "invalid_currency")]
    public async Task Refund_RejectsInvalidCurrency(string currency, string expectedError)
    {
        var provider = CreateProvider();

        var result = await provider.RefundAsync(
            "tx_currency", 1000, currency, "test", CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal(expectedError, result.ErrorCode);
        Assert.Null(result.ProviderRefundId);
    }

    [Fact]
    public async Task Refund_AcceptsLowercaseCurrencyCode()
    {
        var provider = CreateProvider();

        var result = await provider.RefundAsync(
            "tx_currency_lower", 1000, " usd ", "test", CancellationToken.None);

        Assert.True(result.Success);
        Assert.NotNull(result.ProviderRefundId);
    }

    [Fact]
    public async Task Refund_UsesCurrencyAsPartOfDeterministicReference()
    {
        var provider = CreateProvider();

        var usd = await provider.RefundAsync(
            "tx_multi_currency", 1000, "USD", "test", CancellationToken.None);
        var eur = await provider.RefundAsync(
            "tx_multi_currency", 1000, "EUR", "test", CancellationToken.None);

        Assert.True(usd.Success);
        Assert.True(eur.Success);
        Assert.NotEqual(usd.ProviderRefundId, eur.ProviderRefundId);
    }

    [Fact]
    public async Task Refund_ReturnsDeterministicId()
    {
        var provider = CreateProvider();
        var a = await provider.RefundAsync("tx_1", 1000, "USD", "test", CancellationToken.None);
        var b = await provider.RefundAsync("tx_1", 1000, "USD", "test", CancellationToken.None);

        Assert.True(a.Success);
        Assert.Equal(a.ProviderRefundId, b.ProviderRefundId);
    }
}
