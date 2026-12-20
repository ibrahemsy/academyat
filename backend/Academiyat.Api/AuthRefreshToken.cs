using System.Security.Cryptography;
using Microsoft.AspNetCore.WebUtilities;

namespace Academiyat.Api;

/// <summary>
/// Generates opaque refresh credentials. Only the SHA-256 digest should be
/// persisted; the raw value is returned to the client exactly once.
/// </summary>
public static class AuthRefreshToken
{
    public const int EntropyBytes = 64;

    public static (string RawToken, string Sha256Hash) Create()
    {
        var rawToken = WebEncoders.Base64UrlEncode(
            RandomNumberGenerator.GetBytes(EntropyBytes));
        return (rawToken, Hash(rawToken));
    }

    public static string Hash(string rawToken)
    {
        if (string.IsNullOrWhiteSpace(rawToken))
            throw new ArgumentException("A refresh token is required.", nameof(rawToken));
        if (rawToken.Length > 256)
            throw new ArgumentOutOfRangeException(nameof(rawToken));

        return Convert.ToHexString(
            SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(rawToken)));
    }

    public static bool Matches(string rawToken, string expectedSha256Hash)
    {
        if (string.IsNullOrWhiteSpace(rawToken)
            || string.IsNullOrWhiteSpace(expectedSha256Hash)
            || expectedSha256Hash.Length != 64)
            return false;

        byte[] expected;
        try
        {
            expected = Convert.FromHexString(expectedSha256Hash);
        }
        catch (FormatException)
        {
            return false;
        }

        var actual = SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(rawToken));
        return CryptographicOperations.FixedTimeEquals(actual, expected);
    }
}
