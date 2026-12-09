using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MarketplaceCommissionMathTests
{
    [Theory]
    [InlineData(10000, 1000, 1000, 9000)]
    [InlineData(999, 1250, 124, 875)]
    [InlineData(100, 10000, 100, 0)]
    [InlineData(100, 0, 0, 100)]
    [InlineData(0, 1500, 0, 0)]
    public void Splits_gross_amount_using_basis_points(
        long gross, int basisPoints, long expectedPlatform, long expectedCreator)
    {
        var split = MarketplaceCommissionMath.Calculate(gross, basisPoints);

        Assert.Equal(gross, split.GrossAmountMinor);
        Assert.Equal(expectedPlatform, split.PlatformAmountMinor);
        Assert.Equal(expectedCreator, split.CreatorAmountMinor);
        Assert.Equal(gross, split.PlatformAmountMinor + split.CreatorAmountMinor);
    }

    [Fact]
    public void Rejects_negative_gross_amount()
    {
        Assert.Throws<ArgumentOutOfRangeException>(
            () => MarketplaceCommissionMath.Calculate(-1, 1000));
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(10001)]
    public void Rejects_commission_rates_outside_zero_to_one_hundred_percent(int basisPoints)
    {
        Assert.Throws<ArgumentOutOfRangeException>(
            () => MarketplaceCommissionMath.Calculate(1000, basisPoints));
    }

    [Theory]
    [InlineData(100, 80, 0, 50, 40)]
    [InlineData(100, 80, 50, 50, 40)]
    [InlineData(100, 80, 0, 33, 26)]
    [InlineData(100, 0, 0, 100, 0)]
    public void Refund_split_is_cumulative_and_exact_on_full_refund(
        long gross, long creatorShare, long previousRefund, long refund,
        long expectedCreatorRefund)
    {
        var actual = MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
            gross, creatorShare, previousRefund, refund);

        Assert.Equal(expectedCreatorRefund, actual);
    }

    [Fact]
    public void Refund_split_rejects_refunds_beyond_remaining_gross()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            MarketplaceCommissionMath.CalculateCreatorRefundIncrement(100, 80, 90, 11));
    }

    [Fact]
    public void Sequential_partial_refunds_are_non_negative_and_reconcile_exactly()
    {
        for (long gross = 1; gross <= 100; gross++)
        {
            for (long creatorShare = 0; creatorShare <= gross; creatorShare++)
            {
                long refundedGross = 0;
                long refundedCreator = 0;

                while (refundedGross < gross)
                {
                    const long nextRefund = 1;
                    var creatorIncrement = MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
                        gross, creatorShare, refundedGross, nextRefund);

                    Assert.InRange(creatorIncrement, 0, nextRefund);
                    refundedGross += nextRefund;
                    refundedCreator += creatorIncrement;
                }

                Assert.Equal(creatorShare, refundedCreator);
            }
        }
    }

    [Theory]
    [InlineData(101, 67, 17, 23, 61)]
    [InlineData(997, 333, 200, 300, 497)]
    [InlineData(1000, 999, 333, 333, 334)]
    public void Refund_result_is_independent_of_partial_refund_partition(
        long gross, long creatorShare, long first, long second, long third)
    {
        Assert.Equal(gross, first + second + third);

        var firstIncrement = MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
            gross, creatorShare, 0, first);
        var secondIncrement = MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
            gross, creatorShare, first, second);
        var thirdIncrement = MarketplaceCommissionMath.CalculateCreatorRefundIncrement(
            gross, creatorShare, first + second, third);

        Assert.Equal(creatorShare, firstIncrement + secondIncrement + thirdIncrement);
        Assert.All(new[] { firstIncrement, secondIncrement, thirdIncrement },
            increment => Assert.True(increment >= 0));
    }
}
