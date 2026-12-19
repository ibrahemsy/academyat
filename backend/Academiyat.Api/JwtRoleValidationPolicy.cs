namespace Academiyat.Api;

public static class JwtRoleValidationPolicy
{
    public static bool MatchesCurrentRole(string? tokenRole, string? currentRole) =>
        !string.IsNullOrWhiteSpace(tokenRole)
        && !string.IsNullOrWhiteSpace(currentRole)
        && string.Equals(tokenRole, currentRole, StringComparison.Ordinal);
}
