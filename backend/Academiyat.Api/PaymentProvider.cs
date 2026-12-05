using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

/// <summary>
/// Independent payment-provider layer. Implementations must never receive or store
/// card numbers / CVV. Secrets live in a vault; only secret references are persisted.
/// </summary>
public interface IPaymentProvider
{
    string ProviderKey { get; }
    string Environment { get; }

    Task<PaymentSessionResult> CreateCheckoutSessionAsync(
        PaymentCheckoutRequest request, CancellationToken ct);

    Task<WebhookProcessResult> ProcessWebhookAsync(
        string rawBody, IReadOnlyDictionary<string, string> headers, CancellationToken ct);

    Task<RefundResult> RefundAsync(
        string providerTransactionId, long amountMinor, string currencyCode, string reason, CancellationToken ct);
}

public sealed record PaymentCheckoutRequest(
    Guid? LearnerUserId,
    Guid CreatorProfileId,
    string IdempotencyKey,
    string CurrencyCode,
    long AmountMinor,
    string ProductType,
    string? CountryCode,
    string? Description,
    string SuccessUrl,
    string CancelUrl,
    JsonObject? Metadata);

public sealed record PaymentSessionResult(
    bool Success,
    string? CheckoutUrl,
    string? ProviderSessionId,
    string? ErrorCode);

public sealed record WebhookProcessResult(
    bool Accepted,
    string? EventType,
    string? ProviderTransactionId,
    string? IdempotencyKey,
    string? Status,
    long? AmountMinor,
    string? CurrencyCode,
    string? ErrorCode);

public sealed record RefundResult(
    bool Success,
    string? ProviderRefundId,
    string? ErrorCode);

/// <summary>
/// Sandbox provider for development and tests. No real money movement.
/// Deterministic session IDs; webhook signature is a simple HMAC of the body.
/// </summary>
public sealed class SandboxPaymentProvider : IPaymentProvider
{
    private readonly string _webhookSecret;
    private readonly ILogger<SandboxPaymentProvider> _logger;

    public SandboxPaymentProvider(IConfiguration configuration, ILogger<SandboxPaymentProvider> logger)
    {
        _logger = logger;
        // Secret reference style — never a real card secret
        _webhookSecret = configuration["Payments:Sandbox:WebhookSecret"]
            ?? "sandbox-webhook-dev-only-not-for-production";
    }

    public string ProviderKey => "sandbox";
    public string Environment => "sandbox";

    public Task<PaymentSessionResult> CreateCheckoutSessionAsync(
        PaymentCheckoutRequest request, CancellationToken ct)
    {
        if (request.AmountMinor < 0)
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_amount"));
        if (string.IsNullOrWhiteSpace(request.IdempotencyKey))
            return Task.FromResult(new PaymentSessionResult(false, null, null, "idempotency_key_required"));

        // Deterministic session id from idempotency key (prevents accidental double sessions in tests)
        var sessionId = "sandbox_sess_" + Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(request.IdempotencyKey))).ToLowerInvariant()[..24];

        var checkoutUrl = $"{request.SuccessUrl}?sandbox_session={sessionId}&status=simulated_success";

        _logger.LogInformation(
            "Sandbox checkout created for creator {Creator} amount {Amount} {Currency} session {Session}",
            request.CreatorProfileId, request.AmountMinor, request.CurrencyCode, sessionId);

        return Task.FromResult(new PaymentSessionResult(true, checkoutUrl, sessionId, null));
    }

    public Task<WebhookProcessResult> ProcessWebhookAsync(
        string rawBody, IReadOnlyDictionary<string, string> headers, CancellationToken ct)
    {
        if (!headers.TryGetValue("X-Sandbox-Signature", out var signature)
            && !headers.TryGetValue("x-sandbox-signature", out signature))
        {
            return Task.FromResult(new WebhookProcessResult(
                false, null, null, null, null, null, null, "missing_signature"));
        }

        var expected = Convert.ToHexString(
            HMACSHA256.HashData(Encoding.UTF8.GetBytes(_webhookSecret), Encoding.UTF8.GetBytes(rawBody)))
            .ToLowerInvariant();

        if (!CryptographicOperations.FixedTimeEquals(
            Encoding.UTF8.GetBytes(expected),
            Encoding.UTF8.GetBytes(signature.Trim().ToLowerInvariant())))
        {
            return Task.FromResult(new WebhookProcessResult(
                false, null, null, null, null, null, null, "invalid_signature"));
        }

        JsonObject? payload;
        try
        {
            payload = JsonNode.Parse(rawBody) as JsonObject;
        }
        catch
        {
            return Task.FromResult(new WebhookProcessResult(
                false, null, null, null, null, null, null, "invalid_payload"));
        }

        if (payload is null)
            return Task.FromResult(new WebhookProcessResult(
                false, null, null, null, null, null, null, "invalid_payload"));

        var eventType = payload["event_type"]?.GetValue<string>() ?? "payment.captured";
        var providerTxId = payload["provider_transaction_id"]?.GetValue<string>();
        var idempotencyKey = payload["idempotency_key"]?.GetValue<string>();
        var status = payload["status"]?.GetValue<string>() ?? "captured";
        long? amount = payload["amount_minor"]?.GetValue<long>();
        var currency = payload["currency_code"]?.GetValue<string>();

        return Task.FromResult(new WebhookProcessResult(
            true, eventType, providerTxId, idempotencyKey, status, amount, currency, null));
    }

    public Task<RefundResult> RefundAsync(
        string providerTransactionId, long amountMinor, string currencyCode, string reason, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(providerTransactionId))
            return Task.FromResult(new RefundResult(false, null, "missing_provider_transaction"));
        if (amountMinor <= 0)
            return Task.FromResult(new RefundResult(false, null, "invalid_amount"));

        var refundId = "sandbox_ref_" + Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(providerTransactionId + amountMinor)))
            .ToLowerInvariant()[..16];

        _logger.LogInformation(
            "Sandbox refund {RefundId} for {ProviderTx} amount {Amount} {Currency}: {Reason}",
            refundId, providerTransactionId, amountMinor, currencyCode, reason);

        return Task.FromResult(new RefundResult(true, refundId, null));
    }
}

/// <summary>
/// Resolves the appropriate provider for a country/currency/environment.
/// Unsupported markets return null — callers must not invent workarounds.
/// </summary>
public sealed class PaymentProviderResolver
{
    private readonly IEnumerable<IPaymentProvider> _providers;
    private readonly MarketplaceBillingStore _billing;
    private readonly ILogger<PaymentProviderResolver> _logger;

    public PaymentProviderResolver(
        IEnumerable<IPaymentProvider> providers,
        MarketplaceBillingStore billing,
        ILogger<PaymentProviderResolver> logger)
    {
        _providers = providers;
        _billing = billing;
        _logger = logger;
    }

    public async Task<IPaymentProvider?> ResolveAsync(
        string? countryCode,
        string? currencyCode,
        string environment,
        CancellationToken ct)
    {
        var config = await _billing.FindActiveProviderAsync(countryCode, currencyCode, environment, ct);
        if (config is null)
        {
            _logger.LogWarning(
                "No active payment provider for country={Country} currency={Currency} env={Env}",
                countryCode, currencyCode, environment);
            return null;
        }

        var provider = _providers.FirstOrDefault(p =>
            p.ProviderKey.Equals(config.ProviderKey, StringComparison.OrdinalIgnoreCase)
            && p.Environment.Equals(environment, StringComparison.OrdinalIgnoreCase));

        if (provider is null)
        {
            _logger.LogWarning("Configured provider {Key} has no registered adapter", config.ProviderKey);
            return null;
        }

        return provider;
    }
}
