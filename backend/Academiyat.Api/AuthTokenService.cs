using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using Microsoft.IdentityModel.Tokens;

namespace Academiyat.Api;

public sealed class AuthTokenService(IConfiguration configuration)
{
    private readonly string _issuer = configuration["Auth:Issuer"] ?? "academiyat";
    private readonly string _audience = configuration["Auth:Audience"] ?? "academiyat-clients";
    private readonly SymmetricSecurityKey _key = new(
        Encoding.UTF8.GetBytes(configuration["Auth:SigningKey"]
            ?? throw new InvalidOperationException("Auth:SigningKey is required.")));

    public string Create(AcademyUser user)
    {
        var claims = new[]
        {
            new Claim(JwtRegisteredClaimNames.Sub, user.Id.ToString()),
            new Claim(JwtRegisteredClaimNames.Email, user.Email),
            new Claim(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new Claim(ClaimTypes.Email, user.Email),
            new Claim(ClaimTypes.Role, user.Role),
            new Claim(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString())
        };
        var credentials = new SigningCredentials(_key, SecurityAlgorithms.HmacSha256);
        var token = new JwtSecurityToken(
            _issuer,
            _audience,
            claims,
            notBefore: DateTime.UtcNow,
            expires: DateTime.UtcNow.AddMinutes(30),
            signingCredentials: credentials);
        return new JwtSecurityTokenHandler().WriteToken(token);
    }
}
