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
}
