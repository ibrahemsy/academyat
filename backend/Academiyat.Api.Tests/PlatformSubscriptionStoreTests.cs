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
}
