using Academiyat.Api;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Routing;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class PlatformSubscriptionEndpointRouteTests
{
    [Fact]
    public async Task Account_subscription_routes_require_authenticated_users()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapPlatformSubscriptionEndpoints();

        var endpoints = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .ToArray();

        foreach (var route in new[]
        {
            "/api/v1/account/subscription",
            "/api/v1/account/subscription/history"
        })
        {
            var endpoint = Assert.Single(endpoints.Where(candidate =>
                candidate.RoutePattern.RawText == route
                && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                    .HttpMethods.Contains("GET") == true));
            Assert.NotNull(endpoint.Metadata.GetMetadata<IAuthorizeData>());
        }

        var cancellationEndpoint = Assert.Single(endpoints.Where(candidate =>
            candidate.RoutePattern.RawText == "/api/v1/account/subscription/cancellation"
            && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                .HttpMethods.Contains("PUT") == true));
        Assert.NotNull(cancellationEndpoint.Metadata.GetMetadata<IAuthorizeData>());
    }

    [Fact]
    public async Task Subscription_admin_routes_require_super_admin_policy()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapPlatformSubscriptionAdminEndpoints();

        var endpoints = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .ToArray();

        var adminRoutes = new[]
        {
            ("/api/v1/admin/billing/plans/{planId:guid}/entitlements", "GET"),
            ("/api/v1/admin/billing/plans/{planId:guid}/entitlements", "PUT"),
            ("/api/v1/admin/billing/subscriptions", "GET"),
            ("/api/v1/admin/billing/subscriptions/expire", "POST"),
            ("/api/v1/admin/billing/entitlement-usage", "GET")
        };

        foreach (var (route, method) in adminRoutes)
        {
            var endpoint = Assert.Single(endpoints.Where(candidate =>
                candidate.RoutePattern.RawText == route
                && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                    .HttpMethods.Contains(method) == true));
            var authorization = Assert.Single(
                endpoint.Metadata.GetOrderedMetadata<IAuthorizeData>());
            Assert.Equal("SuperAdmin", authorization.Policy);
        }
    }

    [Fact]
    public async Task Platform_subscription_checkout_requires_authentication()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapMarketplaceBillingEndpoints();

        var endpoints = app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .ToArray();
        var endpoint = Assert.Single(endpoints.Where(candidate =>
            candidate.RoutePattern.RawText == "/api/v1/billing/subscriptions/checkout"
            && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                .HttpMethods.Contains("POST") == true));
        Assert.NotNull(endpoint.Metadata.GetMetadata<IAuthorizeData>());

        var plansEndpoint = Assert.Single(endpoints.Where(candidate =>
            candidate.RoutePattern.RawText == "/api/v1/billing/subscription-plans"
            && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                .HttpMethods.Contains("GET") == true));
        Assert.Null(plansEndpoint.Metadata.GetMetadata<IAuthorizeData>());
    }

    [Fact]
    public async Task Sandbox_webhook_uses_signature_verification_without_bearer_auth_requirement()
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            EnvironmentName = "Development"
        });
        await using var app = builder.Build();

        app.MapMarketplaceBillingEndpoints();

        var endpoint = Assert.Single(app.DataSources
            .SelectMany(source => source.Endpoints)
            .OfType<RouteEndpoint>()
            .Where(candidate =>
                candidate.RoutePattern.RawText == "/api/v1/billing/webhooks/sandbox"
                && candidate.Metadata.GetMetadata<HttpMethodMetadata>()?
                    .HttpMethods.Contains("POST") == true));

        Assert.Null(endpoint.Metadata.GetMetadata<IAuthorizeData>());
    }
}
