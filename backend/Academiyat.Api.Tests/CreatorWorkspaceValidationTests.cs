using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorWorkspaceValidationTests
{
    [Fact]
    public void TryNormalizeCreatorTypes_TrimsNormalizesAndDeduplicates()
    {
        var valid = CreatorWorkspaceStore.TryNormalizeCreatorTypes(
            [" Independent_Teacher ", "youtube_educator", "independent_teacher"],
            out var normalized,
            out var error);

        Assert.True(valid);
        Assert.Null(error);
        Assert.Equal(new[] { "independent_teacher", "youtube_educator" }, normalized);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("unknown_role")]
    [InlineData("school_admin")]
    public void TryNormalizeCreatorTypes_RejectsUnknownTypes(string? invalidType)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeCreatorTypes(
            ["independent_teacher", invalidType ?? ""],
            out var normalized,
            out var error);

        if (invalidType is null or "")
        {
            Assert.True(valid);
            Assert.Null(error);
            Assert.Equal(new[] { "independent_teacher" }, normalized);
        }
        else
        {
            Assert.False(valid);
            Assert.Equal("invalid_creator_type", error);
            Assert.Empty(normalized);
        }
    }

    [Fact]
    public void TryNormalizeCreatorTypes_RequiresAtLeastOneType()
    {
        var valid = CreatorWorkspaceStore.TryNormalizeCreatorTypes(
            [" ", ""], out var normalized, out var error);

        Assert.False(valid);
        Assert.Equal("at_least_one_creator_type_required", error);
        Assert.Empty(normalized);
    }

    [Theory]
    [InlineData("https://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com/channel/UC1234567890123456789012")]
    [InlineData("https://www.youtube.com/c/Academiyat")]
    [InlineData("https://m.youtube.com/user/Academiyat")]
    public void TryNormalizeYouTubeChannelUrl_AcceptsCanonicalChannelUrls(string supplied)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeYouTubeChannelUrl(supplied, out var canonical);

        Assert.True(valid);
        Assert.StartsWith("https://www.youtube.com/", canonical, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("http://www.youtube.com/@academiyat")]
    [InlineData("https://youtube.com/watch?v=abc")]
    [InlineData("https://youtube.com/playlist?list=abc")]
    [InlineData("https://youtube.com/@academiyat?feature=shared")]
    [InlineData("https://youtube.com/@academiyat#section")]
    [InlineData("https://youtube.com:8443/@academiyat")]
    [InlineData("https://youtube.com.evil.example/@academiyat")]
    [InlineData("https://youtube.com@evil.example/@academiyat")]
    [InlineData("https://youtube.com/redirect/example")]
    [InlineData("https://youtube.com/@ab")]
    [InlineData("https://youtube.com/channel/not-a-channel-id")]
    public void TryNormalizeYouTubeChannelUrl_RejectsNonCanonicalOrUnsafeUrls(string supplied)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeYouTubeChannelUrl(supplied, out var canonical);

        Assert.False(valid);
        Assert.Empty(canonical);
    }
    [Theory]
    [InlineData("UC1234567890123456789012")]
    [InlineData(" UCabcdefghijklmnopqrstuv ")]
    public void TryNormalizeYouTubeChannelId_AcceptsValidIds(string supplied)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeYouTubeChannelId(supplied, out var normalized);

        Assert.True(valid);
        Assert.StartsWith("UC", normalized, StringComparison.Ordinal);
        Assert.Equal(24, normalized.Length);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("UC123")]
    [InlineData("123456789012345678901234")]
    [InlineData("UC1234567890123456789012<script>")]
    [InlineData("UC1234567890123456789012 extra")]
    public void TryNormalizeYouTubeChannelId_RejectsInvalidIds(string? supplied)
    {
        var valid = CreatorWorkspaceStore.TryNormalizeYouTubeChannelId(supplied, out var normalized);

        Assert.False(valid);
        Assert.Empty(normalized);
    }
}
