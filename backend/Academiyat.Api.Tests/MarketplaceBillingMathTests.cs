using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using System.Text.Json.Nodes;
using Xunit;
using Academiyat.Api;

namespace Academiyat.Api.Tests;

public sealed class MarketplaceBillingMathTests
{
    [Theory]
    [InlineData(null, true, null)]
    [InlineData("", true, null)]
    [InlineData(" all ", true, null)]
    [InlineData("REQUESTED", true, "requested")]
    [InlineData(" Under_Review ", true, "under_review")]
    [InlineData("approved", true, "approved")]
    [InlineData("processing", true, "processing")]
    [InlineData("paid", false, null)]
    [InlineData("failed", false, null)]
    [InlineData("rejected", false, null)]
    [InlineData("cancelled", false, null)]
    [InlineData("unknown", false, null)]
    public void TryNormalizeAdminPayoutStatusFilter_OnlyAllowsOpenQueueStates(
        string? input, bool expectedValid, string? expectedStatus)
    {
        Assert.Equal(
            expectedValid,
            MarketplaceBillingStore.TryNormalizeAdminPayoutStatusFilter(input, out var actual));
        Assert.Equal(expectedStatus, actual);
    }

    [Theory]
    [InlineData(1, 1, true)]
    [InlineData(1, 25, true)]
    [InlineData(1, 100, true)]
    [InlineData(2, 25, true)]
    [InlineData(0, 25, false)]
    [InlineData(-1, 25, false)]
    [InlineData(1, 0, false)]
    [InlineData(1, -1, false)]
    [InlineData(1, 101, false)]
    [InlineData(int.MaxValue, 100, true)]
    public void IsValidAdminPayoutPagination_EnforcesSafePageBounds(
        int page, int pageSize, bool expected)
    {
        Assert.Equal(
            expected,
            MarketplaceBillingStore.IsValidAdminPayoutPagination(page, pageSize));
    }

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
    [InlineData("requested", "under_review", true)]
    [InlineData("requested", "approved", true)]
    [InlineData("requested", "rejected", true)]
    [InlineData("requested", "cancelled", true)]
    [InlineData("under_review", "under_review", true)]
    [InlineData("under_review", "approved", true)]
    [InlineData("under_review", "rejected", true)]
    [InlineData("under_review", "cancelled", true)]
    [InlineData("approved", "processing", true)]
    [InlineData("approved", "rejected", true)]
    [InlineData("approved", "cancelled", true)]
    [InlineData("processing", "failed", true)]
    [InlineData("requested", "processing", false)]
    [InlineData("approved", "under_review", false)]
    [InlineData("processing", "paid", false)]
    [InlineData("processing", "cancelled", false)]
    [InlineData("failed", "processing", false)]
    [InlineData("rejected", "approved", false)]
    [InlineData("cancelled", "approved", false)]
    [InlineData("paid", "refunded", false)]
    [InlineData("unknown", "approved", false)]
    [InlineData("requested", "unknown", false)]
    [InlineData(null, "approved", false)]
    [InlineData("requested", null, false)]
    public void CanTransitionPayoutStatus_EnforcesLifecycleMatrix(
        string? currentStatus, string? newStatus, bool expected)
    {
        Assert.Equal(
            expected,
            MarketplaceBillingStore.CanTransitionPayoutStatus(currentStatus, newStatus));
    }

    [Fact]
    public void CanTransitionPayoutStatus_NormalizesCaseAndWhitespace()
    {
        Assert.True(MarketplaceBillingStore.CanTransitionPayoutStatus(
            " Requested ", " APPROVED "));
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
    public async Task AdminBillingPlanList_ReportsDatabaseUnavailableInsteadOfEmptyList()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new MarketplaceBillingStore(
            configuration,
            NullLogger<MarketplaceBillingStore>.Instance);

        var (plans, error) = await store.ListPlansWithStatusAsync(
            activeOnly: true,
            CancellationToken.None);

        Assert.Empty(plans);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task AdminPayoutQueue_ReportsDatabaseUnavailableInsteadOfEmptyQueue()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new MarketplaceBillingStore(
            configuration,
            NullLogger<MarketplaceBillingStore>.Instance);

        var (requests, error) = await store.ListOpenPayoutRequestsWithStatusAsync(
            CancellationToken.None);

        Assert.Empty(requests);
        Assert.Equal("database_unavailable", error);
    }

    [Theory]
    [InlineData(null, true, null)]
    [InlineData("", true, null)]
    [InlineData("   ", true, null)]
    [InlineData("us", true, "US")]
    [InlineData(" Sa ", true, "SA")]
    [InlineData("S", false, null)]
    [InlineData("USA", false, null)]
    [InlineData("1A", false, null)]
    [InlineData("ÄA", false, null)]
    public void TryNormalizeCountryCode_RequiresTwoAsciiLettersOrNull(
        string? input, bool expectedValid, string? expected)
    {
        var valid = MarketplaceBillingStore.TryNormalizeCountryCode(input, out var normalized);

        Assert.Equal(expectedValid, valid);
        Assert.Equal(expected, normalized);
    }

    [Theory]
    [InlineData(null, true, null)]
    [InlineData("", true, null)]
    [InlineData("   ", true, null)]
    [InlineData("usd", true, "USD")]
    [InlineData(" Gbp ", true, "GBP")]
    [InlineData("US", false, null)]
    [InlineData("USDD", false, null)]
    [InlineData("1SD", false, null)]
    [InlineData("€UR", false, null)]
    public void TryNormalizeCurrencyCode_RequiresThreeAsciiLettersOrNull(
        string? input, bool expectedValid, string? expected)
    {
        var valid = MarketplaceBillingStore.TryNormalizeCurrencyCode(input, out var normalized);

        Assert.Equal(expectedValid, valid);
        Assert.Equal(expected, normalized);
    }

    [Fact]
    public async Task ProviderConfigList_RejectsMalformedMarketCodesBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new MarketplaceBillingStore(
            configuration,
            NullLogger<MarketplaceBillingStore>.Instance);

        var invalidCountry = await store.ListProviderConfigsAsync(
            null, "S1", null, null, null, 1, 25, CancellationToken.None);
        Assert.Equal("invalid_country_code", invalidCountry.Error);

        var invalidCurrency = await store.ListProviderConfigsAsync(
            null, null, "US1", null, null, 1, 25, CancellationToken.None);
        Assert.Equal("invalid_currency", invalidCurrency.Error);

        var invalidProviderKey = await store.ListProviderConfigsAsync(
            "stripe/live", null, null, null, null, 1, 25, CancellationToken.None);
        Assert.Equal("invalid_provider_key", invalidProviderKey.Error);

        var normalizedWhitespaceIsGlobal = await store.ListProviderConfigsAsync(
            null, "   ", "  ", null, null, 1, 25, CancellationToken.None);
        Assert.Equal("database_unavailable", normalizedWhitespaceIsGlobal.Error);
    }

    [Fact]
    public async Task ProviderConfigUpsert_RejectsInvalidProviderKeyBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new MarketplaceBillingStore(
            configuration,
            NullLogger<MarketplaceBillingStore>.Instance);

        var (config, error) = await store.UpsertProviderConfigAsync(
            "invalid/provider", null, null, "sandbox", "disabled",
            null, new JsonObject(), CancellationToken.None);

        Assert.Null(config);
        Assert.Equal("invalid_provider_key", error);
    }

    [Theory]
    [InlineData("sandbox", true, "sandbox")]
    [InlineData(" Stripe-Live_2 ", true, "stripe-live_2")]
    [InlineData("A", true, "a")]
    [InlineData(null, false, "")]
    [InlineData("", false, "")]
    [InlineData("   ", false, "")]
    [InlineData("provider key", false, "")]
    [InlineData("provider/key", false, "")]
    [InlineData("provider.key", false, "")]
    [InlineData("مزود", false, "")]
    [InlineData("abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklm", false, "")]
    public void TryNormalizeProviderKey_RequiresBoundedAsciiIdentifier(
        string? input, bool expectedValid, string expected)
    {
        Assert.Equal(
            expectedValid,
            MarketplaceBillingStore.TryNormalizeProviderKey(input, out var normalized));
        Assert.Equal(expected, normalized);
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
