using System.Security.Cryptography;
using System.Text;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class SandboxPaymentWebhookValidationTests
{
    private const string Secret = "sandbox-webhook-test-secret";

    private static SandboxPaymentProvider CreateProvider() =>
        new(new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Payments:Sandbox:WebhookSecret"] = Secret
            })
            .Build(), NullLogger<SandboxPaymentProvider>.Instance);

    private static IReadOnlyDictionary<string, string> SignedHeaders(string body)
    {
        var signature = Convert.ToHexString(HMACSHA256.HashData(
            Encoding.UTF8.GetBytes(Secret), Encoding.UTF8.GetBytes(body))).ToLowerInvariant();
        return new Dictionary<string, string> { ["X-Sandbox-Signature"] = signature };
    }

    [Fact]
    public async Task CapturedWebhook_RequiresExplicitEventStatusAndCompletePaymentFields()
    {
        var provider = CreateProvider();
        var body = """
        {
          "event_type":"payment.captured",
          "status":"captured",
          "provider_transaction_id":"tx-123",
          "idempotency_key":"checkout-123",
          "amount_minor":2500,
          "currency_code":"usd"
        }
        """;

        var result = await provider.ProcessWebhookAsync(body, SignedHeaders(body), CancellationToken.None);

        Assert.True(result.Accepted);
        Assert.Equal("payment.captured", result.EventType);
        Assert.Equal("captured", result.Status);
        Assert.Equal("tx-123", result.ProviderTransactionId);
        Assert.Equal("checkout-123", result.IdempotencyKey);
        Assert.Equal(2500, result.AmountMinor);
        Assert.Equal("USD", result.CurrencyCode);
    }

    [Theory]
    [InlineData("""{"status":"captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":1,"currency_code":"USD"}""")]
    [InlineData("""{"event_type":"payment.captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":1,"currency_code":"USD"}""")]
    [InlineData("""{"event_type":"payment.failed","status":"captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":1,"currency_code":"USD"}""")]
    [InlineData("""{"event_type":"payment.captured","status":"captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":0,"currency_code":"USD"}""")]
    [InlineData("""{"event_type":"payment.captured","status":"captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":1,"currency_code":"US1"}""")]
    [InlineData("""{"event_type":"payment.captured","status":"captured","provider_transaction_id":"tx","idempotency_key":"key","amount_minor":"1","currency_code":"USD"}""")]
    public async Task InvalidWebhookPayload_IsRejected(string body)
    {
        var result = await CreateProvider().ProcessWebhookAsync(
            body, SignedHeaders(body), CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("invalid_payload", result.ErrorCode);
    }

    [Fact]
    public async Task FailedWebhook_MayOmitCaptureOnlyFields()
    {
        const string body = """
        {"event_type":"payment.failed","status":"failed"}
        """;

        var result = await CreateProvider().ProcessWebhookAsync(
            body, SignedHeaders(body), CancellationToken.None);

        Assert.True(result.Accepted);
        Assert.Equal("failed", result.Status);
        Assert.Null(result.AmountMinor);
        Assert.Null(result.CurrencyCode);
    }



    [Theory]
    [InlineData(0, "USD", "checkout-1", "invalid_amount")]
    [InlineData(-1, "USD", "checkout-1", "invalid_amount")]
    [InlineData(100, "US1", "checkout-1", "invalid_currency")]
    [InlineData(100, "US", "checkout-1", "invalid_currency")]
    [InlineData(100, "USD", "", "invalid_idempotency_key")]
    public async Task Checkout_RejectsInvalidAmountCurrencyOrIdempotency(
        long amount, string currency, string idempotencyKey, string expectedError)
    {
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), idempotencyKey, currency, amount,
            "course", "US", "Course", "https://example.com/success",
            "https://example.com/cancel", new System.Text.Json.Nodes.JsonObject());

        var result = await CreateProvider().CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal(expectedError, result.ErrorCode);
    }

    [Fact]
    public async Task Checkout_CreatesDeterministicSessionForValidRequest()
    {
        var request = new PaymentCheckoutRequest(
            Guid.NewGuid(), Guid.NewGuid(), " checkout-123 ", "usd", 2500,
            "course", "US", "Course", "https://example.com/success",
            "https://example.com/cancel", new System.Text.Json.Nodes.JsonObject());

        var result = await CreateProvider().CreateCheckoutSessionAsync(request, CancellationToken.None);

        Assert.True(result.Success);
        Assert.NotNull(result.ProviderSessionId);
        Assert.Contains("sandbox_session=", result.CheckoutUrl);
    }

    [Fact]
    public async Task Webhook_IsRejectedWhenSecretIsNotConfigured()
    {
        var provider = new SandboxPaymentProvider(
            new ConfigurationBuilder().Build(),
            NullLogger<SandboxPaymentProvider>.Instance);

        var result = await provider.ProcessWebhookAsync(
            """{"event_type":"payment.captured","status":"captured"}""",
            new Dictionary<string, string>(),
            CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("webhook_secret_not_configured", result.ErrorCode);
    }

    [Theory]
    [InlineData("payment.failed", "failed")]
    [InlineData("payment.cancelled", "cancelled")]
    public async Task TerminalWebhookEvents_AreAcceptedOnlyWithMatchingStatuses(
        string eventType, string status)
    {
        var body = $"""
        {"event_type":"{{eventType}}","status":"{{status}}"}
        """;

        var result = await CreateProvider().ProcessWebhookAsync(
            body, SignedHeaders(body), CancellationToken.None);

        Assert.True(result.Accepted);
        Assert.Equal(eventType, result.EventType);
        Assert.Equal(status, result.Status);
        Assert.Null(result.AmountMinor);
    }

    [Fact]
    public async Task OversizedWebhook_IsRejectedBeforeParsing()
    {
        var body = new string('x', 64 * 1024 + 1);
        var result = await CreateProvider().ProcessWebhookAsync(
            body, SignedHeaders(body), CancellationToken.None);

        Assert.False(result.Accepted);
        Assert.Equal("invalid_payload", result.ErrorCode);
    }
}
