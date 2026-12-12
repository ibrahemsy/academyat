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
    [Fact]
    public void Missing_offset_starts_at_first_page()
    {
        Assert.True(EnrollmentListLimitPolicy.TryResolveOffset(null, out var offset));
        Assert.Equal(0, offset);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(500)]
    [InlineData(1000000)]
    public void Accepts_supported_offsets(int requested)
    {
        Assert.True(EnrollmentListLimitPolicy.TryResolveOffset(requested, out var offset));
        Assert.Equal(requested, offset);
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(1000001)]
    public void Rejects_unsupported_offsets(int requested)
    {
        Assert.False(EnrollmentListLimitPolicy.TryResolveOffset(requested, out _));
    }

}
