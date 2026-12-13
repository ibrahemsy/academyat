using System.Buffers;
using System.Text;

namespace Academiyat.Api;

public static class ManualCheckoutEvidencePolicy
{
    public const int MaximumReferenceLength = 500;

    public static bool IsValid(string? paymentMethod, string? evidenceReference)
    {
        if (paymentMethod is not ("in_person" or "sham_cash"))
            return false;

        if (evidenceReference is not null
            && (!IsWithinUnicodeCharacterLimit(evidenceReference)
                || evidenceReference.Any(char.IsControl)))
            return false;

        return paymentMethod != "sham_cash"
            || !string.IsNullOrWhiteSpace(evidenceReference);
    }

    // PostgreSQL length(text) counts Unicode code points, not UTF-16 code units.
    // Count Unicode scalar values so validation matches the persistence constraint.
    private static bool IsWithinUnicodeCharacterLimit(string value)
    {
        var count = 0;
        var remaining = value.AsSpan();
        while (!remaining.IsEmpty)
        {
            // EnumerateRunes replaces malformed UTF-16 with U+FFFD. Reject malformed
            // surrogate sequences instead, because PostgreSQL text cannot persist them.
            if (Rune.DecodeFromUtf16(remaining, out _, out var consumed) != OperationStatus.Done)
                return false;

            if (++count > MaximumReferenceLength)
                return false;

            remaining = remaining[consumed..];
        }

        return true;
    }
}
