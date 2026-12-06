using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class EmailDeliveryServiceConfigurationTests
{
    [Fact]
    public void Email_delivery_requires_an_https_provider_and_sender_credentials()
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Email:ProviderUrl"] = "https://mail.example.test/send",
                ["Email:ApiKey"] = "test-key",
                ["Email:From"] = "Academiyat <noreply@example.test>"
            })
            .Build();
        var service = new EmailDeliveryService(
            new TestHttpClientFactory(), configuration,
            NullLogger<EmailDeliveryService>.Instance);

        Assert.True(service.IsConfigured);
    }

    [Theory]
    [InlineData("http://mail.example.test/send", "test-key", "noreply@example.test")]
    [InlineData("https://mail.example.test/send", "", "noreply@example.test")]
    [InlineData("https://mail.example.test/send", "test-key", "")]
    public void Email_delivery_rejects_incomplete_or_insecure_provider_configuration(
        string endpoint, string apiKey, string sender)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Email:ProviderUrl"] = endpoint,
                ["Email:ApiKey"] = apiKey,
                ["Email:From"] = sender
            })
            .Build();
        var service = new EmailDeliveryService(
            new TestHttpClientFactory(), configuration,
            NullLogger<EmailDeliveryService>.Instance);

        Assert.False(service.IsConfigured);
    }

    private sealed class TestHttpClientFactory : IHttpClientFactory
    {
        public HttpClient CreateClient(string name) => new();
    }
}
