using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class IdentityStoreReadinessTests
{
    [Fact]
    public async Task ReadinessIsFalseWhenDatabaseConnectionIsNotConfigured()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        Assert.False(store.IsAvailable);
        Assert.False(await store.CheckDatabaseReadyAsync());
    }

    [Fact]
    public async Task ReadinessHonorsCancellation()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        using var cancellation = new CancellationTokenSource();
        await cancellation.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => store.CheckDatabaseReadyAsync(cancellation.Token));
    }
}
