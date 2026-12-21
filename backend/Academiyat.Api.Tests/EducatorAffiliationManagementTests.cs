using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EducatorAffiliationManagementTests
{
    [Fact]
    public async Task LifecycleRejectsInvalidActorAndAffiliationBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorAffiliationManagementStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorAffiliationManagementStore>());

        Assert.Equal("invalid_actor",
            await store.ChangeStatusAsync(Guid.Empty, Guid.NewGuid(), "suspended", CancellationToken.None));
        Assert.Equal("invalid_affiliation",
            await store.ChangeStatusAsync(Guid.NewGuid(), Guid.Empty, "suspended", CancellationToken.None));
        Assert.Equal("invalid_affiliation_status",
            await store.ChangeStatusAsync(Guid.NewGuid(), Guid.NewGuid(), "deleted", CancellationToken.None));
    }

    [Theory]
    [InlineData("active", "suspended", true)]
    [InlineData("active", "ended", true)]
    [InlineData("suspended", "active", true)]
    [InlineData("suspended", "ended", true)]
    [InlineData("pending", "active", false)]
    [InlineData("rejected", "active", false)]
    [InlineData("ended", "active", false)]
    [InlineData("ended", "suspended", false)]
    [InlineData("active", "active", false)]
    [InlineData("suspended", "suspended", false)]
    public void LifecycleAllowsOnlyExplicitStateTransitions(
        string currentStatus, string requestedStatus, bool expected)
    {
        Assert.Equal(expected,
            EducatorAffiliationManagementStore.CanTransition(currentStatus, requestedStatus));
    }
}
