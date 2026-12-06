using Academiyat.Api;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Routing;
using Microsoft.AspNetCore.RateLimiting;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorLearningCollectionsEndpointRouteTests
{
    [Fact]
    public async Task Playlist_endpoints_register_unique_routes()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapCreatorLearningCollectionsEndpoints();

        var routes = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Select(endpoint => new
            {
                Pattern = endpoint.RoutePattern.RawText,
                Methods = endpoint.Metadata.GetMetadata<HttpMethodMetadata>()?.HttpMethods
                    ?? Array.Empty<string>(),
                RateLimitPolicy = endpoint.Metadata.GetMetadata<EnableRateLimitingAttribute>()?.PolicyName
            })
            .Where(endpoint => !string.IsNullOrWhiteSpace(endpoint.Pattern))
            .ToArray();

        var duplicates = routes
            .SelectMany(route => route.Methods.Select(method => (route.Pattern, method)))
            .GroupBy(route => (route.Pattern, route.method))
            .Where(group => group.Count() > 1)
            .ToArray();

        Assert.Empty(duplicates);
        Assert.Contains(routes, route =>
            route.Pattern == "/api/v1/creator/{slug}/playlists/{playlistId:guid}"
            && route.Methods.Contains("GET"));
        Assert.Contains(routes, route =>
            route.Pattern == "/api/v1/admin/creator-playlists/{playlistId:guid}/review"
            && route.Methods.Contains("POST"));
        Assert.Contains(routes, route =>
            route.Pattern == "/api/v1/creator/playlists/{playlistId:guid}/import"
            && route.Methods.Contains("POST"));
        Assert.Contains(routes, route =>
            route.Pattern == "/api/v1/creator/playlists/{playlistId:guid}/import"
            && route.RateLimitPolicy == "external-api");
    }
}
