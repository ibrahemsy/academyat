using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class CreatorReferralEndpoints
{
    public static void MapCreatorReferralEndpoints(this WebApplication app)
    {
        app.MapGet("/api/v1/creator/referral-codes", async (
            ClaimsPrincipal principal, CreatorReferralStore referrals, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!referrals.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await referrals.ListAsync(userId.Value, ct));
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/referral-codes", async (
            CreateCreatorReferralCodeRequest request,
            ClaimsPrincipal principal, CreatorReferralStore referrals,
            IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var (code, error) = await referrals.CreateAsync(
                userId.Value, request.LandingPath, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "active_creator_workspace_required" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.referral_code_created", "creator_referral_code",
                code!.Id.ToString(), new JsonObject { ["landingPath"] = code.LandingPath }, ct);
            return Results.Created(
                $"/api/v1/creator/referral-codes/{code!.Id}",
                new
                {
                    code.Id,
                    code.Code,
                    code.LandingPath,
                    code.Status,
                    code.CreatedAt,
                    code.AttributionCount
                });
        }).RequireAuthorization().RequireRateLimiting("creator-referral-management");

        app.MapPut("/api/v1/creator/referral-codes/{codeId:guid}/status", async (
            Guid codeId, UpdateCreatorReferralCodeStatusRequest request,
            ClaimsPrincipal principal, CreatorReferralStore referrals,
            IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            var error = await referrals.UpdateStatusAsync(userId.Value, codeId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "referral_code_not_found_or_terminal" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.referral_code_status_changed",
                "creator_referral_code", codeId.ToString(),
                new JsonObject { ["status"] = status }, ct);
            return Results.Ok(new { codeId, status });
        }).RequireAuthorization().RequireRateLimiting("creator-referral-management");

        app.MapPost("/api/v1/referrals/attribute", async (
            AttributeCreatorReferralRequest request,
            ClaimsPrincipal principal, CreatorReferralStore referrals,
            CancellationToken ct) =>
        {
            var learnerId = ActorId(principal);
            if (learnerId is null) return Results.Unauthorized();
            var error = await referrals.AttributeFirstTouchAsync(
                learnerId.Value, request.Code ?? "", ct);
            if (error is null)
                return Results.Created("/api/v1/referrals/attribution",
                    new { status = "attributed", attributionModel = "first_touch" });
            if (error == "already_attributed")
                return Results.Ok(new { status = error, attributionModel = "first_touch" });
            return error == "database_unavailable"
                ? Results.Problem(statusCode: 503, title: error)
                : Results.BadRequest(new { code = error });
        }).RequireAuthorization().RequireRateLimiting("referral-attribution");
    }

    private static Guid? ActorId(ClaimsPrincipal principal)
    {
        var value = principal.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var id) ? id : null;
    }
}

public sealed record CreateCreatorReferralCodeRequest(string? LandingPath);
public sealed record UpdateCreatorReferralCodeStatusRequest(string? Status);
public sealed record AttributeCreatorReferralRequest(string? Code);
