using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class ManualCheckoutEvidencePolicyTests
{
    [Theory]
    [InlineData("in_person", null, true)]
    [InlineData("in_person", "", true)]
    [InlineData("in_person", "receipt 123", true)]
    [InlineData("sham_cash", "transfer-123", true)]
    [InlineData("sham_cash", null, false)]
    [InlineData("sham_cash", "   ", false)]
    [InlineData("provider", "transfer-123", false)]
    [InlineData("wallet", null, false)]
    public void Validates_supported_methods_and_required_transfer_reference(
        string method, string? reference, bool expected)
    {
        Assert.Equal(expected, ManualCheckoutEvidencePolicy.IsValid(method, reference));
    }

    [Fact]
    public void Rejects_reference_longer_than_limit()
    {
        Assert.False(ManualCheckoutEvidencePolicy.IsValid(
            "sham_cash", new string('x', ManualCheckoutEvidencePolicy.MaximumReferenceLength + 1)));
    }

    [Theory]
    [InlineData("transfer\n123")]
    [InlineData("transfer\r123")]
    [InlineData("transfer\t123")]
    public void Rejects_control_characters_in_reference(string reference)
    {
        Assert.False(ManualCheckoutEvidencePolicy.IsValid("sham_cash", reference));
    }

    [Fact]
    public void Accepts_reference_at_exact_length_limit()
    {
        Assert.True(ManualCheckoutEvidencePolicy.IsValid(
            "sham_cash", new string('x', ManualCheckoutEvidencePolicy.MaximumReferenceLength)));
    }

    [Fact]
    public void Counts_supplementary_unicode_characters_like_database_text_length()
    {
        Assert.True(ManualCheckoutEvidencePolicy.IsValid(
            "sham_cash", string.Concat(Enumerable.Repeat("😀", ManualCheckoutEvidencePolicy.MaximumReferenceLength))));
        Assert.False(ManualCheckoutEvidencePolicy.IsValid(
            "sham_cash", string.Concat(Enumerable.Repeat("😀", ManualCheckoutEvidencePolicy.MaximumReferenceLength + 1))));
    }

    [Theory]
    [InlineData(0xD800)]
    [InlineData(0xDC00)]
    public void Rejects_unpaired_utf16_surrogates(int codeUnit)
    {
        var reference = new string((char)codeUnit, 1);
        Assert.False(ManualCheckoutEvidencePolicy.IsValid("sham_cash", reference));
    }

    [Fact]
    public void Accepts_mixed_arabic_and_latin_reference_at_exact_character_limit()
    {
        var reference = string.Concat(Enumerable.Repeat("تحويلA", 83)) + "AB";
        Assert.Equal(ManualCheckoutEvidencePolicy.MaximumReferenceLength, reference.EnumerateRunes().Count());
        Assert.True(ManualCheckoutEvidencePolicy.IsValid("sham_cash", reference));
    }

    [Fact]
    public void Rejects_mixed_arabic_and_latin_reference_one_character_over_limit()
    {
        var reference = string.Concat(Enumerable.Repeat("تحويلA", 83)) + "ABC";
        Assert.False(ManualCheckoutEvidencePolicy.IsValid("sham_cash", reference));
    }

    [Fact]
    public void Rejects_unknown_or_missing_payment_method()
    {
        Assert.False(ManualCheckoutEvidencePolicy.IsValid(null, "receipt"));
        Assert.False(ManualCheckoutEvidencePolicy.IsValid("cash", "receipt"));
    }
}
