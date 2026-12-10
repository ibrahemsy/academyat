using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CertificateVerificationPageTests
{
    [Fact]
    public void Verification_page_calls_public_certificate_verification_endpoint()
    {
        Assert.Contains("/api/v1/certificates/", CertificateVerificationPage.Html);
        Assert.Contains("/verify", CertificateVerificationPage.Html);
        Assert.Contains("data.valid !== true", CertificateVerificationPage.Html);
    }

    [Fact]
    public void Verification_page_renders_untrusted_values_as_text()
    {
        Assert.Contains("textContent", CertificateVerificationPage.Html);
        Assert.DoesNotContain(".innerHTML", CertificateVerificationPage.Html);
    }

    [Fact]
    public void Verification_page_does_not_request_or_render_student_personal_data()
    {
        Assert.Contains("لا تعرض بيانات صاحب الشهادة الشخصية", CertificateVerificationPage.Html);
        Assert.DoesNotContain("studentEmail", CertificateVerificationPage.Html);
        Assert.DoesNotContain("studentName", CertificateVerificationPage.Html);
    }
}
