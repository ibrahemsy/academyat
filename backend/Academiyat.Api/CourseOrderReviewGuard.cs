namespace Academiyat.Api;

public static class CourseOrderReviewGuard
{
    public static bool IsSingleMatchingCourse(int itemCount, string? snapshotCourseId, string? itemCourseId) =>
        itemCount == 1
        && !string.IsNullOrWhiteSpace(snapshotCourseId)
        && string.Equals(snapshotCourseId, itemCourseId, StringComparison.Ordinal);
}
