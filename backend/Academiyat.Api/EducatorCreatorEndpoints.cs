using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class EducatorCreatorEndpoints
{
    public static void MapEducatorCreatorEndpoints(this WebApplication app)
    {
        // ---------- Super-admin educator profile review ----------
        app.MapGet("/api/v1/admin/educator-profiles/submissions", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            if (!educator.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await educator.ListSubmittedProfilesAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educator-profiles/{educatorUserId:guid}/review", async (
            Guid educatorUserId, ReviewEducatorProfileRequest request,
            ClaimsPrincipal principal, EducatorStore educator,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            var error = await educator.ReviewProfileAsync(
                reviewerId.Value, educatorUserId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "submitted_educator_profile_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Ok(new { educatorUserId, status });
        }).RequireAuthorization("SuperAdmin");

        // ---------- Super-admin educator affiliation review ----------
        app.MapGet("/api/v1/admin/educator-affiliations/submissions", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            var (items, error) = await educator.ListPendingAffiliationsAsync(ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            return Results.Ok(items);
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educator-affiliations/{affiliationId:guid}/review", async (
            Guid affiliationId, ReviewEducatorAffiliationRequest request,
            ClaimsPrincipal principal, EducatorStore educator, CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            var error = await educator.ReviewAffiliationAsync(
                reviewerId.Value, affiliationId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "pending_affiliation_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Ok(new { affiliationId, status });
        }).RequireAuthorization("SuperAdmin");

        // ---------- Educator profile ----------
        app.MapPost("/api/v1/educator/profile", async (
            UpsertEducatorProfileRequest request,
            ClaimsPrincipal principal,
            EducatorStore educator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (profile, error) = await educator.UpsertProfileAsync(
                userId.Value,
                request.DisplayName ?? "",
                request.Biography ?? "",
                request.CountryCode,
                request.TimeZone,
                request.Languages ?? Array.Empty<string>(),
                request.TeachingModes ?? Array.Empty<string>(),
                request.ExperienceYears,
                request.PublicProfile,
                request.CategoryCodes ?? Array.Empty<string>(),
                ct);

            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "educator.profile_upserted", "educator_profile",
                userId.Value.ToString(), new JsonObject { ["status"] = profile!.Status }, ct);

            return Results.Ok(ToEducatorDto(profile));
        }).RequireAuthorization();

        app.MapGet("/api/v1/educator/profile", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var profile = await educator.GetProfileAsync(userId.Value, ct);
            if (profile is null) return Results.NotFound(new { code = "profile_not_found" });
            return Results.Ok(ToEducatorDto(profile));
        }).RequireAuthorization();

        app.MapGet("/api/v1/educator/categories", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            var categories = await educator.ListActiveCategoriesAsync(ct);
            return Results.Ok(categories);
        });

        app.MapPost("/api/v1/educator/profile/submit", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var error = await educator.SubmitForReviewAsync(userId.Value, ct);
            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.BadRequest(new { code = error });
            await identity.RecordAuditEventAsync(
                userId, null, "educator.profile_submitted", "educator_profile",
                userId.Value.ToString(), new JsonObject(), ct);
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapPost("/api/v1/educator/credentials", async (
            AddEducatorCredentialRequest request,
            ClaimsPrincipal principal,
            EducatorStore educator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (credential, error) = await educator.AddCredentialAsync(
                userId.Value,
                request.CredentialType ?? "",
                request.Title ?? "",
                request.IssuingOrganization ?? "",
                request.IssuingCountry,
                request.IssuedOn,
                request.ExpiresOn,
                request.EvidenceStorageKey,
                ct);

            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "educator.credential_added", "educator_credential",
                credential!.Id.ToString(), new JsonObject { ["type"] = credential.CredentialType }, ct);

            return Results.Created($"/api/v1/educator/credentials/{credential.Id}", credential);
        }).RequireAuthorization();

        app.MapGet("/api/v1/educator/credentials", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var list = await educator.ListCredentialsAsync(userId.Value, ct);
            return Results.Ok(list);
        }).RequireAuthorization();

        app.MapPost("/api/v1/educator/affiliations", async (
            RequestAffiliationRequest request,
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (affiliation, error) = await educator.RequestAffiliationAsync(
                userId.Value, request.AcademyId ?? "", request.Role ?? "", ct);

            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    _ => Results.BadRequest(new { code = error })
                };

            return Results.Created($"/api/v1/educator/affiliations/{affiliation!.Id}", affiliation);
        }).RequireAuthorization();

        app.MapGet("/api/v1/educator/affiliations", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var (items, error) = await educator.ListAffiliationsAsync(userId.Value, ct);
            if (error == "database_unavailable")
                return Results.Problem(statusCode: 503, title: error);
            if (error is not null)
                return Results.BadRequest(new { code = error });
            return Results.Ok(items);
        }).RequireAuthorization();

        app.MapDelete("/api/v1/educator/affiliations/{affiliationId:guid}", async (
            Guid affiliationId,
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var error = await educator.WithdrawAffiliationAsync(userId.Value, affiliationId, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "pending_affiliation_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.NoContent();
        }).RequireAuthorization();

        // ---------- Creator workspace ----------
        app.MapPost("/api/v1/creator/workspace", async (
            CreateCreatorWorkspaceRequest request,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (workspace, error) = await creator.CreateWorkspaceAsync(
                userId.Value,
                request.PublicSlug ?? "",
                request.CreatorTypes ?? Array.Empty<string>(),
                ct);

            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "creator.workspace_created", "creator_workspace",
                workspace!.Id.ToString(),
                new JsonObject { ["slug"] = workspace.PublicSlug }, ct);

            return Results.Created($"/api/v1/creator/workspace", ToWorkspaceDto(workspace));
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/workspace", async (
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var workspace = await creator.GetByUserIdAsync(userId.Value, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });
            return Results.Ok(ToWorkspaceDto(workspace));
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/{slug}", async (
            string slug,
            CreatorWorkspaceStore creator,
            CancellationToken ct) =>
        {
            var workspace = await creator.GetBySlugAsync(slug, ct);
            if (workspace is null) return Results.NotFound(new { code = "workspace_not_found" });
            // Public view: only active workspaces are returned by the store
            return Results.Ok(new
            {
                workspace.PublicSlug,
                workspace.Status,
                workspace.CreatorTypes,
                workspace.CreatedAt
            });
        });

        app.MapGet("/api/v1/creator/{slug}/educator-profile", async (
            string slug,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            if (!educator.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");

            var profile = await educator.GetPublicProfileByCreatorSlugAsync(slug, ct);
            if (profile is null)
                return Results.NotFound(new { code = "public_educator_profile_not_found" });

            // Explicit allow-list DTO excludes credentials, evidence keys and private notes.
            return Results.Ok(profile);
        });

        app.MapPost("/api/v1/creator/channels/youtube", async (
            LinkYouTubeChannelRequest request,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (channel, error) = await creator.LinkYouTubeChannelAsync(
                userId.Value,
                request.ExternalChannelId ?? "",
                request.ChannelTitle ?? "",
                request.ChannelUrl ?? "",
                ct);

            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.BadRequest(new { code = error });

            await identity.RecordAuditEventAsync(
                userId, null, "creator.youtube_channel_linked", "creator_external_channel",
                channel!.Id.ToString(),
                new JsonObject { ["externalChannelId"] = channel.ExternalChannelId }, ct);

            return Results.Created($"/api/v1/creator/channels/{channel.Id}", channel);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/channels", async (
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var list = await creator.ListChannelsAsync(userId.Value, ct);
            return Results.Ok(list);
        }).RequireAuthorization();

        // ---------- Super-admin YouTube channel verification ----------
        app.MapGet("/api/v1/admin/creator-youtube-channels/submissions", async (
            CreatorWorkspaceStore creator,
            CancellationToken ct) =>
        {
            return Results.Ok(await creator.ListPendingChannelsAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/creator-youtube-channels/{channelId:guid}/review", async (
            Guid channelId,
            ReviewCreatorChannelRequest request,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            var error = await creator.ReviewChannelAsync(
                reviewerId.Value, channelId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "pending_channel_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Ok(new { channelId, verificationStatus = status });
        }).RequireAuthorization("SuperAdmin");

        // ---------- Super-admin creator workspace review ----------
        app.MapGet("/api/v1/admin/creator-workspaces/submissions", async (
            CreatorWorkspaceStore creator,
            CancellationToken ct) =>
        {
            return Results.Ok(await creator.ListPendingReviewAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/creator-workspaces/{workspaceId:guid}/review", async (
            Guid workspaceId,
            ReviewCreatorWorkspaceRequest request,
            ClaimsPrincipal principal,
            CreatorWorkspaceStore creator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            var status = request.Status ?? "";
            if (status is not ("active" or "suspended"))
                return Results.BadRequest(new { code = "invalid_review_status" });
            var error = await creator.ReviewWorkspaceAsync(
                reviewerId.Value, workspaceId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "pending_workspace_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };
            return Results.Ok(new { workspaceId, status });
        }).RequireAuthorization("SuperAdmin");
    }

    private static Guid? ActorId(ClaimsPrincipal principal)
    {
        var value = principal.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var id) ? id : null;
    }

    private static object ToEducatorDto(EducatorProfileRecord p) => new
    {
        p.UserId,
        p.DisplayName,
        p.Biography,
        p.CountryCode,
        p.TimeZone,
        p.Languages,
        p.TeachingModes,
        p.ExperienceYears,
        p.PublicProfile,
        p.Status,
        p.Categories,
        p.CreatedAt,
        p.UpdatedAt
    };

    private static object ToWorkspaceDto(CreatorWorkspaceRecord w) => new
    {
        w.Id,
        w.UserId,
        w.PublicSlug,
        w.Status,
        w.CreatorTypes,
        w.CreatedAt,
        w.UpdatedAt
    };
}

public sealed record UpsertEducatorProfileRequest(
    string? DisplayName,
    string? Biography,
    string? CountryCode,
    string? TimeZone,
    string[]? Languages,
    string[]? TeachingModes,
    short? ExperienceYears,
    bool PublicProfile,
    string[]? CategoryCodes);

public sealed record AddEducatorCredentialRequest(
    string? CredentialType,
    string? Title,
    string? IssuingOrganization,
    string? IssuingCountry,
    DateOnly? IssuedOn,
    DateOnly? ExpiresOn,
    string? EvidenceStorageKey);

public sealed record RequestAffiliationRequest(string? AcademyId, string? Role);

public sealed record CreateCreatorWorkspaceRequest(string? PublicSlug, string[]? CreatorTypes);

public sealed record LinkYouTubeChannelRequest(
    string? ExternalChannelId,
    string? ChannelTitle,
    string? ChannelUrl);

public sealed record ReviewCreatorWorkspaceRequest(string? Status);
public sealed record ReviewCreatorChannelRequest(string? Status);

public sealed record ReviewEducatorProfileRequest(string? Status);

public sealed record ReviewEducatorAffiliationRequest(string? Status);
