namespace Academiyat.Api;

public static class CreatorPayoutPolicy
{
    public static bool CanTransition(string currentStatus, string nextStatus) =>
        (currentStatus, nextStatus) switch
        {
            ("requested", "under_review" or "approved" or "rejected") => true,
            ("under_review", "approved" or "rejected") => true,
            ("approved", "processing" or "failed" or "cancelled") => true,
            ("processing", "paid" or "failed") => true,
            _ => false
        };
}
