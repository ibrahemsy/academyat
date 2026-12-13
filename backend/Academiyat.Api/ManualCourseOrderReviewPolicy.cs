using System.Text;

namespace Academiyat.Api;

public static class ManualCourseOrderReviewPolicy
{
    public const int MaximumNoteLength = 1000;

    public static bool IsValid(string? decision, string? note) =>
        decision is "approve" or "reject"
        && IsNoteWithinLimit(note);

    // PostgreSQL length(text) counts Unicode characters, while string.Length
    // counts UTF-16 code units. Count Unicode scalar values to keep both limits aligned.
    private static bool IsNoteWithinLimit(string? note)
    {
        if (note is null) return true;

        var count = 0;
        foreach (var _ in note.EnumerateRunes())
        {
            if (++count > MaximumNoteLength) return false;
        }

        return true;
    }
}
