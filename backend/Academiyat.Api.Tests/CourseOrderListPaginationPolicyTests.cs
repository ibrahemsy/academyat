using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseOrderListPaginationPolicyTests
{
    [Fact]
    public void Defaults_to_a_bounded_first_page()
    {
        Assert.True(CourseOrderListPaginationPolicy.TryResolvePage(null, null, out var limit, out var offset));
        Assert.Equal(50, limit);
        Assert.Equal(0, offset);
    }

    [Fact]
    public void Accepts_maximum_page_and_offset()
    {
        Assert.True(CourseOrderListPaginationPolicy.TryResolvePage(100, 1_000_000, out var limit, out var offset));
        Assert.Equal(100, limit);
        Assert.Equal(1_000_000, offset);
    }

    [Theory]
    [InlineData(0, 0)]
    [InlineData(101, 0)]
    [InlineData(50, -1)]
    [InlineData(50, 1_000_001)]
    public void Rejects_out_of_range_page_arguments(int limit, int offset)
    {
        Assert.False(CourseOrderListPaginationPolicy.TryResolvePage(limit, offset, out _, out _));
    }
}
