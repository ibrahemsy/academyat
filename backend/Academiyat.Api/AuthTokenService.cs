using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using System.Security.Cryptography;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.IdentityModel.Tokens;

namespace Academiyat.Api;

public sealed class AuthTokenService(IConfiguration configuration)
{
    private readonly string _issuer = configuration["Auth:Issuer"] ?? "academiyat";
    private readonly string _audience = configuration["Auth:Audience"] ?? "academiyat-clients";
    private readonly SymmetricSecurityKey _key = new(
        Encoding.UTF8.GetBytes(GetSigningKey(configuration)));

    private static string GetSigningKey(IConfiguration configuration)
    {
        var signingKey = configuration["Auth:SigningKey"];
        if (string.IsNullOrWhiteSpace(signingKey)
            || Encoding.UTF8.GetByteCount(signingKey) < 32)
            throw new InvalidOperationException("Auth:SigningKey must contain at least 32 bytes.");
        return signingKey;
    }


    public static bool AllowsQueryStringMediaToken(string contentType) =>
        !contentType.StartsWith("video/", StringComparison.OrdinalIgnoreCase);

    public string CreateMediaAccessToken(Guid assetId, Guid userId, TimeSpan? lifetime = null)
    {
        var effectiveLifetime = lifetime ?? TimeSpan.FromHours(2);
        if (effectiveLifetime <= TimeSpan.Zero || effectiveLifetime > TimeSpan.FromHours(24))
            throw new ArgumentOutOfRangeException(nameof(lifetime), "Media access tokens must expire within 24 hours.");
        if (assetId == Guid.Empty || userId == Guid.Empty)
            throw new ArgumentException("Media access tokens require valid asset and user identifiers.");
        var expires = DateTimeOffset.UtcNow.Add(effectiveLifetime).ToUnixTimeSeconds();
        var payload = $"{assetId:N}|{userId:N}|{expires}";
        var payloadBytes = Encoding.UTF8.GetBytes(payload);
        var signature = HMACSHA256.HashData(_key.Key, payloadBytes);
        return $"{WebEncoders.Base64UrlEncode(payloadBytes)}.{WebEncoders.Base64UrlEncode(signature)}";
    }

    public bool TryValidateMediaAccessToken(string token, Guid expectedAssetId, out Guid userId)
    {
        userId = Guid.Empty;
        if (string.IsNullOrWhiteSpace(token) || token.Length > 512) return false;
        // Do not normalize malformed separators: only the exact payload.signature
        // representation emitted by CreateMediaAccessToken is accepted.
        var separator = token.IndexOf('.');
        if (separator <= 0 || separator != token.LastIndexOf('.') || separator == token.Length - 1)
            return false;

        byte[] payloadBytes;
        byte[] suppliedSignature;
        try
        {
            payloadBytes = WebEncoders.Base64UrlDecode(token[..separator]);
            suppliedSignature = WebEncoders.Base64UrlDecode(token[(separator + 1)..]);
        }
        catch (FormatException)
        {
            return false;
        }

        // HMAC-SHA256 signatures are exactly 32 bytes. Reject other lengths
        // before comparison so malformed encodings never reach token parsing.
        if (suppliedSignature.Length != 32) return false;
        var expectedSignature = HMACSHA256.HashData(_key.Key, payloadBytes);
        if (!CryptographicOperations.FixedTimeEquals(expectedSignature, suppliedSignature))
            return false;
        var fields = Encoding.UTF8.GetString(payloadBytes).Split('|');
        if (fields.Length != 3
            || !Guid.TryParseExact(fields[0], "N", out var assetId)
            || assetId != expectedAssetId
            || !Guid.TryParseExact(fields[1], "N", out userId)
            || !long.TryParse(fields[2], out var expires))
            return false;
        return expires >= DateTimeOffset.UtcNow.ToUnixTimeSeconds();
    }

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
