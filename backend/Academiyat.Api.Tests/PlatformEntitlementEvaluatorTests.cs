using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformEntitlementEvaluatorTests
{
    private static readonly DateTimeOffset Now =
        new(2026, 12, 7, 10, 0, 0, TimeSpan.Zero);

    private static CurrentPlatformSubscriptionRecord Subscription(
        string status = "active",
        DateTimeOffset? periodEnd = null,
        params PlatformEntitlementValue[] entitlements) =>
        new(
            Guid.NewGuid(),
            Guid.NewGuid(),
            "standard",
            status,
            "web",
            "USD",
            1200,
            Now.AddDays(-1),
            periodEnd ?? Now.AddDays(29),
            false,
            entitlements);

    [Fact]
    public void AllowsEnabledEntitlementForActiveSubscription()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(entitlements: [new("course.create", true, 5)]),
            "COURSE.CREATE", 1, Now);

        Assert.True(result.Allowed);
        Assert.Equal("allowed", result.Code);
        Assert.Equal(5, result.ConfiguredQuota);
    }

    [Fact]
    public void AllowsEnabledEntitlementWithoutConfiguredQuota()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(entitlements: [new("course.create", true, null)]),
            "course.create", 100, Now);

        Assert.True(result.Allowed);
        Assert.Null(result.ConfiguredQuota);
    }

    [Fact]
    public void DeniesWhenSubscriptionIsMissing()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            null, "course.create", 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("subscription_required", result.Code);
    }

    [Theory]
    [InlineData("past_due")]
    [InlineData("paused")]
    [InlineData("cancelled")]
    [InlineData("expired")]
    [InlineData("pending")]
    public void DeniesNonActiveSubscriptionStatuses(string status)
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(status, entitlements: [new("course.create", true, null)]),
            "course.create", 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("subscription_not_active", result.Code);
    }

    [Fact]
    public void DeniesSubscriptionWhoseCurrentPeriodHasEnded()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(periodEnd: Now, entitlements: [new("course.create", true, null)]),
            "course.create", 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("subscription_expired", result.Code);
    }

    [Fact]
    public void DeniesEntitlementNotIncludedInPlan()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(entitlements: [new("lesson.download", true, null)]),
            "course.create", 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("entitlement_not_included", result.Code);
    }

    [Fact]
    public void DeniesDisabledEntitlement()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(entitlements: [new("course.create", false, 10)]),
            "course.create", 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("entitlement_disabled", result.Code);
        Assert.Equal(10, result.ConfiguredQuota);
    }

    [Fact]
    public void DeniesRequestLargerThanConfiguredQuota()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(entitlements: [new("course.create", true, 3)]),
            "course.create", 4, Now);

        Assert.False(result.Allowed);
        Assert.Equal("entitlement_quota_exceeded", result.Code);
    }

    [Theory]
    [InlineData("")]
    [InlineData("1invalid")]
    [InlineData("course access")]
    [InlineData("course/access")]
    public void RejectsInvalidEntitlementKeys(string key)
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(), key, 1, Now);

        Assert.False(result.Allowed);
        Assert.Equal("invalid_entitlement_key", result.Code);
    }

    [Fact]
    public void RejectsNonPositiveRequestedUnits()
    {
        var result = PlatformEntitlementEvaluator.Evaluate(
            Subscription(), "course.create", 0, Now);

        Assert.False(result.Allowed);
        Assert.Equal("invalid_requested_units", result.Code);
    }
}
