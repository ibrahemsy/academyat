using System.IdentityModel.Tokens.Jwt;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AuthTokenServiceTests
{
    [Fact]
    public void Access_token_contains_the_caller_supplied_session_identifier()
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Auth:SigningKey"] = "0123456789abcdef0123456789abcdef0123456789abcdef",
                ["Auth:Issuer"] = "academiyat-tests",
                ["Auth:Audience"] = "academiyat-test-clients"
            })
            .Build();
        var service = new AuthTokenService(configuration);
        var user = new AcademyUser(
            Guid.NewGuid(), "learner@example.com", "student", true, DateTimeOffset.UtcNow);
        var sessionId = Guid.NewGuid();

        var token = service.Create(user, sessionId);
        var jwt = new JwtSecurityTokenHandler().ReadJwtToken(token);

        Assert.Equal(sessionId.ToString(), jwt.Claims.Single(claim => claim.Type == JwtRegisteredClaimNames.Jti).Value);
        Assert.Equal(user.Id.ToString(), jwt.Claims.Single(claim => claim.Type == JwtRegisteredClaimNames.Sub).Value);
    }

    [Fact]
    public void Access_token_creation_rejects_an_empty_session_identifier()
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Auth:SigningKey"] = "0123456789abcdef0123456789abcdef0123456789abcdef"
            })
            .Build();
        var service = new AuthTokenService(configuration);
        var user = new AcademyUser(
            Guid.NewGuid(), "learner@example.com", "student", true, DateTimeOffset.UtcNow);

        Assert.Throws<ArgumentException>(() => service.Create(user, Guid.Empty));
    }
}
