using System.Net;
using System.Text.Json;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EmailVerificationEmailSenderTests
{
    private sealed class CaptureHandler : HttpMessageHandler
    {
        public HttpRequestMessage? Request { get; private set; }
        public string? Body { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Request = request;
            Body = request.Content is null
                ? null
                : await request.Content.ReadAsStringAsync(cancellationToken);
            return new HttpResponseMessage(HttpStatusCode.Accepted);
        }
    }

    private static IConfiguration Configuration(params (string Key, string Value)[] values) =>
        new ConfigurationBuilder()
            .AddInMemoryCollection(values.ToDictionary(item => item.Key, item => (string?)item.Value))
            .Build();

    [Fact]
    public async Task Send_uses_resend_and_adds_encoded_single_use_verification_link()
    {
        var handler = new CaptureHandler();
        using var http = new HttpClient(handler);
        var configuration = Configuration(
            ("Email:ResendApiKey", "test-api-key"),
            ("Email:From", "MY ACADEMY <no-reply@example.test>"),
            ("Email:VerificationUrl", "https://academy.example.test/verify?source=mail"));
        var sender = new EmailVerificationEmailSender(http, configuration);

        Assert.True(sender.IsConfigured);
        Assert.True(await sender.SendAsync(
            "student@example.test", "opaque-token+/=", CancellationToken.None));
        Assert.Equal("https://api.resend.com/emails", handler.Request!.RequestUri!.ToString());
        Assert.Equal("Bearer", handler.Request.Headers.Authorization!.Scheme);
        Assert.Equal("test-api-key", handler.Request.Headers.Authorization.Parameter);
        using var document = JsonDocument.Parse(handler.Body!);
        var html = document.RootElement.GetProperty("html").GetString();
        var text = document.RootElement.GetProperty("text").GetString();
        Assert.Contains("student@example.test", handler.Body);
        Assert.Contains("source=mail&amp;emailVerificationToken=opaque-token%2B%2F%3D", html);
        Assert.Contains("24 ساعة", html);
        Assert.Contains("24 ساعة", text);
    }

    [Theory]
    [InlineData("http://not-local.example.test/verify")]
    [InlineData("not-an-absolute-url")]
    public void Is_not_configured_for_unsafe_or_invalid_verification_urls(string url)
    {
        var configuration = Configuration(
            ("Email:ResendApiKey", "test-api-key"),
            ("Email:From", "no-reply@example.test"),
            ("Email:VerificationUrl", url));
        using var http = new HttpClient();
        var sender = new EmailVerificationEmailSender(http, configuration);

        Assert.False(sender.IsConfigured);
    }
}
