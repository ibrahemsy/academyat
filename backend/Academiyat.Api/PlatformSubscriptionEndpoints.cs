using System.Security.Claims;

namespace Academiyat.Api;

public sealed record SetSubscriptionCancellationRequest(bool CancelAtPeriodEnd);

public static class PlatformSubscriptionEndpoints
{
    public static void MapPlatformSubscriptionEndpoints(this WebApplication app)
    {
        app.MapGet("/api/v1/account/subscription", async (
            ClaimsPrincipal principal,
            PlatformSubscriptionStore subscriptions,
            CancellationToken ct) =>
        {
            var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(subject, out var userId))
                return Results.Unauthorized();

            if (!subscriptions.IsAvailable)
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_service_unavailable");

            var (subscription, error) =
                await subscriptions.GetCurrentForUserAsync(userId, ct);
            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_service_unavailable");
            if (error is not null)
                return Results.BadRequest(new { code = error });

            return Results.Ok(new
            {
                hasSubscription = subscription is not null,
                subscription
            });
        }).RequireAuthorization();

        app.MapGet("/api/v1/account/subscription/history", async (
            ClaimsPrincipal principal,
            PlatformSubscriptionStore subscriptions,
            int? page,
            int? pageSize,
            CancellationToken ct) =>
        {
            var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(subject, out var userId))
                return Results.Unauthorized();

            var requestedPage = page ?? 1;
            var requestedPageSize = pageSize ?? 20;
            var (items, error) = await subscriptions.GetHistoryForUserAsync(
                userId, requestedPage, requestedPageSize, ct);
            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_history_unavailable");
            if (error is not null)
                return Results.BadRequest(new { code = error });

            return Results.Ok(new
            {
                items,
                page = requestedPage,
                pageSize = requestedPageSize,
                hasMore = items.Count == requestedPageSize
            });
        }).RequireAuthorization();

        app.MapPut("/api/v1/account/subscription/cancellation", async (
            SetSubscriptionCancellationRequest request,
            ClaimsPrincipal principal,
            PlatformSubscriptionStore subscriptions,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(subject, out var userId))
                return Results.Unauthorized();

            var (updated, error) = await subscriptions.SetCancelAtPeriodEndAsync(
                userId, request.CancelAtPeriodEnd, ct);
            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_service_unavailable");
            if (error is not null)
                return Results.Conflict(new { code = error });
            if (!updated)
                return Results.Conflict(new { code = "active_subscription_not_found" });

            await identity.RecordAuditEventAsync(
                userId, null,
                request.CancelAtPeriodEnd
                    ? "subscription.cancellation_scheduled"
                    : "subscription.cancellation_revoked",
                "platform_user_subscription", userId.ToString(),
                new System.Text.Json.Nodes.JsonObject
                {
                    ["cancelAtPeriodEnd"] = request.CancelAtPeriodEnd
                }, ct);

            return Results.Ok(new { cancelAtPeriodEnd = request.CancelAtPeriodEnd });
        }).RequireAuthorization();
    }
}
