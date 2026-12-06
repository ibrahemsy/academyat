using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorWorkspaceStoreAvailabilityTests
{
    [Fact]
    public async Task StoreReportsUnavailableWhenNoDatabaseConnectionIsConfigured()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorWorkspaceStore(
            configuration,
            NullLogger<CreatorWorkspaceStore>.Instance);

        Assert.False(store.IsAvailable);
        Assert.Empty(await store.ListVerifiedYouTubeChannelIdsAsync(
            Guid.NewGuid(), CancellationToken.None));
    }
}
