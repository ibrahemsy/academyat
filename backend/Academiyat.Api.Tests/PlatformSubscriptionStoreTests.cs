using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformSubscriptionStoreTests
{
    [Fact]
    public async Task MissingDatabaseConfigurationFailsClosed()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        Assert.False(store.IsAvailable);
        var (subscription, error) = await store.GetCurrentForUserAsync(
            Guid.NewGuid(), CancellationToken.None);

        Assert.Null(subscription);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task EmptyUserIdentifierIsRejectedBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (subscription, error) = await store.GetCurrentForUserAsync(
            Guid.Empty, CancellationToken.None);

        Assert.Null(subscription);
        Assert.Equal("invalid_user_id", error);
    }
    [Theory]
    [InlineData(0, 20)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    [InlineData(1000001, 20)]
    public async Task SubscriptionHistoryRejectsInvalidPagination(
        int page, int pageSize)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (items, error) = await store.GetHistoryForUserAsync(
            Guid.NewGuid(), page, pageSize, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_pagination", error);
    }

    [Fact]
    public async Task SubscriptionHistoryRejectsEmptyUserBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (items, error) = await store.GetHistoryForUserAsync(
            Guid.Empty, 1, 20, CancellationToken.None);

        Assert.Empty(items);
        Assert.Equal("invalid_user_id", error);
    }


    [Fact]
    public async Task EntitlementConsumptionRejectsInvalidInputsBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (invalidKeyAllowed, invalidKeyError) = await store.ConsumeEntitlementQuotaAsync(
            Guid.NewGuid(), "course access", 1, CancellationToken.None);
        Assert.False(invalidKeyAllowed);
        Assert.Equal("invalid_entitlement_key", invalidKeyError);

        var (invalidUnitsAllowed, invalidUnitsError) = await store.ConsumeEntitlementQuotaAsync(
            Guid.NewGuid(), "course.create", 0, CancellationToken.None);
        Assert.False(invalidUnitsAllowed);
        Assert.Equal("invalid_requested_units", invalidUnitsError);

        var (invalidUserAllowed, invalidUserError) = await store.ConsumeEntitlementQuotaAsync(
            Guid.Empty, "course.create", 1, CancellationToken.None);
        Assert.False(invalidUserAllowed);
        Assert.Equal("invalid_user_id", invalidUserError);
    }

    [Fact]
    public async Task EntitlementConsumptionFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (allowed, error) = await store.ConsumeEntitlementQuotaAsync(
            Guid.NewGuid(), "course.create", 1, CancellationToken.None);

        Assert.False(allowed);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CancellationUpdateRejectsEmptyUserBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (updated, error) = await store.SetCancelAtPeriodEndAsync(
            Guid.Empty, true, CancellationToken.None);

        Assert.False(updated);
        Assert.Equal("invalid_user_id", error);
    }

    [Fact]
    public async Task CancellationUpdateFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var (updated, error) = await store.SetCancelAtPeriodEndAsync(
            Guid.NewGuid(), true, CancellationToken.None);

        Assert.False(updated);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task VerifiedSubscriptionCaptureRejectsInvalidProviderEventBeforeDatabaseAccess()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var missingEvent = await store.ActivateFromVerifiedCheckoutAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "idem-sub-1", "", "payment.captured",
            "provider-tx-1", 1200, "USD", new string('a', 64), CancellationToken.None);
        Assert.Equal("invalid_provider_event", missingEvent.Error);

        var invalidHash = await store.ActivateFromVerifiedCheckoutAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "idem-sub-1", "event-1", "payment.captured",
            "provider-tx-1", 1200, "USD", "not-a-hash", CancellationToken.None);
        Assert.Equal("invalid_payload_hash", invalidHash.Error);
    }

    [Fact]
    public async Task VerifiedSubscriptionCaptureFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var result = await store.ActivateFromVerifiedCheckoutAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "idem-sub-1", "event-1", "payment.captured",
            "provider-tx-1", 1200, "USD", new string('a', 64), CancellationToken.None);

        Assert.Null(result.SubscriptionId);
        Assert.False(result.AlreadyProcessed);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(501)]
    public async Task ExpirySweepRejectsInvalidBatchSizeBeforeDatabaseAccess(int batchSize)
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var result = await store.ExpireDueAsync(batchSize, CancellationToken.None);

        Assert.Equal(0, result.ExpiredSubscriptions);
        Assert.Equal(0, result.ExpiredCheckoutIntents);
        Assert.Equal("invalid_batch_size", result.Error);
    }

    [Fact]
    public async Task ExpirySweepFailsClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new PlatformSubscriptionStore(configuration);

        var result = await store.ExpireDueAsync(100, CancellationToken.None);

        Assert.Equal(0, result.ExpiredSubscriptions);
        Assert.Equal(0, result.ExpiredCheckoutIntents);
        Assert.Equal("database_unavailable", result.Error);
    }
}
