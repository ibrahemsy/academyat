using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Encodings.Web;

namespace Academiyat.Api;

/// <summary>
/// Sends email-verification links through the configured Resend API.
/// </summary>
public sealed class EmailVerificationEmailSender(HttpClient http, IConfiguration configuration)
{
    public bool IsConfigured =>
        !string.IsNullOrWhiteSpace(configuration["Email:ResendApiKey"]) &&
        !string.IsNullOrWhiteSpace(configuration["Email:From"]) &&
        TryGetVerificationBaseUri(configuration["Email:VerificationUrl"], out _);

    public async Task<bool> SendAsync(
        string recipient, string rawToken, CancellationToken cancellationToken)
    {
        var apiKey = configuration["Email:ResendApiKey"];
        var from = configuration["Email:From"];
        if (string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(from) ||
            !TryGetVerificationBaseUri(configuration["Email:VerificationUrl"], out var verificationBase))
            return false;

        var verificationUri = new UriBuilder(verificationBase);
        var existingQuery = verificationUri.Query.TrimStart('?');
        var tokenQuery = "emailVerificationToken=" + Uri.EscapeDataString(rawToken);
        verificationUri.Query = string.IsNullOrEmpty(existingQuery)
            ? tokenQuery
            : existingQuery + "&" + tokenQuery;
        var link = HtmlEncoder.Default.Encode(verificationUri.Uri.ToString());

        using var request = new HttpRequestMessage(HttpMethod.Post, "https://api.resend.com/emails");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        request.Content = JsonContent.Create(new
        {
            from,
            to = new[] { recipient.Trim() },
            subject = "تأكيد البريد الإلكتروني لحساب MY ACADEMY",
            html = $"<div dir=\"rtl\"><p>أهلاً بك في MY ACADEMY.</p><p>لتأكيد بريدك الإلكتروني وتفعيل تسجيل الدخول، افتح الرابط التالي:</p><p><a href=\"{link}\">تأكيد البريد الإلكتروني</a></p><p>ينتهي الرابط خلال 24 ساعة ويُستخدم مرة واحدة فقط. إذا لم تنشئ هذا الحساب فتجاهل الرسالة.</p></div>",
            text = $"لتأكيد بريدك الإلكتروني في MY ACADEMY خلال 24 ساعة، افتح الرابط التالي: {verificationUri.Uri}"
        });

        using var response = await http.SendAsync(request, cancellationToken);
        return response.IsSuccessStatusCode;
    }

    private static bool TryGetVerificationBaseUri(string? value, out Uri uri)
    {
        uri = null!;
        if (!Uri.TryCreate(value, UriKind.Absolute, out var parsed)) return false;
        if (parsed.Scheme != Uri.UriSchemeHttps &&
            !(parsed.Scheme == Uri.UriSchemeHttp && parsed.IsLoopback)) return false;
        uri = parsed;
        return true;
    }
}
