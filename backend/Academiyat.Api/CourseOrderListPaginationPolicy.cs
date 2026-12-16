namespace Academiyat.Api;

public static class CourseOrderListPaginationPolicy
{
    public const int DefaultLimit = 50;
    public const int MaximumLimit = 100;
    public const int MaximumOffset = 1_000_000;

    public static bool TryResolvePage(
        int? requestedLimit, int? requestedOffset, out int limit, out int offset)
    {
        limit = requestedLimit ?? DefaultLimit;
        offset = requestedOffset ?? 0;
        return limit is >= 1 and <= MaximumLimit
            && offset is >= 0 and <= MaximumOffset;
    }
}
