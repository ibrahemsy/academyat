using System.Security.Claims;
using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class CreatorLearningCollectionsEndpoints
{
    public static void MapCreatorLearningCollectionsEndpoints(this WebApplication app)
    {
        app.MapPost("/api/v1/creator/playlists", async (
            CreateCreatorPlaylistRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var (playlist, error) = await collections.CreatePlaylistAsync(
                userId.Value, request.Title ?? "", request.Description,
                request.SourceUrl ?? "", ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "creator_workspace_required" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_created", "creator_playlist",
                playlist!.Id.ToString(), new JsonObject { ["verificationStatus"] = playlist.VerificationStatus }, ct);
            return Results.Created($"/api/v1/creator/playlists/{playlist.Id}", playlist);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/playlists", async (
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await collections.ListOwnedPlaylistsAsync(userId.Value, ct));
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/playlists/{playlistId:guid}/items", async (
            Guid playlistId,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await collections.ListOwnedItemsAsync(userId.Value, playlistId, ct));
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/playlists/{playlistId:guid}/import", async (
            Guid playlistId,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CreatorWorkspaceStore creator,
            CreatorYouTubeApiClient youtube,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
            if (!collections.IsAvailable || !creator.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");

            var playlist = (await collections.ListOwnedPlaylistsAsync(userId.Value, ct))
                .FirstOrDefault(item => item.Id == playlistId);
            if (playlist is null) return Results.NotFound(new { code = "playlist_not_found" });
            if (playlist.Status != "draft")
                return Results.Conflict(new { code = "playlist_locked" });

            var (ownerChannelId, ownerError) = await youtube.GetPublicPlaylistOwnerChannelIdAsync(
                playlist.SourcePlaylistId, ct);
            if (ownerError is not null)
            {
                var ownerStatus = ownerError switch
                {
                    "youtube_import_not_configured" or "youtube_api_unavailable"
                        or "youtube_api_timeout" => 503,
                    "youtube_playlist_not_found" => 404,
                    "youtube_api_access_denied" => 422,
                    _ => 400
                };
                return Results.Problem(statusCode: ownerStatus, title: ownerError);
            }

            if (!creator.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var verifiedChannels = await creator.ListVerifiedYouTubeChannelIdsAsync(userId.Value, ct);
            if (!verifiedChannels.Contains(ownerChannelId!, StringComparer.Ordinal))
                return Results.Conflict(new
                {
                    code = verifiedChannels.Count == 0
                        ? "verified_youtube_channel_required"
                        : "playlist_must_belong_to_verified_channel"
                });

            var (videos, importError) = await youtube.GetPublicPlaylistVideosAsync(
                playlist.SourcePlaylistId, ct);
            if (importError is not null)
            {
                var status = importError switch
                {
                    "youtube_import_not_configured" or "youtube_api_unavailable"
                        or "youtube_api_timeout" => 503,
                    "youtube_playlist_not_found" => 404,
                    "youtube_api_access_denied" => 422,
                    _ => 400
                };
                return Results.Problem(statusCode: status, title: importError);
            }

            var imported = 0;
            var skipped = 0;
            foreach (var video in videos!)
            {
                var (item, error) = await collections.AddItemAsync(
                    userId.Value, playlistId,
                    $"https://www.youtube.com/watch?v={Uri.EscapeDataString(video.VideoId)}",
                    video.Title, video.Description, ct);
                if (error == "video_already_added")
                {
                    skipped++;
                    continue;
                }
                if (error is not null)
                    return Results.Problem(
                        statusCode: error == "database_unavailable" ? 503 : 409,
                        title: error,
                        extensions: new Dictionary<string, object?>
                        {
                            ["importedCount"] = imported,
                            ["skippedCount"] = skipped
                        });
                if (item is not null) imported++;
            }

            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_imported", "creator_playlist",
                playlistId.ToString(), new JsonObject
                {
                    ["importedCount"] = imported,
                    ["skippedCount"] = skipped
                }, ct);
            return Results.Ok(new { playlistId, importedCount = imported, skippedCount = skipped });
        }).RequireAuthorization().RequireRateLimiting("external-api");

        app.MapPost("/api/v1/creator/playlists/{playlistId:guid}/items", async (
            Guid playlistId,
            AddCreatorPlaylistItemRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var (item, error) = await collections.AddItemAsync(
                userId.Value, playlistId, request.VideoUrl ?? "",
                request.Title ?? "", request.Description, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "playlist_not_found" => Results.NotFound(new { code = error }),
                    "playlist_locked" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_item_added", "creator_playlist_item",
                item!.Id.ToString(), new JsonObject { ["playlistId"] = playlistId.ToString(), ["videoId"] = item.ExternalVideoId }, ct);
            return Results.Created(
                $"/api/v1/creator/playlists/{playlistId}/items/{item.Id}", item);
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/playlists/{playlistId:guid}/items/order", async (
            Guid playlistId,
            ReorderCreatorPlaylistItemsRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var error = await collections.ReorderItemsAsync(
                userId.Value, playlistId, request.ItemIds ?? Array.Empty<Guid>(), ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "playlist_not_found" => Results.NotFound(new { code = error }),
                    "playlist_locked" => Results.Conflict(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_reordered", "creator_playlist",
                playlistId.ToString(), new JsonObject { ["itemCount"] = request.ItemIds?.Length ?? 0 }, ct);
            return Results.NoContent();
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/playlists/{playlistId:guid}/submit", async (
            Guid playlistId,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var error = await collections.SubmitForReviewAsync(userId.Value, playlistId, ct);
            if (error is not null)
                return error == "database_unavailable"
                    ? Results.Problem(statusCode: 503, title: error)
                    : Results.Conflict(new { code = error });
            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_submitted", "creator_playlist",
                playlistId.ToString(), new JsonObject(), ct);
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapGet("/api/v1/admin/creator-playlists/submissions", async (
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            return Results.Ok(await collections.ListSubmittedPlaylistsAsync(ct));
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/admin/creator-playlists/{playlistId:guid}/items", async (
            Guid playlistId,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var items = await collections.ListSubmittedPlaylistItemsAsync(playlistId, ct);
            return items is null
                ? Results.NotFound(new { code = "submitted_playlist_not_found" })
                : Results.Ok(items);
        }).RequireAuthorization("SuperAdmin");

        app.MapPost("/api/v1/admin/creator-playlists/{playlistId:guid}/review", async (
            Guid playlistId,
            ReviewCreatorPlaylistRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            IdentityStore identity,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var status = request.Status ?? "";
            var error = await collections.ReviewPlaylistAsync(playlistId, status, ct);
            if (error is not null)
                return error switch
                {
                    "database_unavailable" => Results.Problem(statusCode: 503, title: error),
                    "submitted_playlist_not_found" => Results.NotFound(new { code = error }),
                    _ => Results.BadRequest(new { code = error })
                };

            await identity.RecordAuditEventAsync(
                userId, null, "creator.playlist_reviewed", "creator_playlist",
                playlistId.ToString(), new JsonObject { ["status"] = status }, ct);
            return Results.Ok(new
            {
                playlistId,
                status,
                verificationStatus = status == "published" ? "verified" : "rejected"
            });
        }).RequireAuthorization("SuperAdmin");

        app.MapGet("/api/v1/creator/{slug}/playlists/{playlistId:guid}", async (
            string slug,
            Guid playlistId,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            if (!collections.IsAvailable)
                return Results.Problem(statusCode: 503, title: "database_unavailable");
            var playlist = await collections.GetPublishedPlaylistAsync(slug, playlistId, ct);
            return playlist is null ? Results.NotFound() : Results.Ok(playlist);
        });
    }

    private static Guid? ActorId(ClaimsPrincipal principal)
    {
        var value = principal.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(value, out var id) ? id : null;
    }
}

public sealed record CreateCreatorPlaylistRequest(
    string? Title,
    string? Description,
    string? SourceUrl);

public sealed record AddCreatorPlaylistItemRequest(
    string? VideoUrl,
    string? Title,
    string? Description);

public sealed record ReorderCreatorPlaylistItemsRequest(Guid[]? ItemIds);

public sealed record ReviewCreatorPlaylistRequest(string? Status);
