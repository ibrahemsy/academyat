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

    public static long CalculateCreatorRefundIncrement(
        long grossAmountMinor, long creatorAmountMinor,
        long previouslyRefundedGrossMinor, long refundAmountMinor)
    {
        if (grossAmountMinor <= 0)
            throw new ArgumentOutOfRangeException(nameof(grossAmountMinor));
        if (creatorAmountMinor < 0 || creatorAmountMinor > grossAmountMinor)
            throw new ArgumentOutOfRangeException(nameof(creatorAmountMinor));
        if (previouslyRefundedGrossMinor < 0 || previouslyRefundedGrossMinor > grossAmountMinor)
            throw new ArgumentOutOfRangeException(nameof(previouslyRefundedGrossMinor));
        if (refundAmountMinor <= 0 || refundAmountMinor > grossAmountMinor - previouslyRefundedGrossMinor)
            throw new ArgumentOutOfRangeException(nameof(refundAmountMinor));

        var newCumulativeRefund = previouslyRefundedGrossMinor + refundAmountMinor;
        var targetCumulativeCreatorRefund = newCumulativeRefund == grossAmountMinor
            ? creatorAmountMinor
            : (long)Math.Floor((decimal)newCumulativeRefund * creatorAmountMinor / grossAmountMinor);
        var previousCreatorRefund = previouslyRefundedGrossMinor == 0
            ? 0
            : previouslyRefundedGrossMinor == grossAmountMinor
                ? creatorAmountMinor
                : (long)Math.Floor((decimal)previouslyRefundedGrossMinor * creatorAmountMinor / grossAmountMinor);
        return targetCumulativeCreatorRefund - previousCreatorRefund;
    }
}
