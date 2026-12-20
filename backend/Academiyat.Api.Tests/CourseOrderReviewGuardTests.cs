using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CourseOrderReviewGuardTests
{
    [Fact]
    public void Allows_only_one_item_matching_the_server_order_snapshot()
    {
        Assert.True(CourseOrderReviewGuard.IsSingleMatchingCourse(1, "python", "python"));
    }

    [Theory]
    [InlineData(0, "python", null)]
    [InlineData(2, "python", "python")]
    [InlineData(1, "python", "networking")]
    [InlineData(1, null, "python")]
    [InlineData(1, "", "")]
    [InlineData(1, "python", null)]
    public void Rejects_empty_multiple_or_mismatched_order_items(
        int itemCount, string? snapshotCourseId, string? itemCourseId)
    {
        Assert.False(CourseOrderReviewGuard.IsSingleMatchingCourse(
            itemCount, snapshotCourseId, itemCourseId));
    }
}
