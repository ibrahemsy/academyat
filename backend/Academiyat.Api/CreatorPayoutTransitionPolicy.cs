namespace Academiyat.Api;

public static class CreatorPayoutTransitionPolicy
{
    public static bool CanTransition(string? currentStatus, string? nextStatus) =>
        currentStatus switch
        {
            "requested" => nextStatus is "under_review" or "rejected",
            "under_review" => nextStatus is "approved" or "rejected",
            "approved" => nextStatus is "processing" or "rejected",
            "processing" => nextStatus is "paid" or "failed",
            _ => false
        };
}
