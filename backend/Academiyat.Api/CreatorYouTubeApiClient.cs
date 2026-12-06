using System.Net;
using System.Text.Json;

namespace Academiyat.Api;

public sealed record ImportedYouTubeVideo(
    string VideoId,
    string Title,
    string Description);

public sealed class CreatorYouTubeApiClient
{
    private readonly HttpClient _http;
    private readonly IConfiguration _configuration;

    public CreatorYouTubeApiClient(HttpClient http, IConfiguration configuration)
    {
        _http = http;
        _configuration = configuration;
    }

    public async Task<(string? ChannelId, string? Error)> GetPublicPlaylistOwnerChannelIdAsync(
        string playlistId, CancellationToken ct)
    {
        var apiKey = _configuration["Google:YouTube:ApiKey"];
        if (string.IsNullOrWhiteSpace(apiKey))
            return (null, "youtube_import_not_configured");
        if (playlistId.Length is < 1 or > 128
            || !playlistId.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
            return (null, "invalid_youtube_playlist_id");

        var uri = new UriBuilder("https://www.googleapis.com/youtube/v3/playlists")
        {
            Query = $"part=snippet&id={Uri.EscapeDataString(playlistId)}"
        };
        using var request = new HttpRequestMessage(HttpMethod.Get, uri.Uri);
        request.Headers.TryAddWithoutValidation("X-Goog-Api-Key", apiKey);
        HttpResponseMessage response;
        try
        {
            response = await _http.SendAsync(request, ct);
        }
        catch (HttpRequestException)
        {
            return (null, "youtube_api_unavailable");
        }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested)
        {
            return (null, "youtube_api_timeout");
        }

        using (response)
        {
            if (response.StatusCode == HttpStatusCode.Forbidden)
                return (null, "youtube_api_access_denied");
            if (!response.IsSuccessStatusCode)
                return (null, response.StatusCode == HttpStatusCode.NotFound
                    ? "youtube_playlist_not_found"
                    : "youtube_api_unavailable");
            try
            {
                await using var stream = await response.Content.ReadAsStreamAsync(ct);
                using var document = await JsonDocument.ParseAsync(stream, cancellationToken: ct);
                if (!document.RootElement.TryGetProperty("items", out var items)
                    || items.ValueKind != JsonValueKind.Array
                    || items.GetArrayLength() == 0)
                    return (null, "youtube_playlist_not_found");
                var first = items[0];
                if (first.ValueKind != JsonValueKind.Object
                    || !first.TryGetProperty("snippet", out var snippet)
                    || snippet.ValueKind != JsonValueKind.Object
                    || !snippet.TryGetProperty("channelId", out var channelId)
                    || channelId.ValueKind != JsonValueKind.String)
                    return (null, "youtube_api_invalid_response");
                var value = channelId.GetString() ?? "";
                if (value.Length != 24 || !value.StartsWith("UC", StringComparison.Ordinal)
                    || !value.All(char.IsAsciiLetterOrDigit))
                    return (null, "youtube_api_invalid_response");
                return (value, null);
            }
            catch (JsonException)
            {
                return (null, "youtube_api_invalid_response");
            }
        }
    }

    public async Task<(IReadOnlyList<ImportedYouTubeVideo>? Videos, string? Error)> 
        GetPublicPlaylistVideosAsync(string playlistId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(_configuration["Google:YouTube:ApiKey"]))
            return (null, "youtube_import_not_configured");
        if (playlistId.Length is < 1 or > 128
            || !playlistId.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
            return (null, "invalid_youtube_playlist_id");

        var apiKey = _configuration["Google:YouTube:ApiKey"]!;
        var uri = new UriBuilder("https://www.googleapis.com/youtube/v3/playlistItems")
        {
            Query = $"part=snippet,contentDetails&maxResults=50&playlistId={Uri.EscapeDataString(playlistId)}"
        };
        using var request = new HttpRequestMessage(HttpMethod.Get, uri.Uri);
        request.Headers.TryAddWithoutValidation("X-Goog-Api-Key", apiKey);
        HttpResponseMessage response;
        try
        {
            response = await _http.SendAsync(request, ct);
        }
        catch (HttpRequestException)
        {
            return (null, "youtube_api_unavailable");
        }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested)
        {
            return (null, "youtube_api_timeout");
        }

        using (response)
        {
            if (response.StatusCode == HttpStatusCode.NotFound)
                return (null, "youtube_playlist_not_found");
            if (response.StatusCode == HttpStatusCode.Forbidden)
                return (null, "youtube_api_access_denied");
            if (!response.IsSuccessStatusCode)
                return (null, "youtube_api_unavailable");

            try
            {
                await using var stream = await response.Content.ReadAsStreamAsync(ct);
                using var document = await JsonDocument.ParseAsync(stream, cancellationToken: ct);
                if (!document.RootElement.TryGetProperty("items", out var items)
                    || items.ValueKind != JsonValueKind.Array)
                    return (null, "youtube_api_invalid_response");

                var videos = new List<ImportedYouTubeVideo>();
                foreach (var item in items.EnumerateArray())
                {
                    if (item.ValueKind != JsonValueKind.Object
                        || !item.TryGetProperty("snippet", out var snippet)
                        || snippet.ValueKind != JsonValueKind.Object
                        || !snippet.TryGetProperty("resourceId", out var resource)
                        || resource.ValueKind != JsonValueKind.Object
                        || !resource.TryGetProperty("videoId", out var videoIdElement)
                        || videoIdElement.ValueKind != JsonValueKind.String)
                        continue;

                    var videoId = videoIdElement.GetString() ?? "";
                    if (videoId.Length != 11
                        || !videoId.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
                        continue;

                    var title = snippet.TryGetProperty("title", out var titleElement)
                        && titleElement.ValueKind == JsonValueKind.String
                        ? titleElement.GetString()?.Trim() ?? ""
                        : "";
                    if (string.IsNullOrWhiteSpace(title)) continue;
                    if (title.Length > 200) title = title[..200];

                    var description = snippet.TryGetProperty("description", out var descriptionElement)
                        && descriptionElement.ValueKind == JsonValueKind.String
                        ? descriptionElement.GetString()?.Trim() ?? ""
                        : "";
                    if (description.Length > 4000) description = description[..4000];

                    videos.Add(new ImportedYouTubeVideo(videoId, title, description));
                    if (videos.Count == 50) break;
                }
                return (videos, null);
            }
            catch (JsonException)
            {
                return (null, "youtube_api_invalid_response");
            }
        }
    }
}
