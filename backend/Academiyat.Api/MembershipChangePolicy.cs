namespace Academiyat.Api;

/// <summary>
/// Central membership transition rules shared by the persistence layer and tests.
/// </summary>
public static class MembershipChangePolicy
{
    public static string? Validate(
        string currentRole,
        string currentStatus,
        string requestedRole,
        string requestedStatus,
        int activeAdministratorCount)
    {
        if (currentRole == "academy_admin" &&
            currentStatus == "active" &&
            (requestedRole != "academy_admin" || requestedStatus != "active") &&
            activeAdministratorCount <= 1)
        {
            return "last_active_academy_admin";
        }

        return null;
    }
}