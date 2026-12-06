using Academiyat.Api;

namespace Academiyat.Api.Tests;

public sealed class AcademyMemberDirectoryTests
{
    [Theory]
    [InlineData(0, 25)]
    [InlineData(1, 0)]
    [InlineData(1, 101)]
    [InlineData(1_000_001, 25)]
    public void ValidateMembershipDirectoryQuery_RejectsInvalidPagination(int page, int pageSize)
    {
        Assert.Equal(
            "invalid_pagination",
            IdentityStore.ValidateMembershipDirectoryQuery(null, null, null, page, pageSize));
    }

    [Theory]
    [InlineData("pending")]
    [InlineData("active")]
    [InlineData("suspended")]
    [InlineData("revoked")]
    public void ValidateMembershipDirectoryQuery_AcceptsSupportedStatuses(string status)
    {
        Assert.Null(
            IdentityStore.ValidateMembershipDirectoryQuery(null, null, status, 1, 25));
    }

    [Theory]
    [InlineData("deleted")]
    [InlineData("archived")]
    public void ValidateMembershipDirectoryQuery_RejectsUnknownStatuses(string status)
    {
        Assert.Equal(
            "invalid_status",
            IdentityStore.ValidateMembershipDirectoryQuery(null, null, status, 1, 25));
    }

    [Fact]
    public void ValidateMembershipDirectoryQuery_RejectsOversizedSearchAndFilters()
    {
        Assert.Equal(
            "invalid_filter",
            IdentityStore.ValidateMembershipDirectoryQuery(new string('a', 201), null, null, 1, 25));
        Assert.Equal(
            "invalid_filter",
            IdentityStore.ValidateMembershipDirectoryQuery(null, new string('r', 65), null, 1, 25));
        Assert.Equal(
            "invalid_filter",
            IdentityStore.ValidateMembershipDirectoryQuery(null, null, new string('s', 33), 1, 25));
    }

    [Fact]
    public void ValidateMembershipDirectoryQuery_AcceptsEmptyFiltersAndMaximumPageSize()
    {
        Assert.Null(
            IdentityStore.ValidateMembershipDirectoryQuery("  ", null, null, 1, 100));
    }
}
