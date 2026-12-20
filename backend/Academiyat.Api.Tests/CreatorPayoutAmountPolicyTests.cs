using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorPayoutAmountPolicyTests
{
    [Theory]
    [InlineData(1)]
    [InlineData(100)]
    [InlineData(9_007_199_254_740_991L)]
    public void Accepts_positive_amounts_within_safe_integer_range(long amountMinor)
    {
        Assert.True(CreatorPayoutAmountPolicy.IsValid(amountMinor));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(9_007_199_254_740_992L)]
    [InlineData(long.MaxValue)]
    public void Rejects_non_positive_or_unsafe_amounts(long amountMinor)
    {
        Assert.False(CreatorPayoutAmountPolicy.IsValid(amountMinor));
    }
}
