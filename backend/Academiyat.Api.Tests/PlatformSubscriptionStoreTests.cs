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

}
