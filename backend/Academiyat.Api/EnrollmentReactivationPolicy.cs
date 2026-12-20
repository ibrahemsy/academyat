namespace Academiyat.Api;

public static class EnrollmentReactivationPolicy
{
    public static bool CanReuse(string? status) =>
        status is "active" or "completed";
}
