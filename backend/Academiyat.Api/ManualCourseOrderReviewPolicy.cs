namespace Academiyat.Api;

public static class ManualCourseOrderReviewPolicy
{
    public const int MaximumNoteLength = 1000;

    public static bool IsValid(string? decision, string? note) =>
        decision is "approve" or "reject"
        && (note?.Length ?? 0) <= MaximumNoteLength;
}
