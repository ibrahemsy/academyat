using System.Net;
using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorYouTubeApiClientTests
{
    [Fact]
    public async Task GetPublicPlaylistVideos_ParsesSafeVideoMetadata()
    {
        var handler = new StubHandler((request, _) =>
        {
            Assert.Contains("playlistId=PL1234567890", request.RequestUri!.Query);
            Assert.DoesNotContain("key=", request.RequestUri.Query);
            Assert.Equal("test-api-key", request.Headers.GetValues("X-Goog-Api-Key").Single());
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("""
                    {
                      "items": [
                        {
                          "snippet": {
                            "title": "Lesson 1",
                            "description": "Introduction",
                            "resourceId": { "videoId": "abcdefghijk" }
                          }
                        },
                        {
                          "snippet": {
                            "title": "Unavailable video",
                            "resourceId": { "videoId": "short" }
                          }
                        }
                      ]
                    }
                    """)
            });
        });
        var client = new CreatorYouTubeApiClient(
            new HttpClient(handler),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(error);
        var video = Assert.Single(videos!);
        Assert.Equal("abcdefghijk", video.VideoId);
        Assert.Equal("Lesson 1", video.Title);
        Assert.Equal("Introduction", video.Description);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_ReturnsYouTubeOwnerId()
    {
        var handler = new StubHandler((request, _) =>
        {
            Assert.EndsWith("/youtube/v3/playlists", request.RequestUri!.AbsolutePath);
            Assert.Equal("test-api-key", request.Headers.GetValues("X-Goog-Api-Key").Single());
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("""
                    {
                      "items": [
                        { "snippet": { "channelId": "UC1234567890123456789012" } }
                      ]
                    }
                    """)
            });
        });
        var client = new CreatorYouTubeApiClient(
            new HttpClient(handler),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(error);
        Assert.Equal("UC1234567890123456789012", channelId);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_RequiresConfiguredApiKey()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)))),
            new ConfigurationBuilder().Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("youtube_import_not_configured", error);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_MapsMissingPlaylist()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound)))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("youtube_playlist_not_found", error);
    }

    private sealed class StubHandler(
        Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> response)
        : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken) =>
            response(request, cancellationToken);
    }
}
