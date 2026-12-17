using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Encodings.Web;

namespace Academiyat.Api;

/// <summary>
/// Sends password-reset links through the configured Resend email API.
/// Secrets and sender identity are supplied only through deployment configuration.
/// </summary>
public sealed class PasswordResetEmailSender(HttpClient http, IConfiguration configuration)
{
    public bool IsConfigured =>
        !string.IsNullOrWhiteSpace(configuration["Email:ResendApiKey"]) &&
        !string.IsNullOrWhiteSpace(configuration["Email:From"]) &&
        TryGetResetBaseUri(configuration["Email:PasswordResetUrl"], out _);

    public async Task<bool> SendAsync(
        string recipient,
        string rawToken,
        CancellationToken cancellationToken)
    {
        var apiKey = configuration["Email:ResendApiKey"];
        var from = configuration["Email:From"];
        if (string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(from) ||
            !TryGetResetBaseUri(configuration["Email:PasswordResetUrl"], out var resetBase))
            return false;

        var resetUri = new UriBuilder(resetBase);
        var existingQuery = resetUri.Query.TrimStart('?');
        var tokenQuery = "token=" + Uri.EscapeDataString(rawToken);
        resetUri.Query = string.IsNullOrEmpty(existingQuery)
            ? tokenQuery
            : existingQuery + "&" + tokenQuery;
        var link = HtmlEncoder.Default.Encode(resetUri.Uri.ToString());
        var safeRecipient = recipient.Trim();

        using var request = new HttpRequestMessage(HttpMethod.Post, "https://api.resend.com/emails");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        request.Content = JsonContent.Create(new
        {
            from,
            to = new[] { safeRecipient },
            subject = "إعادة تعيين كلمة مرور MY ACADEMY",
            html = $"<div dir=\"rtl\"><p>طلبت إعادة تعيين كلمة مرور حسابك في MY ACADEMY.</p><p><a href=\"{link}\">إعادة تعيين كلمة المرور</a></p><p>ينتهي الرابط خلال 30 دقيقة، ويُستخدم مرة واحدة فقط. إذا لم تطلب ذلك فتجاهل هذه الرسالة.</p></div>",
            text = $"طلبت إعادة تعيين كلمة مرور MY ACADEMY. افتح الرابط التالي خلال 30 دقيقة: {resetUri.Uri}"
        });

        using var response = await http.SendAsync(request, cancellationToken);
        return response.IsSuccessStatusCode;
    }

    private static bool TryGetResetBaseUri(string? value, out Uri uri)
    {
        uri = null!;
        if (!Uri.TryCreate(value, UriKind.Absolute, out var parsed)) return false;
        if (parsed.Scheme != Uri.UriSchemeHttps &&
            !(parsed.Scheme == Uri.UriSchemeHttp && parsed.IsLoopback)) return false;
        uri = parsed;
        return true;
    }
}
