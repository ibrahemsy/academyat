using System.Net;
using System.Text.Json;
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


    [Fact]
    public async Task GetPublicPlaylistVideos_CapsImportAtFiftyVideos()
    {
        var payload = JsonSerializer.Serialize(new
        {
            items = Enumerable.Range(0, 60).Select(index => new
            {
                snippet = new
                {
                    title = $"Lesson {index}",
                    description = "Lesson description",
                    resourceId = new { videoId = $"video{index:D6}" }
                }
            })
        });
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(payload)
                }))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(error);
        Assert.Equal(50, videos!.Count);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_MapsForbiddenResponse()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.Forbidden)))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("youtube_api_access_denied", error);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_RejectsMalformedResponse()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("{ not-json")
                }))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("youtube_api_invalid_response", error);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_RejectsInvalidPlaylistIdBeforeCallingProvider()
    {
        var called = false;
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
            {
                called = true;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK));
            })),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "https://attacker.example/playlist", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("invalid_youtube_playlist_id", error);
        Assert.False(called);
    }

    [Fact]
    public async Task GetPublicPlaylistVideos_MapsProviderTimeout()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                throw new TaskCanceledException("provider timeout"))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (videos, error) = await client.GetPublicPlaylistVideosAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(videos);
        Assert.Equal("youtube_api_timeout", error);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_ReturnsYouTubeOwnerId()
    {
        var handler = new StubHandler((request, _) =>
        {
            Assert.EndsWith("/youtube/v3/playlists", request.RequestUri!.AbsolutePath);
            Assert.Contains("part=snippet", request.RequestUri.Query);
            Assert.Contains("id=PL1234567890", request.RequestUri.Query);
            Assert.DoesNotContain("key=", request.RequestUri.Query);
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


    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_RejectsInvalidPlaylistIdBeforeNetworkCall()
    {
        var called = false;
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
            {
                called = true;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK));
            })),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "https://attacker.example/list", CancellationToken.None);

        Assert.Null(channelId);
        Assert.Equal("invalid_youtube_playlist_id", error);
        Assert.False(called);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_RejectsMalformedChannelId()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("""
                        { "items": [{ "snippet": { "channelId": "not-a-channel" } }] }
                        """)
                }))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(channelId);
        Assert.Equal("youtube_api_invalid_response", error);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_MapsForbiddenResponse()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.Forbidden)))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(channelId);
        Assert.Equal("youtube_api_access_denied", error);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_MapsTimeout()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                throw new TaskCanceledException("provider timeout"))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(channelId);
        Assert.Equal("youtube_api_timeout", error);
    }


    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_RequiresConfiguredApiKey()
    {
        var called = false;
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
            {
                called = true;
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK));
            })),
            new ConfigurationBuilder().Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(channelId);
        Assert.Equal("youtube_import_not_configured", error);
        Assert.False(called);
    }

    [Fact]
    public async Task GetPublicPlaylistOwnerChannelId_MapsEmptyPlaylistToNotFound()
    {
        var client = new CreatorYouTubeApiClient(
            new HttpClient(new StubHandler((_, _) =>
                Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent("""{ "items": [] }""")
                }))),
            new ConfigurationBuilder().AddInMemoryCollection(
                new Dictionary<string, string?> { ["Google:YouTube:ApiKey"] = "test-api-key" }).Build());

        var (channelId, error) = await client.GetPublicPlaylistOwnerChannelIdAsync(
            "PL1234567890", CancellationToken.None);

        Assert.Null(channelId);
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
