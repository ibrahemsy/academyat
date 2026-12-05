using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MembershipChangePolicyTests
{
    [Fact]
    public void Last_active_administrator_cannot_be_suspended()
    {
        var error = MembershipChangePolicy.Validate(
            "academy_admin", "active", "academy_admin", "suspended", 1);

        Assert.Equal("last_active_academy_admin", error);
    }

    [Fact]
    public void Last_active_administrator_cannot_be_demoted()
    {
        var error = MembershipChangePolicy.Validate(
            "academy_admin", "active", "instructor", "active", 1);

        Assert.Equal("last_active_academy_admin", error);
    }

    [Fact]
    public void Administrator_can_be_suspended_when_another_active_admin_exists()
    {
        var error = MembershipChangePolicy.Validate(
            "academy_admin", "active", "academy_admin", "suspended", 2);

        Assert.Null(error);
    }

    [Fact]
    public void Non_administrator_membership_can_be_changed_without_admin_guard()
    {
        var error = MembershipChangePolicy.Validate(
            "instructor", "active", "student", "suspended", 1);

        Assert.Null(error);
    }

    [Fact]
    public void Inactive_administrator_does_not_count_as_last_active_admin()
    {
        var error = MembershipChangePolicy.Validate(
            "academy_admin", "suspended", "instructor", "active", 0);

        Assert.Null(error);
    }
}