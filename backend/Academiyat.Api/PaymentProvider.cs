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
    Guid? CreatorProfileId,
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
    string? ErrorCode,
    string? ProviderEventId = null);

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
        _webhookSecret = configuration["Payments:Sandbox:WebhookSecret"]?.Trim() ?? "";
    }

    public string ProviderKey => "sandbox";
    public string Environment => "sandbox";

    public Task<PaymentSessionResult> CreateCheckoutSessionAsync(
        PaymentCheckoutRequest request, CancellationToken ct)
    {
        if (request.AmountMinor <= 0)
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_amount"));
        if (string.IsNullOrWhiteSpace(request.IdempotencyKey)
            || request.IdempotencyKey.Trim().Length > 128)
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_idempotency_key"));
        if (!TryNormalizeCurrencyCode(request.CurrencyCode, out var currency))
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_currency"));
        if (!IsSafeReturnUrl(request.SuccessUrl) || !IsSafeReturnUrl(request.CancelUrl))
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_return_url"));
        if (request.ProductType == "course"
            && (request.CreatorProfileId is null || request.CreatorProfileId == Guid.Empty))
            return Task.FromResult(new PaymentSessionResult(false, null, null, "invalid_creator"));


        // Deterministic session id from idempotency key (prevents accidental double sessions in tests)
        var sessionId = "sandbox_sess_" + Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(request.IdempotencyKey.Trim()))).ToLowerInvariant()[..24];

        var returnUri = new UriBuilder(request.SuccessUrl);
        var existingQuery = returnUri.Query.TrimStart('?');
        var sessionQuery = $"sandbox_session={sessionId}&status=simulated_success";
        returnUri.Query = string.IsNullOrEmpty(existingQuery)
            ? sessionQuery
            : $"{existingQuery}&{sessionQuery}";
        var checkoutUrl = returnUri.Uri.AbsoluteUri;

        _logger.LogInformation(
            "Sandbox checkout created for creator {Creator} amount {Amount} {Currency} session {Session}",
            request.CreatorProfileId, request.AmountMinor, currency, sessionId);

        return Task.FromResult(new PaymentSessionResult(true, checkoutUrl, sessionId, null));
    }

    private static bool TryNormalizeCurrencyCode(string? value, out string normalized)
    {
        normalized = "";
        var candidate = value?.Trim();
        if (string.IsNullOrEmpty(candidate) || candidate.Length != 3
            || !candidate.All(char.IsAsciiLetter))
            return false;

        normalized = candidate.ToUpperInvariant();
        return true;
    }

    private static bool IsSafeReturnUrl(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length > 2048)
            return false;

        return Uri.TryCreate(value.Trim(), UriKind.Absolute, out var uri)
            && uri.Scheme.Equals(Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)
            && !string.IsNullOrWhiteSpace(uri.Host)
            && string.IsNullOrEmpty(uri.UserInfo);
    }

    public Task<WebhookProcessResult> ProcessWebhookAsync(
        string rawBody, IReadOnlyDictionary<string, string> headers, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(_webhookSecret))
            return Task.FromResult(Rejected("webhook_secret_not_configured"));

        if (string.IsNullOrEmpty(rawBody) || rawBody.Length > 64 * 1024)
            return Task.FromResult(Rejected("invalid_payload"));

        if (!headers.TryGetValue("X-Sandbox-Signature", out var signature)
            && !headers.TryGetValue("x-sandbox-signature", out signature))
            return Task.FromResult(Rejected("missing_signature"));

        var expected = Convert.ToHexString(
            HMACSHA256.HashData(Encoding.UTF8.GetBytes(_webhookSecret), Encoding.UTF8.GetBytes(rawBody)))
            .ToLowerInvariant();
        var supplied = signature.Trim().ToLowerInvariant();
        if (supplied.Length != expected.Length
            || !CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(expected), Encoding.UTF8.GetBytes(supplied)))
            return Task.FromResult(Rejected("invalid_signature"));

        JsonObject? payload;
        try
        {
            payload = JsonNode.Parse(rawBody) as JsonObject;
        }
        catch
        {
            return Task.FromResult(Rejected("invalid_payload"));
        }

        if (payload is null
            || !TryReadString(payload, "event_type", out var eventType)
            || !TryReadString(payload, "status", out var status)
            || !TryReadOptionalString(payload, "provider_transaction_id", out var providerTxId)
            || !TryReadOptionalString(payload, "idempotency_key", out var idempotencyKey)
            || !TryReadOptionalString(payload, "event_id", out var providerEventId)
            || !TryReadOptionalInt64(payload, "amount_minor", out var amount)
            || !TryReadOptionalString(payload, "currency_code", out var currency))
            return Task.FromResult(Rejected("invalid_payload"));

        if (currency is not null && !TryNormalizeCurrencyCode(currency, out _))
            return Task.FromResult(Rejected("invalid_payload"));

        var isCaptured = (eventType, status) == ("payment.captured", "captured");
        var isTerminalWithoutCapture = (eventType, status) is
            ("payment.failed", "failed") or ("payment.cancelled", "cancelled");
        if ((!isCaptured && !isTerminalWithoutCapture)
            || (providerTxId is not null && providerTxId.Length > 256))
            return Task.FromResult(Rejected("invalid_payload"));

        if (isCaptured
            && (string.IsNullOrWhiteSpace(providerTxId)
                || string.IsNullOrWhiteSpace(idempotencyKey)
                || idempotencyKey.Length > 128
                || amount is null or <= 0
                || !TryNormalizeCurrencyCode(currency, out _)))
            return Task.FromResult(Rejected("invalid_payload"));

        return Task.FromResult(new WebhookProcessResult(
            true, eventType, providerTxId, idempotencyKey, status,
            amount, currency is null ? null : currency.ToUpperInvariant(), null, providerEventId));
    }

    private static bool TryReadString(JsonObject payload, string key, out string value)
    {
        if (!TryReadOptionalString(payload, key, out var parsed)
            || string.IsNullOrWhiteSpace(parsed))
        {
            value = "";
            return false;
        }
        value = parsed;
        return true;
    }

    private static bool TryReadOptionalString(JsonObject payload, string key, out string? value)
    {
        value = null;
        if (payload[key] is null) return true;
        if (payload[key] is not JsonValue jsonValue
            || !jsonValue.TryGetValue<string>(out var parsed))
            return false;
        value = parsed.Trim();
        return true;
    }

    private static bool TryReadOptionalInt64(JsonObject payload, string key, out long? value)
    {
        value = null;
        if (payload[key] is null) return true;
        if (payload[key] is not JsonValue jsonValue
            || !jsonValue.TryGetValue<long>(out var parsed))
            return false;
        value = parsed;
        return true;
    }

    private static WebhookProcessResult Rejected(string errorCode) =>
        new(false, null, null, null, null, null, null, errorCode);

    public Task<RefundResult> RefundAsync(
        string providerTransactionId, long amountMinor, string currencyCode, string reason, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(providerTransactionId))
            return Task.FromResult(new RefundResult(false, null, "missing_provider_transaction"));
        if (amountMinor <= 0)
            return Task.FromResult(new RefundResult(false, null, "invalid_amount"));
        if (!TryNormalizeCurrencyCode(currencyCode, out var normalizedCurrency))
            return Task.FromResult(new RefundResult(false, null, "invalid_currency"));

        var refundFingerprint = string.Join(
            ":", providerTransactionId.Trim(), amountMinor, normalizedCurrency);
        var refundId = "sandbox_ref_" + Convert.ToHexString(
            SHA256.HashData(Encoding.UTF8.GetBytes(refundFingerprint)))
            .ToLowerInvariant()[..16];

        _logger.LogInformation(
            "Sandbox refund {RefundId} for {ProviderTx} amount {Amount} {Currency}: {Reason}",
            refundId, providerTransactionId, amountMinor, normalizedCurrency, reason);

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
