using System.Text.Json.Nodes;
using Xunit;
using Academiyat.Api;

namespace Academiyat.Api.Tests;

public sealed class MarketplaceBillingMathTests
{
    [Theory]
    [InlineData(10000, 2000, 2000, 8000)]   // 20% of 100.00
    [InlineData(10000, 0, 0, 10000)]        // 0% platform
    [InlineData(10000, 10000, 10000, 0)]    // 100% platform
    [InlineData(1, 2000, 0, 1)]             // floor: 1 * 2000 / 10000 = 0
    [InlineData(999, 2500, 249, 750)]       // 24.9% floor
    [InlineData(0, 2000, 0, 0)]
    public void CalculateSplit_AlwaysBalances(
        long gross, int bps, long expectedPlatform, long expectedCreator)
    {
        var (platform, creator) = MarketplaceBillingStore.CalculateSplit(gross, bps);

        Assert.Equal(expectedPlatform, platform);
        Assert.Equal(expectedCreator, creator);
        Assert.Equal(gross, platform + creator);
    }

    [Fact]
    public void CalculateSplit_RejectsNegativeGross()
    {
        Assert.Throws<ArgumentOutOfRangeException>(
            () => MarketplaceBillingStore.CalculateSplit(-1, 2000));
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(10001)]
    public void CalculateSplit_RejectsInvalidBasisPoints(int bps)
    {
        Assert.Throws<ArgumentOutOfRangeException>(
            () => MarketplaceBillingStore.CalculateSplit(1000, bps));
    }

    [Fact]
    public void IsSameCapturedPaymentIntent_RequiresAllPaymentIdentityAndAmountFieldsToMatch()
    {
        var learner = Guid.NewGuid();
        var creator = Guid.NewGuid();
        var transaction = new PaymentTransactionRecord(
            Guid.NewGuid(), learner, creator, "sandbox", "provider-tx-1",
            "checkout-1", "USD", 2500, 0, "captured", new JsonObject(),
            DateTimeOffset.UtcNow, DateTimeOffset.UtcNow);

        Assert.True(MarketplaceBillingStore.IsSameCapturedPaymentIntent(
            transaction, learner, creator, "SANDBOX", "provider-tx-1", "usd", 2500));
        Assert.False(MarketplaceBillingStore.IsSameCapturedPaymentIntent(
            transaction, Guid.NewGuid(), creator, "sandbox", "provider-tx-1", "USD", 2500));
        Assert.False(MarketplaceBillingStore.IsSameCapturedPaymentIntent(
            transaction, learner, creator, "sandbox", "provider-tx-2", "USD", 2500));
        Assert.False(MarketplaceBillingStore.IsSameCapturedPaymentIntent(
            transaction, learner, creator, "sandbox", "provider-tx-1", "USD", 2501));
    }


    [Theory]
    [InlineData(10000, 0, 0, 0, 10000)]
    [InlineData(10000, 2500, 0, 0, 7500)]
    [InlineData(10000, 10000, 0, 0, 0)]
    [InlineData(10000, 12000, 0, 0, 0)]
    [InlineData(0, 500, 0, 0, 0)]
    [InlineData(-100, 0, 0, 0, 0)]
    [InlineData(100, -50, 0, 0, 100)]
    [InlineData(10000, 0, 2500, 0, 7500)]
    [InlineData(7000, 0, 5000, 3000, 5000)]
    [InlineData(0, 0, 10000, 10000, 0)]
    [InlineData(10000, 1000, 10000, 3000, 2000)]
    public void CalculateNetAvailableBalance_ExcludesPendingAndUnrepresentedPaidPayouts(
        long ledgerAvailable, long reservedPayouts, long paidPayouts,
        long alreadyPaidLedger, long expected)
    {
        Assert.Equal(expected, MarketplaceBillingStore.CalculateNetAvailableBalance(
            ledgerAvailable, reservedPayouts, paidPayouts, alreadyPaidLedger));
    }

    [Theory]
    [InlineData("stripe", null, null, "sandbox", "active", null, null)]
    [InlineData("stripe", "US", "USD", "production", "active", "vault/payments/stripe", null)]
    [InlineData("provider name", null, null, "sandbox", "disabled", null, "invalid_provider_key")]
    [InlineData("stripe", "USA", "USD", "sandbox", "active", null, "invalid_country_code")]
    [InlineData("stripe", "US", "USDX", "sandbox", "active", null, "invalid_currency_code")]
    [InlineData("stripe", null, null, "production", "active", null, "production_credentials_reference_required")]
    [InlineData("stripe", null, null, "sandbox", "unknown", null, "invalid_status")]
    public void ValidateProviderConfigInput_RejectsUnsafeOrIncompleteProviderSettings(
        string providerKey, string? country, string? currency, string environment,
        string status, string? secretReference, string? expectedError)
    {
        Assert.Equal(expectedError, MarketplaceBillingStore.ValidateProviderConfigInput(
            providerKey, country, currency, environment, status, secretReference, null));
    }

    [Fact]
    public void ValidateProviderConfigInput_RejectsOversizedCapabilitiesAndSecretReferences()
    {
        var oversizedCapabilities = new JsonObject
        {
            ["metadata"] = new string('x', 17 * 1024)
        };
        Assert.Equal("provider_capabilities_too_large",
            MarketplaceBillingStore.ValidateProviderConfigInput(
                "stripe", null, null, "sandbox", "disabled", null, oversizedCapabilities));
        Assert.Equal("invalid_credentials_secret_reference",
            MarketplaceBillingStore.ValidateProviderConfigInput(
                "stripe", null, null, "sandbox", "disabled", new string('x', 257), null));
    }

    [Fact]
    public void IsAdapterRegistered_OnlyAllowsConfiguredAdapters()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        var sandbox = new SandboxPaymentProvider(
            configuration,
            Microsoft.Extensions.Logging.Abstractions.NullLogger<SandboxPaymentProvider>.Instance);
        var store = new MarketplaceBillingStore(
            configuration,
            Microsoft.Extensions.Logging.Abstractions.NullLogger<MarketplaceBillingStore>.Instance);
        var resolver = new PaymentProviderResolver(
            new IPaymentProvider[] { sandbox },
            store,
            Microsoft.Extensions.Logging.Abstractions.NullLogger<PaymentProviderResolver>.Instance);

        Assert.True(resolver.IsAdapterRegistered("sandbox", "sandbox"));
        Assert.True(resolver.IsAdapterRegistered("SANDBOX", "SANDBOX"));
        Assert.False(resolver.IsAdapterRegistered("stripe", "production"));
        Assert.False(resolver.IsAdapterRegistered("sandbox", "production"));
        Assert.False(resolver.IsAdapterRegistered(null, "sandbox"));
    }

    [Theory]
    [InlineData("USD", true)]
    [InlineData(" usd ", true)]
    [InlineData("SYP", true)]
    [InlineData("EUR", true)]
    [InlineData("US", false)]
    [InlineData("USDD", false)]
    [InlineData("", false)]
    [InlineData("   ", false)]
    [InlineData("U$D", false)]
    [InlineData("١٢٣", false)]
    [InlineData(null, false)]
    public void IsValidCurrencyCode_RequiresThreeAsciiLetters(
        string? currencyCode, bool expected)
    {
        Assert.Equal(expected, MarketplaceBillingEndpoints.IsValidCurrencyCode(currencyCode));
    }

    [Theory]
    [InlineData("course", true)]
    [InlineData("subscription", true)]
    [InlineData("live_session", true)]
    [InlineData("digital_resource", true)]
    [InlineData("subscription_plan", false)]
    [InlineData("Course", false)]
    [InlineData("", false)]
    [InlineData(null, false)]
    public void IsSupportedProductType_OnlyAllowsPersistedMarketplaceTypes(
        string? productType, bool expected)
    {
        Assert.Equal(expected, MarketplaceBillingEndpoints.IsSupportedProductType(productType));
    }

    [Fact]
    public void TryReadCapturedWebhookAttribution_RequiresBothLearnerAndCreator()
    {
        var learnerId = Guid.NewGuid();
        var creatorId = Guid.NewGuid();
        var courseId = Guid.NewGuid();
        var valid = new JsonObject
        {
            ["learner_user_id"] = learnerId.ToString(),
            ["creator_profile_id"] = creatorId.ToString(),
            ["product_type"] = "course",
            ["course_id"] = courseId.ToString(),
            ["country_code"] = "sa"
        };

        Assert.True(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            valid, out var parsedLearner, out var parsedCreator,
            out var productType, out var country, out var parsedCourseId));
        Assert.Equal(learnerId, parsedLearner);
        Assert.Equal(creatorId, parsedCreator);
        Assert.Equal("course", productType);
        Assert.Equal("SA", country);
        Assert.Equal(courseId, parsedCourseId);

        valid.Remove("learner_user_id");
        Assert.False(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            valid, out _, out _, out _, out _, out _));
    }

    [Theory]
    [InlineData("course")]
    [InlineData("subscription")]
    [InlineData("live_session")]
    [InlineData("digital_resource")]
    public void TryReadCapturedWebhookAttribution_AcceptsSupportedProductTypes(string productType)
    {
        var payload = new JsonObject
        {
            ["learner_user_id"] = Guid.NewGuid().ToString(),
            ["creator_profile_id"] = Guid.NewGuid().ToString(),
            ["product_type"] = productType,
            ["course_id"] = productType == "course" ? Guid.NewGuid().ToString() : null
        };

        Assert.True(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            payload, out _, out _, out var parsedProductType, out _, out _));
        Assert.Equal(productType, parsedProductType);
    }

    [Theory]
    [InlineData("unsupported")]
    [InlineData("COURSE")]
    [InlineData("")]
    [InlineData("subscription_plan")]
    public void TryReadCapturedWebhookAttribution_RejectsUnsupportedProductTypes(string productType)
    {
        var payload = new JsonObject
        {
            ["learner_user_id"] = Guid.NewGuid().ToString(),
            ["creator_profile_id"] = Guid.NewGuid().ToString(),
            ["product_type"] = productType
        };

        Assert.False(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            payload, out _, out _, out _, out _, out _));
    }

    [Fact]
    public void TryReadCapturedWebhookAttribution_RequiresCourseIdForCoursePurchases()
    {
        var payload = new JsonObject
        {
            ["learner_user_id"] = Guid.NewGuid().ToString(),
            ["creator_profile_id"] = Guid.NewGuid().ToString(),
            ["product_type"] = "course"
        };

        Assert.False(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            payload, out _, out _, out _, out _, out _));
    }

    [Fact]
    public void TryReadCapturedWebhookAttribution_RejectsMalformedCountry()
    {
        var payload = new JsonObject
        {
            ["learner_user_id"] = Guid.NewGuid().ToString(),
            ["creator_profile_id"] = Guid.NewGuid().ToString(),
            ["product_type"] = "course",
            ["course_id"] = Guid.NewGuid().ToString(),
            ["country_code"] = "Syria"
        };

        Assert.False(MarketplaceBillingEndpoints.TryReadCapturedWebhookAttribution(
            payload, out _, out _, out _, out _, out _));
    }

    [Fact]
    public void BuildServerOwnedCheckoutMetadata_OverridesClientIdentityAndPreservesSafeMetadata()
    {
        var authenticatedLearner = Guid.NewGuid();
        var selectedCreator = Guid.NewGuid();
        var supplied = new JsonObject
        {
            ["learner_user_id"] = Guid.NewGuid().ToString(),
            ["creator_profile_id"] = Guid.NewGuid().ToString(),
            ["product_type"] = "subscription",
            ["country_code"] = "XX",
            ["campaign"] = "spring"
        };

        var metadata = MarketplaceBillingEndpoints.BuildServerOwnedCheckoutMetadata(
            supplied, authenticatedLearner, selectedCreator, "course", "sa", Guid.NewGuid());

        Assert.Equal(authenticatedLearner.ToString(), metadata["learner_user_id"]?.GetValue<string>());
        Assert.Equal(selectedCreator.ToString(), metadata["creator_profile_id"]?.GetValue<string>());
        Assert.Equal("course", metadata["product_type"]?.GetValue<string>());
        Assert.Equal("SA", metadata["country_code"]?.GetValue<string>());
        Assert.True(Guid.TryParse(metadata["course_id"]?.ToString(), out _));
        Assert.Equal("spring", metadata["campaign"]?.GetValue<string>());
        Assert.NotEqual(authenticatedLearner.ToString(), supplied["learner_user_id"]?.GetValue<string>());
    }

    [Theory]
    [InlineData(null, null)]
    [InlineData("", null)]
    [InlineData("   ", null)]
    [InlineData("x", "x")]
    [InlineData("  checkout-123  ", "checkout-123")]
    [InlineData("abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz", null)]
    public void NormalizeIdempotencyKey_RequiresAndNormalizesStableKey(
        string? input, string? expected)
    {
        Assert.Equal(expected, MarketplaceBillingEndpoints.NormalizeIdempotencyKey(input));
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("", false)]
    [InlineData("   ", false)]
    [InlineData("http://example.com/return", false)]
    [InlineData("javascript:alert(1)", false)]
    [InlineData("https://user:password@example.com/return", false)]
    [InlineData("https://example.com/return", true)]
    [InlineData("  https://example.com/return  ", true)]
    public void TryNormalizeCheckoutReturnUrl_RequiresExplicitSafeHttpsUrl(
        string? input, bool expectedValid)
    {
        var valid = MarketplaceBillingEndpoints.TryNormalizeCheckoutReturnUrl(
            input, out var normalized);

        Assert.Equal(expectedValid, valid);
        if (expectedValid)
            Assert.Equal("https://example.com/return", normalized);
        else
            Assert.Equal("", normalized);
    }

    [Fact]
    public void TryNormalizeCheckoutReturnUrl_RejectsOversizedUrl()
    {
        var input = "https://example.com/" + new string('a', 2048);

        Assert.False(MarketplaceBillingEndpoints.TryNormalizeCheckoutReturnUrl(
            input, out var normalized));
        Assert.Equal("", normalized);
    }

    [Theory]
    [InlineData("paid", null, "provider_payout_reference_required")]
    [InlineData("paid", "", "provider_payout_reference_required")]
    [InlineData("paid", "   ", "provider_payout_reference_required")]
    [InlineData("processing", null, null)]
    [InlineData("approved", "transfer-123", null)]
    public void ValidatePayoutTransferReference_EnforcesReferenceForPaidStatus(
        string status, string? reference, string? expectedError)
    {
        Assert.Equal(
            expectedError,
            MarketplaceBillingStore.ValidatePayoutTransferReference(status, reference));
    }

    [Fact]
    public void ValidatePayoutTransferReference_RejectsOversizedReference()
    {
        var reference = new string('x', 257);

        Assert.Equal(
            "invalid_provider_payout_reference",
            MarketplaceBillingStore.ValidatePayoutTransferReference("paid", reference));
    }

    [Fact]
    public void CalculateSplit_NoFloatingPointDrift_OnLargeAmounts()
    {
        // 1_000_000.00 in minor units with 17.5%
        const long gross = 100_000_000L;
        const int bps = 1750;
        var (platform, creator) = MarketplaceBillingStore.CalculateSplit(gross, bps);

        Assert.Equal(17_500_000L, platform);
        Assert.Equal(82_500_000L, creator);
        Assert.Equal(gross, platform + creator);
    }
}
