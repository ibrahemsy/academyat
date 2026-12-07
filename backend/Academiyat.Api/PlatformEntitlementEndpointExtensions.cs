using System.Security.Claims;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;

namespace Academiyat.Api;

public static class PlatformEntitlementEndpointExtensions
{
    public static RouteHandlerBuilder RequirePlatformEntitlement(
        this RouteHandlerBuilder builder,
        string entitlementKey)
    {
        if (!PlatformSubscriptionAdminStore.TryNormalizeEntitlementKey(
                entitlementKey, out var normalizedKey))
            throw new ArgumentException("Invalid platform entitlement key.", nameof(entitlementKey));

        return builder.AddEndpointFilter(async (context, next) =>
        {
            var principal = context.HttpContext.User;
            var subject = principal.FindFirstValue(ClaimTypes.NameIdentifier);
            if (!Guid.TryParse(subject, out var userId))
                return Results.Unauthorized();

            var subscriptions = context.HttpContext.RequestServices
                .GetRequiredService<PlatformSubscriptionStore>();
            var (allowed, error) = await subscriptions.ConsumeEntitlementQuotaAsync(
                userId, normalizedKey, 1, context.HttpContext.RequestAborted);

            if (error == "database_unavailable")
                return Results.Problem(
                    statusCode: StatusCodes.Status503ServiceUnavailable,
                    title: "subscription_entitlement_service_unavailable");

            if (!allowed)
                return Results.Json(
                    new { code = error ?? "entitlement_denied" },
                    statusCode: StatusCodes.Status403Forbidden);

            try
            {
                var result = await next(context);
                if (result is IStatusCodeHttpResult { StatusCode: >= 400 })
                {
                    await subscriptions.ReleaseEntitlementQuotaAsync(
                        userId, normalizedKey!, 1, context.HttpContext.RequestAborted);
                }
                return result;
            }
            catch
            {
                await subscriptions.ReleaseEntitlementQuotaAsync(
                    userId, normalizedKey!, 1, CancellationToken.None);
                throw;
            }
        });
    }
}
