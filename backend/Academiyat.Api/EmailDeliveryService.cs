using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;

namespace Academiyat.Api;

public sealed class EmailDeliveryService(
    IHttpClientFactory httpClientFactory,
    IConfiguration configuration,
    ILogger<EmailDeliveryService> logger)
{
    private readonly string? _endpoint = configuration["Email:ProviderUrl"];
    private readonly string? _apiKey = configuration["Email:ApiKey"];
    private readonly string? _from = configuration["Email:From"];

    public bool IsConfigured =>
        Uri.TryCreate(_endpoint, UriKind.Absolute, out var endpoint)
        && endpoint.Scheme == Uri.UriSchemeHttps
        && !string.IsNullOrWhiteSpace(_apiKey)
        && !string.IsNullOrWhiteSpace(_from);

    public async Task<bool> SendAsync(
        string recipient, string subject, string textBody, string htmlBody,
        CancellationToken cancellationToken)
    {
        if (!IsConfigured) return false;
        using var request = new HttpRequestMessage(HttpMethod.Post, _endpoint);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _apiKey);
        request.Content = JsonContent.Create(new
        {
            from = _from,
            to = recipient,
            subject,
            text = textBody,
            html = htmlBody
        });
        try
        {
            using var response = await httpClientFactory.CreateClient(nameof(EmailDeliveryService))
                .SendAsync(request, cancellationToken);
            if (response.IsSuccessStatusCode) return true;
            logger.LogWarning("Configured email provider returned HTTP {StatusCode}.",
                (int)response.StatusCode);
            return false;
        }
        catch (HttpRequestException exception)
        {
            logger.LogWarning(exception, "Configured email provider request failed.");
            return false;
        }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("Configured email provider request timed out.");
            return false;
        }
    }
}
