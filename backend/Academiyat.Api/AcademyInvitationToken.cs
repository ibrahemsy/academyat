using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Academiyat.Api;

/// <summary>
/// Cryptographic primitives and input rules for academy invitation links.
/// Only the SHA-256 digest is persisted; the raw token is shown once to the inviter.
/// </summary>
public static partial class AcademyInvitationToken
{
    private const int TokenBytes = 32;
    private const int TokenLength = 43;
    private static readonly TimeSpan MinimumLifetime = TimeSpan.FromMinutes(5);
    private static readonly TimeSpan MaximumLifetime = TimeSpan.FromDays(30);

    public static string Create()
    {
        return Convert.ToBase64String(RandomNumberGenerator.GetBytes(TokenBytes))
            .TrimEnd('=')
            .Replace('+', '-')
            .Replace('/', '_');
    }

    public static string Hash(string token)
    {
        if (!IsWellFormed(token))
            throw new ArgumentException("Invitation token is invalid.", nameof(token));

        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
    }

    public static bool IsWellFormed(string? token)
    {
        return token is not null
            && token.Length == TokenLength
            && TokenPattern().IsMatch(token);
    }

    public static bool IsLifetimeAllowed(TimeSpan lifetime)
        => lifetime >= MinimumLifetime && lifetime <= MaximumLifetime;

    public static bool IsUsable(
        string status, DateTimeOffset expiresAt, DateTimeOffset now)
        => string.Equals(status, "pending", StringComparison.Ordinal)
            && expiresAt > now;

    [GeneratedRegex(@"^[A-Za-z0-9_-]{43}$", RegexOptions.CultureInvariant)]
    private static partial Regex TokenPattern();
}
