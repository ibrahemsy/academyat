using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformSubscriptionAdminStoreTests
{
    [Theory]
    [InlineData("course.create", "course.create")]
    [InlineData("  AI.ACCESS  ", "ai.access")]
    [InlineData("lesson-limit_2", "lesson-limit_2")]
    public void EntitlementKeysAreNormalized(string input, string expected)
    {
        Assert.True(
            PlatformSubscriptionAdminStore.TryNormalizeEntitlementKey(input, out var actual));
        Assert.Equal(expected, actual);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(" ")]
    [InlineData("1course")]
    [InlineData("_private")]
    [InlineData("course access")]
    [InlineData("course/access")]
    [InlineData("a")]
    [InlineData("this-key-is-far-too-long-and-should-not-be-accepted-because-it-exceeds-the-maximum-allowed-key-length-of-ninety-six-characters")]
    public void InvalidEntitlementKeysAreRejected(string? input)
    {
        Assert.False(
            PlatformSubscriptionAdminStore.TryNormalizeEntitlementKey(input, out var actual));
        Assert.Null(actual);
    }

    [Fact]
    public async Task EntitlementUpsertRejectsEmptyPlanIdentifierBeforeDatabaseAccess()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (item, error) = await store.UpsertAsync(
            Guid.Empty, "course.create", true, null, null, CancellationToken.None);

        Assert.Null(item);
        Assert.Equal("invalid_plan_id", error);
    }

    [Fact]
    public async Task EntitlementUpsertRejectsNegativeQuotaBeforeDatabaseAccess()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (item, error) = await store.UpsertAsync(
            Guid.NewGuid(), "course.create", true, -1, null, CancellationToken.None);

        Assert.Null(item);
        Assert.Equal("invalid_entitlement_quota", error);
    }

    [Fact]
    public async Task EntitlementListingRejectsEmptyPlanIdentifierBeforeDatabaseAccess()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListForPlanAsync(Guid.Empty, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_plan_id", error);
    }

    [Fact]
    public async Task MissingDatabaseConfigurationFailsClosed()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        Assert.False(store.IsAvailable);
        var (items, error) = await store.ListForPlanAsync(Guid.NewGuid(), CancellationToken.None);
        Assert.Empty(items);
        Assert.Equal("database_unavailable", error);

        var (item, writeError) = await store.UpsertAsync(
            Guid.NewGuid(), "course.create", true, null, null, CancellationToken.None);
        Assert.Null(item);
        Assert.Equal("database_unavailable", writeError);
    }
    [Theory]
    [InlineData(0, 25)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    public async Task AdminSubscriptionListingRejectsInvalidPagination(
        int page, int pageSize)
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListSubscriptionsAsync(
            null, null, page, pageSize, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_pagination", error);
    }

    [Theory]
    [InlineData("deleted")]
    [InlineData("processing")]
    [InlineData("")]
    public async Task AdminSubscriptionListingRejectsUnknownStatus(string status)
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListSubscriptionsAsync(
            status, null, 1, 25, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_subscription_status", error);
    }

    [Theory]
    [InlineData("stripe")]
    [InlineData("paypal")]
    [InlineData("")]
    public async Task AdminSubscriptionListingRejectsUnknownProvider(string provider)
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListSubscriptionsAsync(
            null, provider, 1, 25, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_subscription_provider", error);
    }


    [Theory]
    [InlineData(0, 25)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    public async Task EntitlementUsageListingRejectsInvalidPagination(
        int page, int pageSize)
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListEntitlementUsageAsync(
            page, pageSize, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_pagination", error);
    }

    [Fact]
    public async Task EntitlementUsageListingFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new Microsoft.Extensions.Configuration.ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionAdminStore(configuration);

        var (items, error) = await store.ListEntitlementUsageAsync(
            1, 25, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("database_unavailable", error);
    }
}
