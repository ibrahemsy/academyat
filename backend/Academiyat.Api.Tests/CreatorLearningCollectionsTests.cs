using Academiyat.Api;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorLearningCollectionsTests
{
    [Theory]
    [InlineData("https://www.youtube.com/playlist?list=PL1234567890", "PL1234567890")]
    [InlineData("https://youtube.com/playlist?list=PL_ab-123", "PL_ab-123")]
    public void TryNormalizePlaylistUrl_AcceptsSupportedPlaylistLinks(string input, string expectedId)
    {
        var valid = CreatorLearningCollectionsStore.TryNormalizePlaylistUrl(
            input, out var canonical, out var playlistId);

        Assert.True(valid);
        Assert.Equal(expectedId, playlistId);
        Assert.Equal($"https://www.youtube.com/playlist?list={expectedId}", canonical);
    }

    [Theory]
    [InlineData("http://www.youtube.com/playlist?list=PL1234567890")]
    [InlineData("https://example.com/playlist?list=PL1234567890")]
    [InlineData("https://www.youtube.com/watch?v=abcdefghijk")]
    [InlineData("https://www.youtube.com/playlist")]
    [InlineData("https://www.youtube.com/playlist?list=bad%20id")]
    public void TryNormalizePlaylistUrl_RejectsUnsupportedOrUnsafeLinks(string input)
    {
        Assert.False(CreatorLearningCollectionsStore.TryNormalizePlaylistUrl(
            input, out _, out _));
    }

    [Theory]
    [InlineData("https://www.youtube.com/@academiyat", "https://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com/channel/UC1234567890123456789012", "https://www.youtube.com/channel/UC1234567890123456789012")]
    public void TryNormalizeYouTubeChannelUrl_AcceptsChannelPages(string input, string expected)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeYouTubeChannelUrl(input, out var canonical);

        Assert.True(valid);
        Assert.Equal(expected, canonical);
    }

    [Theory]
    [InlineData("http://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com.evil.example/@academiyat")]
    [InlineData("https://www.youtube.com/watch?v=abcdefghijk")]
    [InlineData("https://www.youtube.com/playlist?list=PL1234567890")]
    public void TryNormalizeYouTubeChannelUrl_RejectsNonChannelOrUnsafeUrls(string input)
    {
        Assert.False(CreatorWorkspaceStore.TryNormalizeYouTubeChannelUrl(input, out _));
    }

    [Theory]
    [InlineData("https://www.youtube.com/watch?v=abcdefghijk", "abcdefghijk")]
    [InlineData("https://youtu.be/abcdefghijk", "abcdefghijk")]
    [InlineData("https://www.youtube.com/embed/abcdefghijk", "abcdefghijk")]
    [InlineData("https://m.youtube.com/shorts/abcdefghijk", "abcdefghijk")]
    public void TryNormalizeVideoUrl_AcceptsSupportedVideoLinks(string input, string expectedId)
    {
        var valid = CreatorLearningCollectionsStore.TryNormalizeVideoUrl(
            input, out var canonical, out var videoId);

        Assert.True(valid);
        Assert.Equal(expectedId, videoId);
        Assert.Equal($"https://www.youtube.com/watch?v={expectedId}", canonical);
    }

    [Theory]
    [InlineData("http://youtu.be/abcdefghijk")]
    [InlineData("https://example.com/watch?v=abcdefghijk")]
    [InlineData("https://www.youtube.com/watch?v=short")]
    [InlineData("https://www.youtube.com/playlist?list=PL1234567890")]
    [InlineData("javascript:alert(1)")]
    public void TryNormalizeVideoUrl_RejectsUnsupportedOrUnsafeLinks(string input)
    {
        Assert.False(CreatorLearningCollectionsStore.TryNormalizeVideoUrl(
            input, out _, out _));
    }

    [Theory]
    [InlineData("https://youtube.com:8443/playlist?list=PL1234567890")]
    [InlineData("https://youtube.com@evil.example/playlist?list=PL1234567890")]
    [InlineData("https://youtube.com/playlist?list=PL1234567890#fragment")]
    [InlineData("https://youtube.com/playlist?list=PL1234567890&list=PL0987654321")]
    [InlineData("https://youtube.com/playlist/extra?list=PL1234567890")]
    public void TryNormalizePlaylistUrl_RejectsAmbiguousOrUnsafeOrigins(string input)
    {
        Assert.False(CreatorLearningCollectionsStore.TryNormalizePlaylistUrl(input, out _, out _));
    }

    [Theory]
    [InlineData("https://youtu.be:8443/abcdefghijk")]
    [InlineData("https://youtu.be@evil.example/abcdefghijk")]
    [InlineData("https://youtu.be/abcdefghijk/extra")]
    [InlineData("https://www.youtube.com/watch?v=abcdefghijk#fragment")]
    [InlineData("https://www.youtube.com/watch?v=abcdefghijk&v=12345678901")]
    [InlineData("https://www.youtube.com.evil.example/watch?v=abcdefghijk")]
    public void TryNormalizeVideoUrl_RejectsAmbiguousOrUnsafeOrigins(string input)
    {
        Assert.False(CreatorLearningCollectionsStore.TryNormalizeVideoUrl(input, out _, out _));
    }

    [Fact]
    public void Store_ReportsDatabaseUnavailableWhenConnectionIsNotConfigured()
    {
        var configuration = new ConfigurationBuilder().Build();
        var store = new CreatorLearningCollectionsStore(configuration);

        Assert.False(store.IsAvailable);
    }

    [Fact]
    public async Task PlaylistListQueriesReportDatabaseUnavailableInsteadOfEmptyResults()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorLearningCollectionsStore(configuration);

        var (ownedPlaylists, ownedPlaylistsError) =
            await store.ListOwnedPlaylistsWithStatusAsync(Guid.NewGuid(), CancellationToken.None);
        var (ownedItems, ownedItemsError) =
            await store.ListOwnedItemsWithStatusAsync(Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);
        var (submittedPlaylists, submittedPlaylistsError) =
            await store.ListSubmittedPlaylistsWithStatusAsync(CancellationToken.None);
        var (submittedItems, submittedItemsError) =
            await store.ListSubmittedPlaylistItemsWithStatusAsync(Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(ownedPlaylists);
        Assert.Equal("database_unavailable", ownedPlaylistsError);
        Assert.Empty(ownedItems);
        Assert.Equal("database_unavailable", ownedItemsError);
        Assert.Empty(submittedPlaylists);
        Assert.Equal("database_unavailable", submittedPlaylistsError);
        Assert.Null(submittedItems);
        Assert.Equal("database_unavailable", submittedItemsError);
    }

    [Fact]
    public async Task PlaylistMutationsFailClosedWithoutDatabaseConfiguration()
    {
        var configuration = new ConfigurationBuilder().Build();
        await using var store = new CreatorLearningCollectionsStore(configuration);
        var userId = Guid.NewGuid();
        var playlistId = Guid.NewGuid();

        var (playlist, createError) = await store.CreatePlaylistAsync(
            userId, "Playlist", null,
            "https://www.youtube.com/playlist?list=PL1234567890",
            CancellationToken.None);
        Assert.Null(playlist);
        Assert.Equal("database_unavailable", createError);

        var (item, addError) = await store.AddItemAsync(
            userId, playlistId, "https://youtu.be/abcdefghijk",
            "Video", null, CancellationToken.None);
        Assert.Null(item);
        Assert.Equal("database_unavailable", addError);

        Assert.Equal("database_unavailable", await store.ReorderItemsAsync(
            userId, playlistId, Array.Empty<Guid>(), CancellationToken.None));
        Assert.Equal("database_unavailable", await store.SubmitForReviewAsync(
            userId, playlistId, CancellationToken.None));
        Assert.Equal("database_unavailable", await store.ReviewPlaylistAsync(
            userId, playlistId, "published", CancellationToken.None));
    }

}
