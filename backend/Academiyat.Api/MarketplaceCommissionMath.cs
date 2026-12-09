namespace Academiyat.Api;

public readonly record struct CommissionSplit(long GrossAmountMinor, long PlatformAmountMinor, long CreatorAmountMinor);

public static class MarketplaceCommissionMath
{
    public static CommissionSplit Calculate(long grossAmountMinor, int commissionBasisPoints)
    {
        if (grossAmountMinor < 0)
            throw new ArgumentOutOfRangeException(nameof(grossAmountMinor));
        if (commissionBasisPoints is < 0 or > 10_000)
            throw new ArgumentOutOfRangeException(nameof(commissionBasisPoints));

        var platformAmount = (long)(((decimal)grossAmountMinor * commissionBasisPoints) / 10_000m);
        return new CommissionSplit(
            grossAmountMinor,
            platformAmount,
            grossAmountMinor - platformAmount);
    }
}
