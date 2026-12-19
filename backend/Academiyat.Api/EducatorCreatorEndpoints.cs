using System.Security.Claims;
using System.Text.Json.Nodes;
using Microsoft.AspNetCore.Mvc;

namespace Academiyat.Api;

public static class EducatorCreatorEndpoints
{
    public static void MapEducatorProfileEndpoints(this WebApplication app)
    {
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

            if (error is not null) return ToEducatorStoreError(error);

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

        app.MapGet("/api/v1/admin/educators/review-queue", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            if (!educator.IsAvailable)
                return Results.Problem(title: "Educator database is not configured", statusCode: 503);
            return Results.Ok(await educator.ListPendingProfilesAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educators/{educatorUserId:guid}/review", async (
            Guid educatorUserId, ReviewEducatorProfileRequest request,
            ClaimsPrincipal principal, EducatorStore educator, IdentityStore identity,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)) return Results.Forbid();
            if (!educator.IsAvailable)
                return Results.Problem(title: "Educator database is not configured", statusCode: 503);
            var error = await educator.ReviewProfileAsync(
                educatorUserId, reviewerId.Value, request.Decision, request.Notes, ct);
            if (error is not null)
                return error switch
                {
                    "profile_not_found" => Results.NotFound(new { code = error }),
                    "profile_not_awaiting_review" or "educator_cannot_review_own_profile" =>
                        Results.Conflict(new { code = error }),
                    "review_rejection_reason_required" or "review_notes_too_long" or "invalid_review_decision" =>
                        Results.BadRequest(new { code = error }),
                    "database_unavailable" => Results.Problem(title: "Educator database is not configured", statusCode: 503),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(
                reviewerId, null,
                request.Decision == "approve" ? "educator.profile_approved" : "educator.profile_rejected",
                "educator_profile", educatorUserId.ToString("D"),
                new JsonObject { ["decision"] = request.Decision, ["notes"] = request.Notes?.Trim() }, ct);
            return Results.Ok(new {
                userId = educatorUserId,
                status = request.Decision == "approve" ? "published" : "rejected"
            });
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/educator/profile/submit", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var error = await educator.SubmitForReviewAsync(userId.Value, ct);
            if (error is not null) return ToEducatorStoreError(error);
            await identity.RecordAuditEventAsync(
                userId, null, "educator.profile_submitted", "educator_profile",
                userId.Value.ToString(), new JsonObject(), ct);
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapPost("/api/v1/educator/credentials/evidence", async (
            IFormFile file, ClaimsPrincipal principal, EducatorStore educator,
            PrivateMediaStore media, IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!educator.IsAvailable)
                return Results.Problem(title: "Educator database is not configured", statusCode: 503);
            if (file is null || file.Length <= 0 || file.Length > 50L * 1024 * 1024
                || !string.Equals(Path.GetExtension(file.FileName), ".pdf", StringComparison.OrdinalIgnoreCase)
                || !string.Equals(file.ContentType, "application/pdf", StringComparison.OrdinalIgnoreCase))
                return Results.BadRequest(new { code = "invalid_evidence_pdf" });

            var assetId = Guid.NewGuid();
            var storageFolder = $"educator-{userId.Value:D}";
            StoredMediaFile stored;
            try
            {
                stored = await media.SaveAsync(file, storageFolder, assetId, ".pdf", ct);
            }
            catch (InvalidOperationException)
            {
                return Results.BadRequest(new { code = "invalid_evidence_pdf" });
            }
            catch (IOException)
            {
                return Results.Problem(title: "Private evidence storage is unavailable", statusCode: 503);
            }

            if (!await media.HasValidSignatureAsync(stored.StorageKey, ".pdf", ct))
            {
                await media.DeleteAsync(stored.StorageKey);
                return Results.BadRequest(new { code = "evidence_pdf_signature_mismatch" });
            }
            var registered = await educator.RegisterCredentialEvidenceAsync(
                assetId, userId.Value, stored.StorageKey, stored.SizeBytes, stored.Sha256, ct);
            if (!registered)
            {
                await media.DeleteAsync(stored.StorageKey);
                return Results.Problem(title: "Evidence could not be registered", statusCode: 503);
            }
            await identity.RecordAuditEventAsync(userId, null, "educator.credential_evidence_uploaded",
                "educator_evidence_asset", assetId.ToString("D"),
                new JsonObject { ["sizeBytes"] = stored.SizeBytes, ["sha256"] = stored.Sha256 }, ct);
            return Results.Ok(new
            {
                evidenceStorageKey = stored.StorageKey,
                contentType = stored.ContentType,
                sizeBytes = stored.SizeBytes,
                sha256 = stored.Sha256
            });
        }).RequireAuthorization()
          .RequireRateLimiting("media-upload")
          .WithMetadata(new RequestSizeLimitAttribute(51L * 1024 * 1024))
          .DisableAntiforgery();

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

            if (error is not null) return ToEducatorStoreError(error);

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


        app.MapPost("/api/v1/educator/credentials/{credentialId:guid}/submit", async (
            Guid credentialId, ClaimsPrincipal principal, EducatorStore educator,
            IdentityStore identity, CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var error = await educator.SubmitCredentialForReviewAsync(userId.Value, credentialId, ct);
            if (error is not null)
                return error switch
                {
                    "credential_not_found" => Results.NotFound(new { code = error }),
                    "credential_not_submittable" => Results.Conflict(new { code = error }),
                    "database_unavailable" => Results.Problem(title: "Educator database is not configured", statusCode: 503),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(userId, null, "educator.credential_submitted",
                "educator_credential", credentialId.ToString("D"), new JsonObject(), ct);
            return Results.Ok(new { id = credentialId, status = "pending_review" });
        }).RequireAuthorization();

        app.MapGet("/api/v1/admin/educators/credentials/{credentialId:guid}/evidence", async (
            Guid credentialId, EducatorStore educator, PrivateMediaStore media, HttpContext context,
            CancellationToken ct) =>
        {
            var storageKey = await educator.GetCredentialEvidenceStorageKeyAsync(credentialId, ct);
            if (storageKey is null) return Results.NotFound();
            var stream = media.OpenRead(storageKey);
            if (stream is null) return Results.NotFound();
            context.Response.Headers["Cache-Control"] = "private, no-store";
            context.Response.Headers["Pragma"] = "no-cache";
            context.Response.Headers["X-Content-Type-Options"] = "nosniff";
            context.Response.Headers["Content-Disposition"] = "inline";
            return Results.File(stream, "application/pdf", enableRangeProcessing: false);
        }).RequireAuthorization("SuperAdmin").RequireRateLimiting("media-access");

        app.MapGet("/api/v1/admin/educators/credentials/review-queue", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            if (!educator.IsAvailable)
                return Results.Problem(title: "Educator database is not configured", statusCode: 503);
            return Results.Ok(await educator.ListPendingCredentialsAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educators/credentials/{credentialId:guid}/review", async (
            Guid credentialId, ReviewEducatorCredentialRequest request,
            ClaimsPrincipal principal, EducatorStore educator, IdentityStore identity,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)) return Results.Forbid();
            var error = await educator.ReviewCredentialAsync(
                credentialId, reviewerId.Value, request.Decision, request.Notes, ct);
            if (error is not null)
                return error switch
                {
                    "credential_not_found" => Results.NotFound(new { code = error }),
                    "credential_not_awaiting_review" or "educator_cannot_review_own_credential" => Results.Conflict(new { code = error }),
                    "review_rejection_reason_required" or "review_notes_too_long" or "invalid_review_decision" => Results.BadRequest(new { code = error }),
                    "database_unavailable" => Results.Problem(title: "Educator database is not configured", statusCode: 503),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(reviewerId, null,
                request.Decision == "verify" ? "educator.credential_verified" : "educator.credential_rejected",
                "educator_credential", credentialId.ToString("D"),
                new JsonObject { ["decision"] = request.Decision, ["notes"] = request.Notes?.Trim() }, ct);
            return Results.Ok(new { id = credentialId, status = request.Decision == "verify" ? "verified" : "rejected" });
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/educators/affiliations/review-queue", async (
            EducatorStore educator, CancellationToken ct) =>
        {
            if (!educator.IsAvailable)
                return Results.Problem(title: "Educator database is not configured", statusCode: 503);
            return Results.Ok(await educator.ListPendingAffiliationsAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/educators/affiliations/{affiliationId:guid}/review", async (
            Guid affiliationId, ReviewEducatorAffiliationRequest request,
            ClaimsPrincipal principal, EducatorStore educator, IdentityStore identity,
            CancellationToken ct) =>
        {
            var reviewerId = ActorId(principal);
            if (reviewerId is null) return Results.Unauthorized();
            if (!await identity.IsActiveUserAsync(reviewerId.Value, ct)) return Results.Forbid();
            var error = await educator.ReviewAffiliationAsync(
                affiliationId, reviewerId.Value, request.Decision, ct);
            if (error is not null)
                return error switch
                {
                    "affiliation_not_found" => Results.NotFound(new { code = error }),
                    "affiliation_not_pending" or "educator_cannot_review_own_affiliation" => Results.Conflict(new { code = error }),
                    "invalid_review_decision" => Results.BadRequest(new { code = error }),
                    "database_unavailable" => Results.Problem(title: "Educator database is not configured", statusCode: 503),
                    _ => Results.BadRequest(new { code = error })
                };
            await identity.RecordAuditEventAsync(reviewerId, null,
                request.Decision == "approve" ? "educator.affiliation_approved" : "educator.affiliation_rejected",
                "educator_affiliation", affiliationId.ToString("D"),
                new JsonObject { ["decision"] = request.Decision }, ct);
            return Results.Ok(new { id = affiliationId, status = request.Decision == "approve" ? "active" : "rejected" });
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/educator/affiliations", async (
            RequestAffiliationRequest request,
            ClaimsPrincipal principal,
            EducatorStore educator,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (affiliation, error) = await educator.RequestAffiliationAsync(
                userId.Value, request.AcademyId ?? "", request.Role ?? "", ct);

            if (error is not null) return ToEducatorStoreError(error);

            await identity.RecordAuditEventAsync(
                userId, request.AcademyId, "educator.affiliation_requested", "educator_affiliation",
                affiliation!.Id.ToString(),
                new JsonObject { ["role"] = affiliation.Role, ["academyId"] = affiliation.AcademyId }, ct);

            return Results.Created($"/api/v1/educator/affiliations/{affiliation.Id}", affiliation);
        }).RequireAuthorization();

        app.MapGet("/api/v1/educator/affiliations", async (
            ClaimsPrincipal principal,
            EducatorStore educator,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            var list = await educator.ListAffiliationsAsync(userId.Value, ct);
            return Results.Ok(list);
        }).RequireAuthorization();


    }

    private static IResult ToEducatorStoreError(string error) => error == "database_unavailable"
        ? Results.Problem(title: "Educator database is not configured", statusCode: StatusCodes.Status503ServiceUnavailable)
        : Results.BadRequest(new { code = error });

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
        p.UpdatedAt,
        p.ReviewNotes,
        p.ReviewedAt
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

public sealed record ReviewEducatorProfileRequest(string Decision, string? Notes);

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

public sealed record ReviewEducatorCredentialRequest(string Decision, string? Notes);
public sealed record ReviewEducatorAffiliationRequest(string Decision);
