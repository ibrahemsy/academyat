using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class MediaUploadValidationTests
{
    [Theory]
    [InlineData("lesson-video.mp4")]
    [InlineData("course handout.pdf")]
    [InlineData("درس-مقدمة.pdf")]
    public void Original_file_name_accepts_normal_names(string value)
    {
        Assert.True(MultipartMediaUploadReader.IsValidOriginalFileName(value));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(".")]
    [InlineData("..")]
    [InlineData("bad\nname.pdf")]
    [InlineData("bad\tname.pdf")]
    public void Original_file_name_rejects_empty_or_control_values(string? value)
    {
        Assert.False(MultipartMediaUploadReader.IsValidOriginalFileName(value));
    }

    [Fact]
    public void Original_file_name_rejects_values_longer_than_255_characters()
    {
        Assert.False(MultipartMediaUploadReader.IsValidOriginalFileName(new string('a', 256) + ".pdf"));
    }
}
