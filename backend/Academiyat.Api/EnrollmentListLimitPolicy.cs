namespace Academiyat.Api;

public static class EnrollmentListLimitPolicy
{
    public const int DefaultLimit = 50;
    public const int MaximumLimit = 100;
    public const int MaximumOffset = 1_000_000;

    public static bool TryResolve(int? requestedLimit, out int resolvedLimit)
    {
        resolvedLimit = requestedLimit ?? DefaultLimit;
        return resolvedLimit is >= 1 and <= MaximumLimit;
    }

    public static bool TryResolveOffset(int? requestedOffset, out int resolvedOffset)
    {
        resolvedOffset = requestedOffset ?? 0;
        return resolvedOffset is >= 0 and <= MaximumOffset;
    }
}
