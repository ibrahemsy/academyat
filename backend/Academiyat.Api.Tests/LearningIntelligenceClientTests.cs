using System.Net;
using System.Text;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class LearningIntelligenceClientTests
{
    [Fact]
    public async Task Sends_camel_case_request_with_internal_service_token()
    {
        HttpRequestMessage? captured = null;
        string? body = null;
        var handler = new StubHandler(async (request, cancellationToken) =>
        {
            captured = request;
            body = await request.Content!.ReadAsStringAsync(cancellationToken);
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(
                    """
                    {
                      "rankingMethod": "transparent-rules-v1",
                      "recommendations": [
                        {
                          "academyId": "programming",
                          "courseId": "python",
                          "score": 91,
                          "matchedTerms": ["python"],
                          "rationale": "Matches learning topics: python"
                        }
                      ]
                    }
                    """,
                    Encoding.UTF8,
                    "application/json")
            };
        });
        using var http = new HttpClient(handler);
        var client = new LearningIntelligenceClient(http, Configuration(
            "http://learning-ai:8090",
            "test-service-token-with-at-least-thirty-two-characters"));

        var result = await client.RecommendCoursesAsync(
            new CourseRecommendationRequest(
                "learn Python",
                ["automation"],
                "beginner",
                [new CourseRecommendationCandidate(
                    "programming", "python", "Python", "Learn Python",
                    ["python"], "all_levels")]),
            CancellationToken.None);

        Assert.NotNull(captured);
        Assert.Equal(HttpMethod.Post, captured!.Method);
        Assert.Equal(
            "http://learning-ai:8090/internal/v1/recommendations/courses",
            captured.RequestUri!.ToString());
        Assert.Equal("test-service-token-with-at-least-thirty-two-characters", captured.Headers.GetValues(
            "X-Academiyat-Service-Token").Single());
        Assert.Contains("\"academyId\":\"programming\"", body);
        Assert.Contains("\"courseId\":\"python\"", body);
        Assert.NotNull(result);
        Assert.Equal("transparent-rules-v1", result!.RankingMethod);
        Assert.Equal("python", Assert.Single(result.Recommendations).CourseId);
    }

    [Fact]
    public async Task Returns_null_when_service_configuration_is_missing()
    {
        var handler = new StubHandler((_, _) =>
            throw new InvalidOperationException("The handler must not be called."));
        using var http = new HttpClient(handler);
        var client = new LearningIntelligenceClient(http, Configuration(
            "http://learning-ai:8090",
            null));

        var result = await client.RecommendCoursesAsync(
            new CourseRecommendationRequest(
                "learn Python",
                [],
                "unknown",
                [new CourseRecommendationCandidate(
                    "programming", "python", "Python", "", [], "all_levels")]),
            CancellationToken.None);

        Assert.Null(result);
    }

    private static IConfiguration Configuration(string? baseUrl, string? token) =>
        new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["LearningIntelligence:BaseUrl"] = baseUrl,
                ["LearningIntelligence:ServiceToken"] = token
            })
            .Build();

    private sealed class StubHandler(
        Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> send)
        : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken) =>
            send(request, cancellationToken);
    }
}
