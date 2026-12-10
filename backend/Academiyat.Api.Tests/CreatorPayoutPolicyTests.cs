using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorPayoutPolicyTests
{
    [Theory]
    [InlineData("requested", "under_review")]
    [InlineData("requested", "approved")]
    [InlineData("requested", "rejected")]
    [InlineData("under_review", "approved")]
    [InlineData("under_review", "rejected")]
    [InlineData("approved", "processing")]
    [InlineData("approved", "failed")]
    [InlineData("approved", "cancelled")]
    [InlineData("processing", "paid")]
    [InlineData("processing", "failed")]
    public void Allows_documented_payout_transitions(string current, string next)
    {
        Assert.True(CreatorPayoutPolicy.CanTransition(current, next));
    }

    [Theory]
    [InlineData("paid", "processing")]
    [InlineData("rejected", "approved")]
    [InlineData("failed", "processing")]
    [InlineData("cancelled", "approved")]
    [InlineData("requested", "paid")]
    [InlineData("processing", "approved")]
    public void Rejects_terminal_and_out_of_order_transitions(string current, string next)
    {
        Assert.False(CreatorPayoutPolicy.CanTransition(current, next));
    }
}
