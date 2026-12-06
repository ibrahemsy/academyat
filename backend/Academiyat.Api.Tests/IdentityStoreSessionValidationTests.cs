using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class IdentityStoreSessionValidationTests
{
    [Fact]
    public async Task Access_token_session_validation_fails_closed_without_a_database()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new IdentityStore(
            configuration, NullLogger<IdentityStore>.Instance);

        var active = await store.IsAccessTokenActiveAsync(Guid.NewGuid(), Guid.NewGuid());

        Assert.False(active);
    }
}
