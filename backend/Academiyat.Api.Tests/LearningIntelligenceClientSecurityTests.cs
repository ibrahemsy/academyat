using System.Net;
using System.Text;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class LearningIntelligenceClientSecurityTests
{
    private const string ServiceToken = "test-service-token-with-at-least-32-characters";

    [Fact]
    public async Task Remote_http_endpoint_is_rejected_before_service_token_is_sent()
    {
        var handler = new RecordingHandler();
        using var httpClient = new HttpClient(handler);
        var client = CreateClient(httpClient, "http://learning-ai.example.com", ServiceToken);

        var result = await client.RecommendCoursesAsync(CreateRequest(), CancellationToken.None);

        Assert.Null(result);
        Assert.Null(handler.LastRequest);
    }

    [Fact]
    public async Task Https_endpoint_receives_authenticated_recommendation_request()
    {
        var handler = new RecordingHandler();
        using var httpClient = new HttpClient(handler);
        var client = CreateClient(httpClient, "https://learning-ai.example.com", ServiceToken);

        var result = await client.RecommendCoursesAsync(CreateRequest(), CancellationToken.None);

        Assert.NotNull(result);
        Assert.Equal("weighted_keyword_match", result.RankingMethod);
        Assert.NotNull(handler.LastRequest);
        Assert.Equal(HttpMethod.Post, handler.LastRequest.Method);
        Assert.Equal(
            "https://learning-ai.example.com/internal/v1/recommendations/courses",
            handler.LastRequest.RequestUri?.ToString());
        Assert.Equal(ServiceToken, handler.LastRequest.Headers.GetValues("X-Academiyat-Service-Token").Single());
    }

    [Fact]
    public async Task Loopback_http_endpoint_is_allowed_for_local_development()
    {
        var handler = new RecordingHandler();
        using var httpClient = new HttpClient(handler);
        var client = CreateClient(httpClient, "http://127.0.0.1:8100", ServiceToken);

        var result = await client.RecommendCoursesAsync(CreateRequest(), CancellationToken.None);

        Assert.NotNull(result);
        Assert.NotNull(handler.LastRequest);
    }

    private static LearningIntelligenceClient CreateClient(
        HttpClient httpClient,
        string baseUrl,
        string serviceToken)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["LearningIntelligence:BaseUrl"] = baseUrl,
                ["LearningIntelligence:ServiceToken"] = serviceToken
            })
            .Build();
        return new LearningIntelligenceClient(httpClient, configuration);
    }

    private static CourseRecommendationRequest CreateRequest() =>
        new("learn programming", ["programming"], "beginner", []);

    private sealed class RecordingHandler : HttpMessageHandler
    {
        public HttpRequestMessage? LastRequest { get; private set; }

        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken)
        {
            LastRequest = new HttpRequestMessage(request.Method, request.RequestUri);
            foreach (var header in request.Headers)
                LastRequest.Headers.TryAddWithoutValidation(header.Key, header.Value);

            const string response = """
                {
                  "rankingMethod": "weighted_keyword_match",
                  "recommendations": []
                }
                """;
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(response, Encoding.UTF8, "application/json")
            });
        }
    }
}
