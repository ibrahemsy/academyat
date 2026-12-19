using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class JwtRoleValidationPolicyTests
{
    [Fact]
    public void Accepts_token_when_global_role_is_unchanged()
    {
        Assert.True(JwtRoleValidationPolicy.MatchesCurrentRole("academy_admin", "academy_admin"));
    }

    [Fact]
    public void Rejects_token_when_global_role_has_changed()
    {
        Assert.False(JwtRoleValidationPolicy.MatchesCurrentRole("super_admin", "student"));
    }

    [Fact]
    public void Rejects_token_when_account_is_missing_or_inactive()
    {
        Assert.False(JwtRoleValidationPolicy.MatchesCurrentRole("student", null));
    }

    [Fact]
    public void Rejects_missing_token_role()
    {
        Assert.False(JwtRoleValidationPolicy.MatchesCurrentRole(null, "student"));
        Assert.False(JwtRoleValidationPolicy.MatchesCurrentRole("", "student"));
    }

    [Fact]
    public void Role_comparison_is_case_sensitive()
    {
        Assert.False(JwtRoleValidationPolicy.MatchesCurrentRole("Super_Admin", "super_admin"));
    }
}
