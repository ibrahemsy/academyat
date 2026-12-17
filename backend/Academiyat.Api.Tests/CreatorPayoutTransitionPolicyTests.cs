using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorPayoutTransitionPolicyTests
{
    [Theory]
    [InlineData("requested", "under_review")]
    [InlineData("requested", "rejected")]
    [InlineData("under_review", "approved")]
    [InlineData("under_review", "rejected")]
    [InlineData("approved", "processing")]
    [InlineData("approved", "rejected")]
    [InlineData("processing", "paid")]
    [InlineData("processing", "failed")]
    public void Allows_only_documented_forward_transitions(string current, string next)
    {
        Assert.True(CreatorPayoutTransitionPolicy.CanTransition(current, next));
    }

    [Theory]
    [InlineData("requested", "paid")]
    [InlineData("requested", "approved")]
    [InlineData("under_review", "processing")]
    [InlineData("approved", "paid")]
    [InlineData("processing", "rejected")]
    [InlineData("paid", "failed")]
    [InlineData("failed", "processing")]
    [InlineData("rejected", "under_review")]
    [InlineData("cancelled", "under_review")]
    [InlineData("requested", "requested")]
    [InlineData("unknown", "approved")]
    public void Rejects_terminal_skipped_or_unknown_transitions(string current, string next)
    {
        Assert.False(CreatorPayoutTransitionPolicy.CanTransition(current, next));
    }

    [Fact]
    public void Rejects_null_or_empty_status_values()
    {
        Assert.False(CreatorPayoutTransitionPolicy.CanTransition(null, "approved"));
        Assert.False(CreatorPayoutTransitionPolicy.CanTransition("requested", null));
        Assert.False(CreatorPayoutTransitionPolicy.CanTransition(string.Empty, "approved"));
    }
}
