using System.Buffers;
using System.Text;

namespace Academiyat.Api;

public static class ManualCourseOrderReviewPolicy
{
    public const int MaximumNoteLength = 1000;

    public static bool IsValid(string? decision, string? note) =>
        decision is "approve" or "reject"
        && IsNoteWithinLimit(note);

    // PostgreSQL length(text) counts Unicode code points, not UTF-16 code units.
    // Reject malformed UTF-16 rather than allowing replacement characters that
    // would make application validation differ from the persisted reviewer note.
    private static bool IsNoteWithinLimit(string? note)
    {
        if (note is null) return true;

        var count = 0;
        var remaining = note.AsSpan();
        while (!remaining.IsEmpty)
        {
            if (Rune.DecodeFromUtf16(remaining, out _, out var consumed) != OperationStatus.Done)
                return false;

            var rune = Rune.GetRuneAt(remaining, 0);
            if (rune.Value is <= 0x08 or 0x0B or 0x0C or (>= 0x0E and <= 0x1F) or 0x7F)
                return false;
            if (++count > MaximumNoteLength) return false;
            remaining = remaining[consumed..];
        }

        return true;
    }
}
