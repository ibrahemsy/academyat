using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class RefreshTokenCodecTests
{
    [Fact]
    public void Create_returns_a_well_formed_high_entropy_token()
    {
        var first = RefreshTokenCodec.Create();
        var second = RefreshTokenCodec.Create();

        Assert.True(RefreshTokenCodec.IsWellFormed(first));
        Assert.True(RefreshTokenCodec.IsWellFormed(second));
        Assert.NotEqual(first, second);
        Assert.Equal(64, first.Length);
    }

    [Fact]
    public void Hash_is_deterministic_and_does_not_expose_the_raw_token()
    {
        var token = RefreshTokenCodec.Create();

        var firstHash = RefreshTokenCodec.Hash(token);
        var secondHash = RefreshTokenCodec.Hash(token);

        Assert.Equal(firstHash, secondHash);
        Assert.NotEqual(token, firstHash);
        Assert.Equal(64, firstHash.Length);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("short")]
    [InlineData("contains.invalid.characters/")]
    [InlineData("................................................................")]
    public void IsWellFormed_rejects_invalid_values(string? token)
    {
        Assert.False(RefreshTokenCodec.IsWellFormed(token));
    }
}
