using System.Security.Claims;

namespace Academiyat.Api;

public static class CreatorLearningCollectionsEndpoints
{
    public static void MapCreatorLearningCollectionsEndpoints(this WebApplication app)
    {
        app.MapPost("/api/v1/creator/playlists", async (
            CreateCreatorPlaylistRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (playlist, error) = await collections.CreatePlaylistAsync(
                userId.Value, request.Title ?? "", request.Description,
                request.SourceUrl ?? "", ct);
            if (error is not null)
                return error == "creator_workspace_required"
                    ? Results.Conflict(new { code = error })
                    : Results.BadRequest(new { code = error });

            return Results.Created($"/api/v1/creator/playlists/{playlist!.Id}", playlist);
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/playlists", async (
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();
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
            return Results.Ok(await collections.ListOwnedItemsAsync(userId.Value, playlistId, ct));
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/playlists/{playlistId:guid}/items", async (
            Guid playlistId,
            AddCreatorPlaylistItemRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var (item, error) = await collections.AddItemAsync(
                userId.Value, playlistId, request.VideoUrl ?? "",
                request.Title ?? "", request.Description, ct);
            if (error is not null)
                return error == "playlist_not_found"
                    ? Results.NotFound(new { code = error })
                    : error == "playlist_locked"
                        ? Results.Conflict(new { code = error })
                        : Results.BadRequest(new { code = error });

            return Results.Created(
                $"/api/v1/creator/playlists/{playlistId}/items/{item!.Id}", item);
        }).RequireAuthorization();

        app.MapPut("/api/v1/creator/playlists/{playlistId:guid}/items/order", async (
            Guid playlistId,
            ReorderCreatorPlaylistItemsRequest request,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var error = await collections.ReorderItemsAsync(
                userId.Value, playlistId, request.ItemIds ?? Array.Empty<Guid>(), ct);
            if (error is not null)
                return error == "playlist_not_found"
                    ? Results.NotFound(new { code = error })
                    : error == "playlist_locked"
                        ? Results.Conflict(new { code = error })
                        : Results.BadRequest(new { code = error });

            return Results.NoContent();
        }).RequireAuthorization();

        app.MapPost("/api/v1/creator/playlists/{playlistId:guid}/submit", async (
            Guid playlistId,
            ClaimsPrincipal principal,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
            var userId = ActorId(principal);
            if (userId is null) return Results.Unauthorized();

            var error = await collections.SubmitForReviewAsync(userId.Value, playlistId, ct);
            if (error is not null) return Results.Conflict(new { code = error });
            return Results.Ok(new { status = "submitted" });
        }).RequireAuthorization();

        app.MapGet("/api/v1/creator/{slug}/playlists/{playlistId:guid}", async (
            string slug,
            Guid playlistId,
            CreatorLearningCollectionsStore collections,
            CancellationToken ct) =>
        {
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
