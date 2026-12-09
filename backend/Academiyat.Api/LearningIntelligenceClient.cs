using System.Net.Http.Json;
using System.Text.Json;

namespace Academiyat.Api;

public sealed class LearningIntelligenceClient(
    HttpClient httpClient,
    IConfiguration configuration)
{
    private static readonly JsonSerializerOptions JsonOptions =
        new(JsonSerializerDefaults.Web);

    public async Task<CourseRecommendationResponse?> RecommendCoursesAsync(
        CourseRecommendationRequest request,
        CancellationToken cancellationToken)
    {
        var baseUrl = configuration["LearningIntelligence:BaseUrl"];
        var serviceToken = configuration["LearningIntelligence:ServiceToken"];
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var serviceUri)
            || serviceUri.Scheme != Uri.UriSchemeHttps
                && !(serviceUri.Scheme == Uri.UriSchemeHttp && serviceUri.IsLoopback)
            || string.IsNullOrWhiteSpace(serviceToken) || serviceToken.Length < 32)
            return null;

        using var message = new HttpRequestMessage(
            HttpMethod.Post,
            new Uri(serviceUri, "/internal/v1/recommendations/courses"));
        message.Headers.Add("X-Academiyat-Service-Token", serviceToken);
        message.Content = JsonContent.Create(request, options: JsonOptions);

        try
        {
            using var response = await httpClient.SendAsync(
                message,
                HttpCompletionOption.ResponseHeadersRead,
                cancellationToken);
            if (!response.IsSuccessStatusCode)
                return null;

            return await response.Content.ReadFromJsonAsync<CourseRecommendationResponse>(
                JsonOptions,
                cancellationToken);
        }
        catch (HttpRequestException)
        {
            return null;
        }
        catch (JsonException)
        {
            return null;
        }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            return null;
        }
    }
}

public sealed record CourseRecommendationRequest(
    string Goal,
    IReadOnlyList<string> Interests,
    string LearnerLevel,
    IReadOnlyList<CourseRecommendationCandidate> Candidates);

public sealed record CourseRecommendationCandidate(
    string AcademyId,
    string CourseId,
    string Title,
    string Summary,
    IReadOnlyList<string> Topics,
    string Level);

public sealed record CourseRecommendationResponse(
    string RankingMethod,
    IReadOnlyList<CourseRecommendationItem> Recommendations);

public sealed record CourseRecommendationItem(
    string AcademyId,
    string CourseId,
    int Score,
    IReadOnlyList<string> MatchedTerms,
    string Rationale);
