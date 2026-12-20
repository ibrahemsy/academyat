using Academiyat.Api;
using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MediaAccessTokenTests
{
    private static AuthTokenService CreateService(byte[]? signingKey = null) =>
        new(new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Auth:SigningKey"] = Convert.ToBase64String(signingKey ??
                    System.Security.Cryptography.RandomNumberGenerator.GetBytes(48)),
                ["Auth:Issuer"] = "academiyat-tests",
                ["Auth:Audience"] = "academiyat-tests"
            })
            .Build());

    private static string CreateExpiredToken(byte[] signingKey, Guid assetId, Guid userId)
    {
        // AuthTokenService uses the configured signing-key text as UTF-8 bytes.
        var configuredKey = Encoding.UTF8.GetBytes(Convert.ToBase64String(signingKey));
        var payload = Encoding.UTF8.GetBytes(
            $"{assetId:N}|{userId:N}|{DateTimeOffset.UtcNow.ToUnixTimeSeconds() - 1}");
        var signature = HMACSHA256.HashData(configuredKey, payload);
        return $"{WebEncoders.Base64UrlEncode(payload)}.{WebEncoders.Base64UrlEncode(signature)}";
    }

    [Theory]
    [InlineData("video/mp4", false)]
    [InlineData("VIDEO/webm", false)]
    [InlineData("application/pdf", true)]
    [InlineData("image/png", true)]
    public void Query_string_media_tokens_are_allowed_only_for_non_video_content(
        string contentType, bool expected)
    {
        Assert.Equal(expected, AuthTokenService.AllowsQueryStringMediaToken(contentType));
    }

    [Fact]
    public void Media_token_is_bound_to_asset_and_user_and_expires()
    {
        var service = CreateService();
        var assetId = Guid.NewGuid();
        var userId = Guid.NewGuid();
        var token = service.CreateMediaAccessToken(assetId, userId, TimeSpan.FromMinutes(5));

        Assert.True(service.TryValidateMediaAccessToken(token, assetId, out var actualUser));
        Assert.Equal(userId, actualUser);
        Assert.False(service.TryValidateMediaAccessToken(token, Guid.NewGuid(), out _));
        Assert.False(service.TryValidateMediaAccessToken(token + "tampered", assetId, out _));
    }

    [Fact]
    public void Media_token_is_rejected_when_signed_by_another_key()
    {
        var issuer = CreateService();
        var verifier = CreateService();
        var assetId = Guid.NewGuid();
        var token = issuer.CreateMediaAccessToken(assetId, Guid.NewGuid(), TimeSpan.FromMinutes(5));

        Assert.False(verifier.TryValidateMediaAccessToken(token, assetId, out _));
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-a-token")]
    [InlineData("a.b.c")]
    [InlineData(".a.b")]
    [InlineData("a..b")]
    [InlineData("a.b.")]
    [InlineData("!.!")]
    [InlineData("YQ.YQ")]
    public void Malformed_media_tokens_are_rejected(string token)
    {
        var service = CreateService();

        Assert.False(service.TryValidateMediaAccessToken(token, Guid.NewGuid(), out _));
    }

    [Fact]
    public void Valid_media_token_with_extra_separator_is_rejected()
    {
        var service = CreateService();
        var assetId = Guid.NewGuid();
        var token = service.CreateMediaAccessToken(assetId, Guid.NewGuid(), TimeSpan.FromMinutes(5));

        Assert.False(service.TryValidateMediaAccessToken(token + ".", assetId, out _));
        Assert.False(service.TryValidateMediaAccessToken(token.Replace(".", ".."), assetId, out _));
    }

    [Fact]
    public void Oversized_media_token_is_rejected_before_decoding()
    {
        var service = CreateService();

        Assert.False(service.TryValidateMediaAccessToken(new string('a', 513), Guid.NewGuid(), out _));
    }

    [Fact]
    public void Expired_media_token_is_rejected_without_wall_clock_delays()
    {
        var signingKey = System.Security.Cryptography.RandomNumberGenerator.GetBytes(48);
        var service = CreateService(signingKey);
        var assetId = Guid.NewGuid();
        var token = CreateExpiredToken(signingKey, assetId, Guid.NewGuid());

        Assert.False(service.TryValidateMediaAccessToken(token, assetId, out _));
    }
}
