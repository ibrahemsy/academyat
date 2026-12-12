namespace Academiyat.Api;

public static class EnrollmentListLimitPolicy
{
    public const int DefaultLimit = 50;
    public const int MaximumLimit = 100;

    public static bool TryResolve(int? requestedLimit, out int resolvedLimit)
    {
        resolvedLimit = requestedLimit ?? DefaultLimit;
        return resolvedLimit is >= 1 and <= MaximumLimit;
    }
}
