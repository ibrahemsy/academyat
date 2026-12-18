using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorWorkspaceValidationTests
{
    [Theory]
    [InlineData("https://youtube.com/@academy")]
    [InlineData("https://www.youtube.com/channel/UC123")]
    [InlineData("https://m.youtube.com/@academy")]
    public void YouTube_channel_url_accepts_supported_https_hosts(string value)
    {
        Assert.True(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(value));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("not a url")]
    [InlineData("http://youtube.com/@academy")]
    [InlineData("https://youtube.com.evil.example/@academy")]
    [InlineData("https://evil-youtube.com/@academy")]
    [InlineData("https://youtube.com@evil.example/@academy")]
    [InlineData("https://user:password@youtube.com/@academy")]
    [InlineData("https://youtube.com:8443/@academy")]
    [InlineData("ftp://youtube.com/@academy")]
    [InlineData("https://youtu.be/abc123")]
    [InlineData("https://www.youtu.be/abc123")]
    [InlineData("https://youtube.com/")]
    [InlineData("https://youtube.com/watch?v=abc123")]
    public void YouTube_channel_url_rejects_unsafe_or_unsupported_values(string value)
    {
        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(value));
    }

    [Theory]
    [InlineData("https://youtube.com/@academy/videos")]
    [InlineData("https://youtube.com/@academy/about")]
    [InlineData("https://youtube.com/@academy/anything/else")]
    public void YouTube_channel_url_rejects_nested_handle_paths(string value)
    {
        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(value));
    }

    [Fact]
    public void YouTube_channel_url_rejects_values_longer_than_2048_characters()
    {
        var value = "https://youtube.com/" + new string('a', 2030);

        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(value));
    }

    [Fact]
    public void YouTube_channel_url_rejects_null()
    {
        Assert.False(CreatorWorkspaceStore.IsValidYouTubeChannelUrl(null));
    }
}
