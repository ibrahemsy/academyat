namespace Academiyat.Api;

public static class EducatorAffiliationResubmissionPolicy
{
    public static readonly string[] ResubmittableStatuses = ["rejected", "ended"];

    public static bool CanResubmit(string? status) =>
        status is "rejected" or "ended";
}
