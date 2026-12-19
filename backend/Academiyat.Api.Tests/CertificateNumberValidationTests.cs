using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CertificateNumberValidationTests
{
    [Fact]
    public void Accepts_a_generated_certificate_number()
    {
        var value = $"ACA-{DateTime.UtcNow:yyyyMMdd}-{Guid.NewGuid():N}".ToUpperInvariant();

        Assert.True(CertificateNumberValidation.IsValid(value));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("ACA-20261205-not-a-guid")]
    [InlineData("ACA-20261340-0123456789abcdef0123456789abcdef")]
    [InlineData("ACA-20261205-0123456789abcdef0123456789abcg")]
    [InlineData("aca-20261205-0123456789abcdef0123456789abcdef")]
    [InlineData("ACA-20261205-0123456789abcdef0123456789abcdef-extra")]
    public void Rejects_malformed_or_noncanonical_certificate_numbers(string? value)
    {
        Assert.False(CertificateNumberValidation.IsValid(value));
    }
}
