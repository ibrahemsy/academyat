using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AuthTokenServiceTests
{
    private static AuthTokenService CreateService(string signingKey = "test-signing-key-with-at-least-32-bytes")
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Auth:SigningKey"] = signingKey
            })
            .Build();
        return new AuthTokenService(configuration);
    }

    [Fact]
    public void Media_token_round_trip_returns_bound_user()
    {
        var service = CreateService();
        var assetId = Guid.NewGuid();
        var userId = Guid.NewGuid();

        var token = service.CreateMediaAccessToken(assetId, userId);

        Assert.True(service.TryValidateMediaAccessToken(token, assetId, out var actualUser));
        Assert.Equal(userId, actualUser);
    }

    [Fact]
    public void Media_token_is_bound_to_expected_asset()
    {
        var service = CreateService();
        var token = service.CreateMediaAccessToken(Guid.NewGuid(), Guid.NewGuid());

        Assert.False(service.TryValidateMediaAccessToken(token, Guid.NewGuid(), out var userId));
        Assert.Equal(Guid.Empty, userId);
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-a-token")]
    [InlineData(".signature")]
    [InlineData("payload.")]
    [InlineData("a.b.c")]
    public void Malformed_media_tokens_are_rejected(string token)
    {
        var service = CreateService();

        Assert.False(service.TryValidateMediaAccessToken(token, Guid.NewGuid(), out var userId));
        Assert.Equal(Guid.Empty, userId);
    }

    [Fact]
    public void Modified_media_token_is_rejected()
    {
        var service = CreateService();
        var token = service.CreateMediaAccessToken(Guid.NewGuid(), Guid.NewGuid());
        var altered = (token[0] == 'A' ? "B" : "A") + token[1..];

        Assert.False(service.TryValidateMediaAccessToken(altered, Guid.NewGuid(), out _));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(86401)]
    public void Media_token_creation_rejects_invalid_lifetime(int seconds)
    {
        var service = CreateService();

        Assert.Throws<ArgumentOutOfRangeException>(() =>
            service.CreateMediaAccessToken(Guid.NewGuid(), Guid.NewGuid(), TimeSpan.FromSeconds(seconds)));
    }

    [Fact]
    public void Media_token_creation_rejects_empty_identity()
    {
        var service = CreateService();

        Assert.Throws<ArgumentException>(() =>
            service.CreateMediaAccessToken(Guid.Empty, Guid.NewGuid()));
        Assert.Throws<ArgumentException>(() =>
            service.CreateMediaAccessToken(Guid.NewGuid(), Guid.Empty));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("short-key")]
    public void Token_service_rejects_missing_or_weak_signing_key(string? signingKey)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Auth:SigningKey"] = signingKey })
            .Build();

        Assert.Throws<InvalidOperationException>(() => new AuthTokenService(configuration));
    }

    [Theory]
    [InlineData("video/mp4", false)]
    [InlineData("video/webm", false)]
    [InlineData("application/pdf", true)]
    [InlineData("image/png", true)]
    public void Query_string_media_token_policy_blocks_video(string contentType, bool expected)
    {
        Assert.Equal(expected, AuthTokenService.AllowsQueryStringMediaToken(contentType));
    }
}


public sealed class AuthRefreshTokenTests
{
    [Fact]
    public void Create_returns_unique_opaque_token_and_sha256_digest()
    {
        var first = AuthRefreshToken.Create();
        var second = AuthRefreshToken.Create();

        Assert.NotEqual(first.RawToken, second.RawToken);
        Assert.Equal(86, first.RawToken.Length);
        Assert.Equal(64, first.Sha256Hash.Length);
        Assert.DoesNotContain(first.RawToken, first.Sha256Hash);
        Assert.True(AuthRefreshToken.Matches(first.RawToken, first.Sha256Hash));
    }

    [Fact]
    public void Hash_is_deterministic_and_matches_are_constant_format_safe()
    {
        const string raw = "opaque-refresh-token-value";
        var hash = AuthRefreshToken.Hash(raw);

        Assert.Equal(hash, AuthRefreshToken.Hash(raw));
        Assert.True(AuthRefreshToken.Matches(raw, hash));
        Assert.False(AuthRefreshToken.Matches(raw + "x", hash));
        Assert.False(AuthRefreshToken.Matches(raw, "not-a-sha256-digest"));
    }

    [Theory]
    [InlineData("")]
    [InlineData(null)]
    public void Hash_rejects_empty_credentials(string? raw)
    {
        Assert.Throws<ArgumentException>(() => AuthRefreshToken.Hash(raw!));
    }
}
