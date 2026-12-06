using System.Security.Cryptography;

namespace Academiyat.Api;

public static class RefreshTokenCodec
{
    public static string Create()
    {
        var bytes = RandomNumberGenerator.GetBytes(48);
        return Convert.ToBase64String(bytes)
            .TrimEnd('=')
            .Replace('+', '-')
            .Replace('/', '_');
    }

    public static string Hash(string token)
    {
        ArgumentNullException.ThrowIfNull(token);
        return Convert.ToHexString(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(token)));
    }

    public static bool IsWellFormed(string? token) =>
        !string.IsNullOrWhiteSpace(token)
        && token.Length is >= 64 and <= 128
        && token.All(character =>
            character is >= 'A' and <= 'Z'
            or >= 'a' and <= 'z'
            or >= '0' and <= '9'
            or '-' or '_');
}
