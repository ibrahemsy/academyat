namespace Academiyat.Api;

public static class CreatorPayoutAmountPolicy
{
    // Keep monetary minor-unit values exact when serialized to JSON and consumed by Flutter web/JavaScript.
    public const long MaximumSafeInteger = 9_007_199_254_740_991L;

    public static bool IsValid(long amountMinor) =>
        amountMinor is > 0 and <= MaximumSafeInteger;
}
