using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EnrollmentListLimitPolicyTests
{
    [Fact]
    public void Missing_limit_uses_safe_default()
    {
        Assert.True(EnrollmentListLimitPolicy.TryResolve(null, out var limit));
        Assert.Equal(50, limit);
    }

    [Theory]
    [InlineData(1)]
    [InlineData(50)]
    [InlineData(100)]
    public void Accepts_limits_inside_supported_range(int requested)
    {
        Assert.True(EnrollmentListLimitPolicy.TryResolve(requested, out var limit));
        Assert.Equal(requested, limit);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(101)]
    [InlineData(1000)]
    public void Rejects_limits_outside_supported_range(int requested)
    {
        Assert.False(EnrollmentListLimitPolicy.TryResolve(requested, out _));
    }
}
