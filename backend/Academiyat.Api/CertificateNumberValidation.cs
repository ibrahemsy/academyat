using System.Globalization;

namespace Academiyat.Api;

public static class CertificateNumberValidation
{
    public static bool IsValid(string? value)
    {
        if (value is null || value.Length != 45
            || !value.StartsWith("ACA-", StringComparison.Ordinal))
            return false;

        return DateOnly.TryParseExact(
                value.AsSpan(4, 8), "yyyyMMdd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out _)
            && Guid.TryParseExact(value.AsSpan(13, 32), "N", out _);
    }
}
