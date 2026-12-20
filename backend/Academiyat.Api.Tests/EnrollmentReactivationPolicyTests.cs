using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EnrollmentReactivationPolicyTests
{
    [Theory]
    [InlineData("active")]
    [InlineData("completed")]
    public void Allows_idempotent_reuse_of_active_or_completed_enrollment(string status)
    {
        Assert.True(EnrollmentReactivationPolicy.CanReuse(status));
    }

    [Theory]
    [InlineData("pending")]
    [InlineData("cancelled")]
    [InlineData("expired")]
    [InlineData("suspended")]
    [InlineData(null)]
    [InlineData("")]
    public void Rejects_reuse_of_non_active_enrollment_states(string? status)
    {
        Assert.False(EnrollmentReactivationPolicy.CanReuse(status));
    }
}
