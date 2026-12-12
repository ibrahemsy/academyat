using System.Text.RegularExpressions;

namespace Academiyat.Api;

public static class MembershipEmailPolicy
{
    private static readonly Regex ValidEmail = new(
        @"^[^@\\s]+@(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.)+[A-Za-z]{2,63}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    public static bool IsValid(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return false;
        var email = value.Trim();
        return email.Length <= 254 && ValidEmail.IsMatch(email);
    }
}
