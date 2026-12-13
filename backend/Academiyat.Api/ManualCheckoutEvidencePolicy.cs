namespace Academiyat.Api;

public static class ManualCheckoutEvidencePolicy
{
    public const int MaximumReferenceLength = 500;

    public static bool IsValid(string? paymentMethod, string? evidenceReference)
    {
        if (paymentMethod is not ("in_person" or "sham_cash"))
            return false;

        if (evidenceReference is { Length: > MaximumReferenceLength })
            return false;

        if (evidenceReference is not null && evidenceReference.Any(char.IsControl))
            return false;

        return paymentMethod != "sham_cash"
            || !string.IsNullOrWhiteSpace(evidenceReference);
    }
}
