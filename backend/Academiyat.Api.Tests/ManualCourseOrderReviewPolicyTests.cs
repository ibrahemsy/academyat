using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ManualCourseOrderReviewPolicyTests
{
    [Theory]
    [InlineData("approve", null, true)]
    [InlineData("reject", "سبب الرفض", true)]
    [InlineData("approve", "", true)]
    [InlineData("refund", "note", false)]
    [InlineData("", null, false)]
    [InlineData(null, null, false)]
    public void Accepts_only_supported_review_decisions(
        string? decision, string? note, bool expected)
    {
        Assert.Equal(expected, ManualCourseOrderReviewPolicy.IsValid(decision, note));
    }

    [Fact]
    public void Accepts_note_at_exact_limit()
    {
        Assert.True(ManualCourseOrderReviewPolicy.IsValid(
            "reject", new string('x', ManualCourseOrderReviewPolicy.MaximumNoteLength)));
    }

    [Fact]
    public void Rejects_note_over_limit()
    {
        Assert.False(ManualCourseOrderReviewPolicy.IsValid(
            "reject", new string('x', ManualCourseOrderReviewPolicy.MaximumNoteLength + 1)));
    }

    [Fact]
    public void Rejects_oversized_note_even_for_approval()
    {
        Assert.False(ManualCourseOrderReviewPolicy.IsValid(
            "approve", new string('x', ManualCourseOrderReviewPolicy.MaximumNoteLength + 1)));
    }

    [Fact]
    public void Applies_note_limit_to_arabic_reviewer_notes()
    {
        Assert.True(ManualCourseOrderReviewPolicy.IsValid(
            "reject", new string('م', ManualCourseOrderReviewPolicy.MaximumNoteLength)));
        Assert.False(ManualCourseOrderReviewPolicy.IsValid(
            "reject", new string('م', ManualCourseOrderReviewPolicy.MaximumNoteLength + 1)));
    }
    [Theory]
    [InlineData(0xD800)]
    [InlineData(0xDC00)]
    public void Rejects_unpaired_utf16_surrogates(int codeUnit)
    {
        var note = new string((char)codeUnit, 1);
        Assert.False(ManualCourseOrderReviewPolicy.IsValid("reject", note));
    }

    [Fact]
    public void Counts_supplementary_unicode_characters_like_database_text_length()
    {
        Assert.True(ManualCourseOrderReviewPolicy.IsValid(
            "reject", string.Concat(Enumerable.Repeat("😀", ManualCourseOrderReviewPolicy.MaximumNoteLength))));
        Assert.False(ManualCourseOrderReviewPolicy.IsValid(
            "reject", string.Concat(Enumerable.Repeat("😀", ManualCourseOrderReviewPolicy.MaximumNoteLength + 1))));
    }

    [Theory]
    [InlineData("\\u0000")]
    [InlineData("\\u0001")]
    [InlineData("\\u0008")]
    [InlineData("\\u000B")]
    [InlineData("\\u000C")]
    [InlineData("\\u001F")]
    [InlineData("\\u007F")]
    public void Rejects_disallowed_control_characters_in_reviewer_notes(string note)
    {
        Assert.False(ManualCourseOrderReviewPolicy.IsValid("reject", note));
    }

    [Theory]
    [InlineData("\\t")]
    [InlineData("\\n")]
    [InlineData("\\r")]
    public void Allows_tab_and_line_breaks_in_reviewer_notes(string note)
    {
        Assert.True(ManualCourseOrderReviewPolicy.IsValid("reject", note));
    }

}
