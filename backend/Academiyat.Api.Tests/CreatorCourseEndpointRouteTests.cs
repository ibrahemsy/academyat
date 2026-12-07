using Academiyat.Api;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Routing;
using Microsoft.AspNetCore.RateLimiting;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorCourseEndpointRouteTests
{
    [Fact]
    public async Task Creator_course_endpoints_register_unique_get_routes()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapCreatorCourseEndpoints();
        app.MapCreatorReferralEndpoints();

        var getRoutes = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Where(endpoint => endpoint.Metadata
                .GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("GET") == true)
            .Select(endpoint => endpoint.RoutePattern.RawText)
            .Where(pattern => !string.IsNullOrWhiteSpace(pattern))
            .ToArray();

        var duplicateRoutes = getRoutes
            .GroupBy(pattern => pattern, StringComparer.Ordinal)
            .Where(group => group.Count() > 1)
            .Select(group => group.Key)
            .ToArray();

        Assert.Empty(duplicateRoutes);
        Assert.Contains("/api/v1/creator/courses", getRoutes);
        Assert.Contains("/api/v1/creator/referral-codes", getRoutes);
        var creatorReferralListEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/creator/referral-codes"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("GET") == true);
        Assert.NotNull(creatorReferralListEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        var learnerEnrollmentListEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/learning/creator-enrollments"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("GET") == true);
        Assert.NotNull(learnerEnrollmentListEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        var learnerProgressEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/learning/creator-enrollments/{enrollmentId:guid}/progress"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("GET") == true);
        Assert.NotNull(learnerProgressEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        Assert.Contains("/api/v1/creator/courses/{courseId:guid}/price", getRoutes);
        Assert.Contains("/api/v1/creator/catalog/courses", getRoutes);
        Assert.Contains("/api/v1/learning/creator-enrollments", getRoutes);
        Assert.Contains("/api/v1/learning/creator-enrollments/{enrollmentId:guid}/progress", getRoutes);
        Assert.Contains(
            "/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts",
            getRoutes);
        var learnerAssessmentAttemptsGetEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("GET") == true);
        Assert.NotNull(learnerAssessmentAttemptsGetEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        var postRoutes = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Where(endpoint => endpoint.Metadata
                .GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("POST") == true)
            .Select(endpoint => endpoint.RoutePattern.RawText)
            .ToArray();
        Assert.Contains(
            "/api/v1/learning/creator-enrollments/{enrollmentId:guid}/lessons/{lessonId}/complete",
            postRoutes);
        var learnerLessonCompletionEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/learning/creator-enrollments/{enrollmentId:guid}/lessons/{lessonId}/complete"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("POST") == true);
        Assert.NotNull(learnerLessonCompletionEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        Assert.Contains(
            "/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts",
            postRoutes);
        var learnerAssessmentAttemptsPostEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/learning/creator/{slug}/courses/{courseId:guid}/assessments/{assessmentId}/attempts"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("POST") == true);
        Assert.NotNull(learnerAssessmentAttemptsPostEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        var referralPostEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/referrals/attribute"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("POST") == true);
        Assert.NotNull(referralPostEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        var creatorReferralCreateEndpoint = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Single(endpoint => endpoint.RoutePattern.RawText == "/api/v1/creator/referral-codes"
                && endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods.Contains("POST") == true);
        Assert.NotNull(creatorReferralCreateEndpoint.Metadata.GetMetadata<IAuthorizeData>());
        Assert.Equal("creator-referral-management",
            creatorReferralCreateEndpoint.Metadata.GetMetadata<EnableRateLimitingAttribute>()?.PolicyName);
        Assert.Equal("referral-attribution",
            referralPostEndpoint.Metadata.GetMetadata<EnableRateLimitingAttribute>()?.PolicyName);
    }
}
