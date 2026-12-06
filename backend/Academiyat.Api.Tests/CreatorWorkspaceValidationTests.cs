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
}
