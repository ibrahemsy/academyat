using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AcademyInvitationTokenTests
{
    [Fact]
    public void Create_returns_unique_url_safe_token_and_stores_only_digest()
    {
        var first = AcademyInvitationToken.Create();
        var second = AcademyInvitationToken.Create();

        Assert.NotEqual(first, second);
        Assert.True(AcademyInvitationToken.IsWellFormed(first));
        Assert.Equal(64, AcademyInvitationToken.Hash(first).Length);
        Assert.NotEqual(first, AcademyInvitationToken.Hash(first));
    }

    [Theory]
    [InlineData("")]
    [InlineData("short")]
    [InlineData("...........................................")]
    [InlineData("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")]
    public void Hash_rejects_malformed_tokens(string token)
    {
        Assert.False(AcademyInvitationToken.IsWellFormed(token));
        Assert.Throws<ArgumentException>(() => AcademyInvitationToken.Hash(token));
    }

    [Theory]
    [InlineData(4, false)]
    [InlineData(5, true)]
    [InlineData(60, true)]
    [InlineData(43200, true)]
    [InlineData(43201, false)]
    public void Lifetime_is_bounded(int minutes, bool expected)
    {
        Assert.Equal(expected, AcademyInvitationToken.IsLifetimeAllowed(TimeSpan.FromMinutes(minutes)));
    }

    [Fact]
    public void Only_pending_unexpired_invitation_is_usable()
    {
        var now = DateTimeOffset.UtcNow;
        Assert.True(AcademyInvitationToken.IsUsable("pending", now.AddMinutes(1), now));
        Assert.False(AcademyInvitationToken.IsUsable("pending", now, now));
        Assert.False(AcademyInvitationToken.IsUsable("accepted", now.AddMinutes(1), now));
        Assert.False(AcademyInvitationToken.IsUsable("revoked", now.AddMinutes(1), now));
    }
}
