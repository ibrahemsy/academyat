using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MediaAccessTokenTests
{
    private static AuthTokenService CreateService() =>
        new(new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Auth:SigningKey"] = Convert.ToBase64String(
                    System.Security.Cryptography.RandomNumberGenerator.GetBytes(48)),
                ["Auth:Issuer"] = "academiyat-tests",
                ["Auth:Audience"] = "academiyat-tests"
            })
            .Build());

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
    public void Expired_media_token_is_rejected()
    {
        var service = CreateService();
        var assetId = Guid.NewGuid();
        var token = service.CreateMediaAccessToken(assetId, Guid.NewGuid(), TimeSpan.FromSeconds(-1));

        Assert.False(service.TryValidateMediaAccessToken(token, assetId, out _));
    }
}
