using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class IdentityStoreReadinessTests
{
    [Fact]
    public async Task Database_readiness_is_false_when_connection_string_is_not_configured()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        Assert.False(store.IsAvailable);
        Assert.False(await store.CanConnectAsync());
    }

    [Fact]
    public async Task Database_readiness_honors_cancellation_even_when_unconfigured()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);
        using var cancellation = new CancellationTokenSource();
        await cancellation.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => store.CanConnectAsync(cancellation.Token));
    }
}
