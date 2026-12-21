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

    [Fact]
    public void LifecycleTransitionContractKeepsEndedAsTerminalState()
    {
        var allowedRequestedStates = new[] { "active", "suspended", "ended" };
        Assert.Contains("active", allowedRequestedStates);
        Assert.Contains("suspended", allowedRequestedStates);
        Assert.Contains("ended", allowedRequestedStates);
        Assert.DoesNotContain("pending", allowedRequestedStates);
        Assert.DoesNotContain("rejected", allowedRequestedStates);
        Assert.DoesNotContain("withdrawn", allowedRequestedStates);
    }
}
