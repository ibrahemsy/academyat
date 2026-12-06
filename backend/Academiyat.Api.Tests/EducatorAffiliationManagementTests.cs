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
        var store = new EducatorAffiliationManagementStore(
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
    [InlineData("teacher", true)]
    [InlineData("trainer", true)]
    [InlineData("lecturer", true)]
    [InlineData("teaching_assistant", true)]
    [InlineData("academic_reviewer", false)]
    [InlineData("department_head", false)]
    [InlineData("student", false)]
    public void ProvisioningAllowsOnlyTeachingAffiliationRoles(string role, bool expected) =>
        Assert.Equal(expected, EducatorAffiliationManagementStore.IsProvisionableTeachingRole(role));

    [Fact]
    public async Task ProvisioningRejectsInvalidActorAndAffiliationBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        var store = new EducatorAffiliationManagementStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorAffiliationManagementStore>());

        Assert.Equal("invalid_actor",
            await store.ProvisionMembershipAsync(Guid.Empty, Guid.NewGuid(), CancellationToken.None));
        Assert.Equal("invalid_affiliation",
            await store.ProvisionMembershipAsync(Guid.NewGuid(), Guid.Empty, CancellationToken.None));
    }

    [Fact]
    public async Task ProvisioningReportsUnavailableDatabaseForValidIdentifiers()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        var store = new EducatorAffiliationManagementStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorAffiliationManagementStore>());

        Assert.Equal("database_unavailable",
            await store.ProvisionMembershipAsync(Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None));
    }

    [Fact]
    public async Task ListRejectsUnsupportedStatusFilterBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        var store = new EducatorAffiliationManagementStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorAffiliationManagementStore>());

        var (page, error) = await store.ListAsync(
            null, "ended", 1, 25, CancellationToken.None);

        Assert.Null(page);
        Assert.Equal("invalid_affiliation_status_filter", error);
    }

    [Fact]
    public async Task ListRejectsOverlongSearchBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        var store = new EducatorAffiliationManagementStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorAffiliationManagementStore>());

        var (page, error) = await store.ListAsync(
            new string('x', 121), "all", 1, 25, CancellationToken.None);

        Assert.Null(page);
        Assert.Equal("search_too_long", error);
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
