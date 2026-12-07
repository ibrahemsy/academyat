using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public sealed record RunSubscriptionExpiryRequest(int BatchSize = 100);

public sealed record UpsertPlatformEntitlementRequest(
    string? Key,
    bool Enabled,
    long? Quota,
    JsonObject? Metadata);

public static class PlatformSubscriptionAdminEndpoints
{
    public static void MapPlatformSubscriptionAdminEndpoints(this WebApplication app)
    {
        app.MapGet("/api/v1/admin/billing/plans/{planId:guid}/entitlements", async (
            Guid planId,
            PlatformSubscriptionAdminStore store,
            CancellationToken ct) =>
        {
            var (items, error) = await store.ListForPlanAsync(planId, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: "subscription_entitlements_unavailable");
            if (error is not null) return Results.BadRequest(new { code = error });
            return Results.Ok(new { items });
        }).RequireAuthorization("SuperAdmin");

        app.MapPut("/api/v1/admin/billing/plans/{planId:guid}/entitlements", async (
            Guid planId,
            UpsertPlatformEntitlementRequest request,
            ClaimsPrincipal principal,
            PlatformSubscriptionAdminStore store,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var actor = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(actor, out var actorId)) return Results.Unauthorized();

            var (item, error) = await store.UpsertAsync(
                planId, request.Key, request.Enabled, request.Quota, request.Metadata, ct);
            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: "subscription_entitlements_unavailable")
                    : Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                actorId, null, "billing.plan_entitlement_upserted",
                "platform_subscription_entitlement", item!.Id.ToString(),
                new JsonObject
                {
                    ["planId"] = planId.ToString(),
                    ["key"] = item.Key,
                    ["enabled"] = item.Enabled,
                    ["quota"] = item.Quota
                }, ct);

            return Results.Ok(item);
        }).RequireAuthorization("SuperAdmin");


        app.MapPost("/api/v1/admin/billing/subscriptions/expire", async (
            RunSubscriptionExpiryRequest request,
            ClaimsPrincipal principal,
            PlatformSubscriptionStore subscriptions,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var actor = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(actor, out var actorId)) return Results.Unauthorized();

            var result = await subscriptions.ExpireDueAsync(request.BatchSize, ct);
            if (result.Error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: "subscription_expiry_unavailable");
            if (result.Error is not null)
                return Results.BadRequest(new { code = result.Error });

            await identity.RecordAuditEventAsync(
                actorId, null, "billing.subscription_expiry_sweep",
                "platform_subscription", null,
                new JsonObject
                {
                    ["expiredSubscriptions"] = result.ExpiredSubscriptions,
                    ["expiredCheckoutIntents"] = result.ExpiredCheckoutIntents,
                    ["batchSize"] = request.BatchSize
                }, ct);

            return Results.Ok(new
            {
                expiredSubscriptions = result.ExpiredSubscriptions,
                expiredCheckoutIntents = result.ExpiredCheckoutIntents
            });
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/billing/subscriptions", async (
            PlatformSubscriptionAdminStore store,
            string? status,
            string? provider,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            var requestedPage = page ?? 1;
            var requestedPageSize = pageSize ?? 25;
            var normalizedStatus = string.IsNullOrWhiteSpace(status)
                ? null : status.Trim().ToLowerInvariant();
            var normalizedProvider = string.IsNullOrWhiteSpace(provider)
                ? null : provider.Trim().ToLowerInvariant();

            var (items, error) = await store.ListSubscriptionsAsync(
                normalizedStatus, normalizedProvider,
                requestedPage, requestedPageSize, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: "admin_subscriptions_unavailable");
            if (error is not null)
                return Results.BadRequest(new { code = error });

            return Results.Ok(new
            {
                items,
                page = requestedPage,
                pageSize = requestedPageSize,
                hasMore = items.Count == requestedPageSize
            });
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/billing/entitlement-usage", async (
            PlatformSubscriptionAdminStore store,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            var requestedPage = page ?? 1;
            var requestedPageSize = pageSize ?? 25;
            var (items, error) = await store.ListEntitlementUsageAsync(
                requestedPage, requestedPageSize, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: "admin_entitlement_usage_unavailable");
            if (error is not null)
                return Results.BadRequest(new { code = error });

            return Results.Ok(new
            {
                items,
                page = requestedPage,
                pageSize = requestedPageSize,
                hasMore = items.Count == requestedPageSize
            });
        }).RequireAuthorization("SuperAdmin");
    }
}
